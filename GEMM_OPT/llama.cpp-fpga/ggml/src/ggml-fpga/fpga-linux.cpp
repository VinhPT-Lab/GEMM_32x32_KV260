#include "fpga-internal.h"

#include <thread>
#include <cstdio>
#include <cstring>
#if defined(__linux__) && !defined(GGML_FPGA_DRIVER)
#include "fpga-uapi.h"
#include <cstddef>
#include <fcntl.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <unistd.h>
#endif

namespace fpga {

bool valid_dma(uint64_t address, size_t bytes, size_t capacity) {
    return address <= UINT32_MAX && address % 32 == 0 && bytes != 0 && bytes % 32 == 0 &&
           bytes <= capacity && bytes - 1 <= UINT32_MAX - address;
}

static thread_local dma_windows * tracking;
struct track_scope {
    dma_windows * previous = tracking;
    explicit track_scope(dma_windows * value) { tracking = value; }
    ~track_scope() { tracking = previous; }
};
static void copy_buffer(void * dst, const void * src, size_t bytes) {
    if (!tracking) return (void)std::memcpy(dst,src,bytes);
    auto & p = tracking->p;
    thread_timer cpu(true,p.copy_thread);
    timer elapsed(true,p.dma_copy);
    std::memcpy(dst,src,bytes);
}

bool linux_transport::arm(size_t bytes) {
    const auto dst = buffer(2);
    return dst.mapping && valid_dma(dst.address, bytes, dst.capacity) &&
           sync(2, bytes, false) && launch(2, uint32_t(dst.address), bytes);
}

bool linux_transport::submit(unsigned channel, const int8_t * data, size_t bytes) {
    if (channel > 1 || !data) {
        return false;
    }
    const auto dst = buffer(channel);
    if (!dst.mapping || !valid_dma(dst.address, bytes, dst.capacity)) {
        return false;
    }
    if (static_cast<const void *>(dst.mapping) != data) {
        const auto old = tracking ? tracking->p.dma_copy : 0;
        copy_buffer(dst.mapping, data, bytes);
        if (tracking) tracking->p.dma_input_copy += tracking->p.dma_copy-old;
    }
    if (tracking) tracking->begin(channel);
    return sync(channel, bytes, false) && launch(channel, uint32_t(dst.address), bytes);
}

bool linux_transport::receive(uint8_t * data, size_t bytes) {
    const auto src = buffer(2);
    if (!data || !src.mapping || !valid_dma(src.address, bytes, src.capacity) ||
        received_bytes() != bytes || !sync(2, bytes, true)) {
        return false;
    }
    if (data != src.mapping) {
        copy_buffer(data, src.mapping, bytes);
    }
    return true;
}

#ifndef GGML_FPGA_DRIVER
#if defined(__linux__)
static_assert(sizeof(gemm_info_old) == 32 && offsetof(gemm_info_old, size) == 24);
static_assert(sizeof(gemm_info_ex) == 48 && offsetof(gemm_info_ex, size) == 24);
static_assert(sizeof(gemm_request) == 28);

class kv260 final : public linux_transport {
    uint32_t limit = 0;
    int fd = -1;
    pid_t owner = getpid();
    dma_buffer buffers[3] = {};
    gemm_request snapshot = {};

    bool command(unsigned cmd, unsigned index = 0, unsigned value = 0) {
        gemm_request req = {};
        req.command = cmd;
        req.index = index;
        req.value = value;
        if (getpid() != owner || ioctl(fd, GEMM_REQUEST, &req) != 0) {
            return false;
        }
        if (cmd == GEMM_READ) {
            snapshot = req;
        }
        return true;
    }

public:
    ~kv260() override {
        for (auto & buf : buffers) {
            if (buf.mapping) {
                munmap(buf.mapping, buf.capacity);
            }
        }
        if (fd >= 0) {
            close(fd);
        }
    }

    // A trusted image loader must invalidate this record before reprogramming
    // and publish it only after verification. Neither IP has a silicon ID.
    bool identity(bool legacy) {
        const char * digest = std::getenv("GGML_FPGA_IMAGE_SHA256");
        if (!digest || std::strlen(digest) != 64 ||
            std::strspn(digest,"0123456789abcdef") != 64) return false;
        int record = open("/run/ggml-fpga.image", O_RDONLY | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK);
        if (record < 0) return false;
        struct stat st{};
        char line[96]{}, expected[96]{};
        const int len = std::snprintf(expected,sizeof(expected),"%s %s\n",legacy ? "mem_opt" : "v21",digest);
        const bool valid = !fstat(record,&st) && S_ISREG(st.st_mode) && !st.st_uid && !(st.st_mode & 022) &&
                           ::read(record,line,sizeof(line)) == len && !std::memcmp(expected,line,len);
        close(record);
        if (!valid) return false;
        FILE * manager = std::fopen("/sys/class/fpga_manager/fpga0/state","r");
        if (!manager) return false;
        const bool ready = std::fgets(line,sizeof(line),manager) && !std::strcmp(line,"operating\n");
        std::fclose(manager);
        return ready;
    }

    int mem_limit() const override { return int(limit); }

    bool connect() {
        const bool legacy = selected() == mode::mem_opt;
        if (selected() == mode::off || !identity(legacy)) return false;
        const long page = sysconf(_SC_PAGESIZE);
        fd = open(legacy ? "/dev/" GEMM_MEM_DEVICE : "/dev/" GEMM_V21_DEVICE, O_RDWR | O_CLOEXEC | O_NOFOLLOW);
        struct stat st = {};
        uint32_t abi = 0;
        gemm_info_ex info = {};
        if (page <= 0 || fd < 0 || fstat(fd, &st) || !S_ISCHR(st.st_mode) ||
            ioctl(fd, GEMM_GET_ABI, &abi) || abi != (legacy ? GEMM_MEM_ABI : GEMM_V21_ABI) ||
            (legacy && (ioctl(fd, GEMM_MEM_LIMIT, &limit) || (limit != 16352 && limit != 16384))) ||
            ioctl(fd, GEMM_GET_EX, &info) || !identity(legacy) || !idle()) {
            return false;
        }
        for (int ch = 0; ch < 3; ++ch) {
            const size_t length = legacy ? 16384 : ch == 2 ? 65536 : 8192;
            const size_t span = (length + page - 1)/page*page;
            if (info.size[ch] != span || !valid_dma(info.address[ch], span, span)) {
                return false;
            }
            for (int prev = 0; prev < ch; ++prev) {
                if (info.address[ch] < info.address[prev] + info.size[prev] &&
                    info.address[prev] < info.address[ch] + span) {
                    return false;
                }
            }
            void * addr = mmap(nullptr, span, PROT_READ | PROT_WRITE, MAP_SHARED, fd, off_t(ch)*page);
            if (addr == MAP_FAILED) {
                return false;
            }
            buffers[ch] = { static_cast<uint8_t *>(addr), info.address[ch], span };
            if (madvise(addr, span, MADV_DONTFORK)) {
                return false;
            }
        }
        return true;
    }

    // GEMM_WRITE checks busy and reads back. S2MM launch checks idle and both registers.
    bool checked_config() const override {
        static const bool strict = flag("GGML_FPGA_STRICT_IO");
        return selected() == mode::v21 && !strict;
    }
    bool idle() override { return command(GEMM_IDLE); }
    bool write(unsigned offset, uint32_t value) override { return command(GEMM_WRITE, offset, value); }
    bool read(unsigned offset, uint32_t & value) override {
        if (!command(GEMM_READ, offset)) {
            return false;
        }
        value = snapshot.value;
        return true;
    }

    dma_buffer buffer(unsigned ch) override {
        return ch < 3 && owner == getpid() ? buffers[ch] : dma_buffer{};
    }

    bool sync(unsigned ch, size_t, bool for_cpu) override {
        // Coherent mappings. The kernel orders the doorbell and the final CPU ownership handoff.
        if (for_cpu) {
            if (ch != 2 || !command(GEMM_FINISH)) {
                return false;
            }
            std::atomic_thread_fence(std::memory_order_acquire);
        } else {
            std::atomic_thread_fence(std::memory_order_release);
        }
        return true;
    }

    bool launch(unsigned ch, uint32_t address, size_t bytes) override {
        return ch < 3 && buffers[ch].address == address && valid_dma(address, bytes, buffers[ch].capacity) &&
               command(GEMM_LAUNCH, ch, uint32_t(bytes));
    }

    state poll(unsigned ch) override {
        if (ch >= 3 || snapshot.index != (selected() == mode::mem_opt ? 0u : 8u)) {
            return state::failed;
        }
        const uint32_t sr = snapshot.dma_status[ch];
        if (sr & (0x770u | 0x4000u | 0x8u | 1u)) {
            return state::failed;
        }
        return (sr & 0x1002u) == 0x1002u ? state::complete : state::active;
    }

    uint8_t * result_mapping() override { return buffer(2).mapping; }
    size_t received_bytes() override { return snapshot.received; }

    bool reset_all() override {
        command(GEMM_ABORT);
        return false;
    }
};
#endif

std::unique_ptr<transport> probe_linux() {
#ifdef __linux__
    auto dev = std::make_unique<kv260>();
    if (dev->connect()) {
        return dev;
    }
#endif
    return nullptr;
}
#endif

static bool transaction(transport & io, shape s, const int8_t * x, const int8_t * w, uint8_t * y,
                        stats & p, clock::time_point deadline) {
    timer hardware(p.enabled,p.hardware);
    dma_windows windows{p, {}, {}, 0};
    track_scope scope(p.enabled ? &windows : nullptr);
    constexpr unsigned chunks = 0x00, control = 0x04, status = 0x08, config = 0x0c;
    constexpr uint32_t busy = 1, done = 2, error = 4;
    const uint32_t tile_config = (s.n << 8) | s.m;
    const uint32_t count = s.k/chunk;
    uint32_t value = 0;
    {
        timer t(p.enabled, p.config);
        const bool verify = !io.checked_config();
        if ((verify && (!io.idle() || !io.read(status, value) || (value & busy))) ||
            !io.write(config, tile_config) || (verify && (!io.read(config, value) || value != tile_config)) ||
            !io.write(chunks, count) || (verify && (!io.read(chunks, value) || value != count))) return false;
    }
    {
        timer arm_time(p.enabled,p.dma_arm);
        if (p.enabled) windows.begin(2);
        if (!io.arm(s.result_bytes())) {
            return false;
        }
    }
    ++p.dma_transactions; // armed output
    timer job(p.enabled, p.job);
    std::atomic_thread_fence(std::memory_order_seq_cst);
    if (!io.write(control, 1)) {
        return false;
    }
    const int8_t * inputs[] = { x, w };
    const int sizes[] = { chunk*s.m, chunk*s.n };
    uint32_t submitted[2] = {};
    bool complete[2] = {};
    while (clock::now() < deadline) {
        // No input can have completed before the first pair of launches.
        bool received = false;
        if (submitted[0]) {
            timer t(p.enabled, p.poll);
            if (!io.read(status, value) || (value & error)) {
                return false;
            }
            const state output = io.poll(2);
            if (output == state::failed) {
                return false;
            }
            received = output == state::complete;
            if (p.enabled && received && (windows.active & 4)) windows.finish(2);
            for (int ch = 0; ch < 2; ++ch) {
                if (submitted[ch] && !complete[ch]) {
                    const state current = io.poll(ch);
                    if (current == state::failed) {
                        return false;
                    }
                    complete[ch] = current == state::complete;
                    if (p.enabled && complete[ch]) windows.finish(ch);
                }
            }
        }
        if (received && complete[0] && complete[1] && submitted[0] == count && submitted[1] == count &&
            (value & (busy | done)) == done) {
            if (!io.receive(y, s.result_bytes())) {
                return false;
            }
            std::atomic_thread_fence(std::memory_order_acquire);
            return true;
        }
        bool progress = false;
        for (int ch = 0; ch < 2; ++ch) {
            if (submitted[ch] < count && (!submitted[ch] || complete[ch])) {
                timer t(p.enabled, p.submit);
                const auto before = p.enabled ? clock::now() : clock::time_point{};
                if (!io.submit(ch, inputs[ch] + submitted[ch]*sizes[ch], sizes[ch])) {
                    return false;
                }
                if (p.enabled && !(windows.active & (1u << ch))) windows.begin(ch,before);
                ++p.dma_transactions;
                ++submitted[ch];
                complete[ch] = false;
                progress = true;
            }
        }
        if (!progress) {
            timer waiting(p.enabled,p.dma_yield);
            std::this_thread::yield();
        }
    }
    return false;
}

// The caller holds the shared runtime lock for the whole graph split.
bool runtime::run(shape s, const int8_t * x, const int8_t * w, uint8_t * y, stats & p,
                  std::chrono::milliseconds timeout) {
    if (!healthy || !io || !s.valid() || !x || !w || !y) {
        return false;
    }
    try {
        if (transaction(*io, s, x, w, y, p, clock::now() + timeout)) {
            return true;
        }
    } catch (...) {
        // Do not let transport exceptions bypass recovery.
    }
    ++p.failed_jobs;
    healthy = false;
    try {
        healthy = io->reset_all() && io->idle();
    } catch (...) {
        healthy = false;
    }
    return false;
}
} // namespace fpga
