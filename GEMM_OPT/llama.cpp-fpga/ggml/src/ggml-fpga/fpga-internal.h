#pragma once

#include "ggml-backend.h"
#include <atomic>
#include <cstdlib>
#include <cstring>
#include <chrono>
#include <cstdint>
#include <memory>
#include <mutex>

namespace fpga {

using clock = std::chrono::steady_clock;
constexpr size_t mib = 1024 * 1024;
constexpr size_t scratch = 3*mib;
constexpr int block = 32;
constexpr int chunk = 64;
constexpr int tile = 128;

enum class mode { off, mem_opt, v21 };
inline mode parse_mode(const char * s) {
    if (s && !std::strcmp(s, "v21")) return mode::v21;
    if (s && !std::strcmp(s, "mem_opt")) return mode::mem_opt;
    return mode::off;
}
inline mode selected() {
    static const mode value = parse_mode(std::getenv("GGML_FPGA_MODE"));
    return value;
}

inline uint64_t thread_ns() {
#ifdef __linux__
    timespec ts;
    if (clock_gettime(CLOCK_THREAD_CPUTIME_ID, &ts)) std::abort();
    return uint64_t(ts.tv_sec)*1000000000 + ts.tv_nsec;
#else
    return 0; // Host mock has no Linux thread clock.
#endif
}
struct thread_timer {
    bool on;
    uint64_t & dst, start;
    thread_timer(bool enabled, uint64_t & value): on(enabled), dst(value), start(on ? thread_ns() : 0) {}
    ~thread_timer() { if (on) dst += thread_ns()-start; }
};
struct stats {
    uint64_t dma_feature=0, dma_weight=0, dma_result=0, dma_wall=0, dma_copy=0;
    uint64_t dma_input_copy=0, dma_arm=0, dma_yield=0, hardware=0, worker_thread=0, lookup_thread=0, copy_thread=0;
    uint64_t unpack_deq = 0, cpu_prepare = 0, failed_jobs = 0;
    uint64_t x_panels = 0, x_elements = 0;
    uint64_t table_hits = 0, table_misses = 0;
    uint64_t checked = 0, mismatches = 0, clipped = 0, shift_ns = 0, verify_ns = 0;
    uint64_t dma_transactions = 0, software_tiles = 0, accumulation = 0, endpoints = 0;
    bool enabled = false;
    uint64_t calls = 0, jobs = 0, hits = 0, misses = 0, bypass = 0, evicted = 0;
    uint64_t allocated = 0, peak = 0, feature = 0, weight = 0, output = 0;
    double useful = 0, physical = 0;
    uint64_t w_deq = 0, w_quant = 0, w_pack = 0, x_quant = 0, x_pack = 0;
    uint64_t lookup = 0, config = 0, job = 0, submit = 0, poll = 0, unpack = 0, deq = 0, total = 0;
};

// Stream the union in event order. Completion is latched once per launch.
struct dma_windows {
    stats & p;
    clock::time_point start[3], first;
    unsigned active = 0;
    void begin(unsigned ch, clock::time_point now = clock::now()) {
        if (!active) first = now;
        start[ch] = now;
        active |= 1u << ch;
    }
    void finish(unsigned ch, clock::time_point now = clock::now()) {
        if (!(active & (1u << ch))) return;
        auto & sum = ch == 0 ? p.dma_feature : ch == 1 ? p.dma_weight : p.dma_result;
        sum += std::chrono::duration_cast<std::chrono::nanoseconds>(now-start[ch]).count();
        active &= ~(1u << ch);
        if (!active) p.dma_wall += std::chrono::duration_cast<std::chrono::nanoseconds>(now-first).count();
    }
};
struct timer {
    uint64_t * counter;
    clock::time_point start;
    timer(bool enabled, uint64_t & value) : counter(enabled ? &value : nullptr) {
        if (counter) {
            start = clock::now();
        }
    }
    ~timer() {
        if (counter) {
            *counter += std::chrono::duration_cast<std::chrono::nanoseconds>(clock::now() - start).count();
        }
    }
};

struct shape {
    int m, k, n;
    size_t result_bytes() const { return size_t(m)*n*4; }
    bool valid() const {
        return m >= block && m <= tile && m % block == 0 && n >= block && n <= tile && n % block == 0 &&
               k > 0 && k <= 8192 && k % chunk == 0;
    }
};

enum class state { idle, active, complete, failed };

// A transport owns the exclusive device lease and coherent or explicitly synced staging buffers.
struct transport {
    virtual ~transport() = default;
    virtual bool checked_config() const { return false; }
    virtual bool idle() = 0;
    virtual bool write(unsigned offset, uint32_t value) = 0;
    virtual bool read(unsigned offset, uint32_t & value) = 0;
    virtual bool arm(size_t bytes) = 0;
    virtual bool submit(unsigned channel, const int8_t * data, size_t bytes) = 0;
    virtual state poll(unsigned channel) = 0;
    virtual bool receive(uint8_t * data, size_t bytes) = 0;
    virtual bool reset_all() = 0;
    // Borrow only while the caller holds the split lock, until the next S2MM arm.
    virtual int mem_limit() const { return 16384; }
    virtual uint8_t * result_mapping() { return nullptr; }
};

struct dma_buffer {
    uint8_t * mapping;
    uint64_t address;
    size_t capacity;
};

// The driver adapter must hold an exclusive lease and implement ordered MMIO.
struct linux_transport : transport {
    virtual dma_buffer buffer(unsigned channel) = 0;
    virtual bool sync(unsigned channel, size_t bytes, bool for_cpu) = 0;
    virtual bool launch(unsigned channel, uint32_t address, size_t bytes) = 0;
    virtual size_t received_bytes() = 0;
    bool arm(size_t bytes) final;
    bool submit(unsigned channel, const int8_t * data, size_t bytes) final;
    bool receive(uint8_t * data, size_t bytes) final;
};

struct runtime {
    mode variant = mode::v21;
    std::unique_ptr<transport> io;
    std::atomic<bool> healthy{false};
    std::mutex lock;
    bool run(shape s, const int8_t * x, const int8_t * w, uint8_t * y, stats & profile,
             std::chrono::milliseconds timeout = std::chrono::milliseconds(5000));
};

std::unique_ptr<transport> probe_linux();
bool valid_dma(uint64_t address, size_t bytes, size_t capacity);
size_t available();
size_t cache_limit();
bool flag(const char * name);

struct panel {
    float scale[tile];
    int shift_step;
    uint8_t shifts[256];
    int8_t * data;
};

struct cache {
    mode variant = mode::v21;
    struct entry;
    static constexpr size_t buckets = 1024;
    entry * index[buckets]{};
    entry * head = nullptr;
    size_t limit;
    bool admit = true;
    const bool persistent;
    stats & profile;
    size_t (*room)();
    explicit cache(size_t bytes, stats & counters, size_t (*memory)() = available, bool persist = false) :
        limit(bytes), persistent(persist), profile(counters), room(memory) {}
    cache(const cache &) = delete;
    ~cache();
    void trim(size_t budget);
    panel * find(const ggml_tensor & w, int64_t j, int nt, int kt);
    panel * insert(const ggml_tensor & w, int64_t j, int nt, int kt);
};

bool mem_valid(shape s);
shape mem_plan(int64_t m, int k, int64_t n, int limit = 16384);
int8_t mem_round(int32_t value, unsigned shift);
bool mem_multiply(ggml_tensor & op, runtime & hw, cache & weights);
bool quantize(const float * row, int k, int8_t * dst, float & scale);
int32_t decode(const uint8_t * src);
const char * reject(const ggml_tensor & op);
bool multiply(ggml_tensor & op, runtime & hw, cache & weights);
} // namespace fpga
