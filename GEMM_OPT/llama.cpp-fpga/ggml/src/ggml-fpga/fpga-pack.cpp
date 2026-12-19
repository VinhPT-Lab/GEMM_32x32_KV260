#include "fpga-internal.h"

#include <algorithm>
#include <cmath>
#include <cstring>
#include <limits>
#include <vector>
#include <pthread.h>
#include <functional>

#if defined(__aarch64__) && !defined(GGML_FPGA_SCALAR)
#include <arm_neon.h>
#define FPGA_SIMD 1
#endif

namespace fpga {

bool quantize(const float * row, int k, int8_t * dst, float & scale) {
    float peak = 0;
    int i = 0;
#ifdef FPGA_SIMD
    float32x4_t maxima = vdupq_n_f32(0);
    for (; i+4 <= k; i+=4)
        maxima = vmaxq_f32(maxima, vabsq_f32(vld1q_f32(row+i)));
    // FMAX (not FMAXNM) propagates NaN.
    peak = vmaxvq_f32(maxima);
    if (!std::isfinite(peak)) return false;
#endif
    for (; i < k; ++i) {
        if (!std::isfinite(row[i])) {
            return false;
        }
        peak = std::max(peak, std::fabs(row[i]));
    }
    scale = peak == 0 ? 1.0f : peak/127.0f;
    if (!(scale > 0)) {
        return false;
    }
    i = 0;
#ifdef FPGA_SIMD
    const auto divisor = vdupq_n_f32(scale);
    auto rounded = [&](const float * src) {
        // FCVTAS rounds ties away from zero, like std::round.
        return vqmovn_s32(vcvtaq_s32_f32(vdivq_f32(vld1q_f32(src), divisor)));
    };
    for (; i+8 <= k; i+=8) {
        const auto q = vqmovn_s16(vcombine_s16(rounded(row+i), rounded(row+i+4)));
        vst1_s8(dst+i, vmax_s8(q,vdup_n_s8(-127)));
    }
#endif
    for (; i < k; ++i) {
        const float q = std::round(row[i]/scale);
        dst[i] = int8_t(std::max(-127.0f, std::min(127.0f, q)));
    }
    return true;
}

int32_t decode(const uint8_t * src) {
    const uint32_t bits = uint32_t(src[0]) | uint32_t(src[1]) << 8 |
                          uint32_t(src[2]) << 16 | uint32_t(src[3]) << 24;
    return bits < 0x80000000u ? int32_t(bits) : -1 - int32_t(~bits);
}

static int padded(int size, int multiple) {
    return (size + multiple - 1)/multiple*multiple;
}

// The submitting thread participates. Workers sleep between synchronous splits.
class row_pool {
    std::mutex dispatch;
    pthread_mutex_t control = PTHREAD_MUTEX_INITIALIZER;
    pthread_cond_t ready = PTHREAD_COND_INITIALIZER, done = PTHREAD_COND_INITIALIZER;
    struct slot { row_pool * owner; int id; pthread_t handle; } workers[3];
    int width = 1, pending = 0;
    unsigned generation = 0;
    bool stopping = false;
    std::function<void(int)> task;
    void worker(int id) {
        unsigned seen = 0;
        pthread_mutex_lock(&control);
        for (;;) {
            while (!stopping && generation == seen) pthread_cond_wait(&ready,&control);
            if (stopping) { pthread_mutex_unlock(&control); return; }
            seen = generation;
            pthread_mutex_unlock(&control);
            task(id);
            pthread_mutex_lock(&control);
            if (--pending == 0) pthread_cond_signal(&done);
        }
    }
public:
    row_pool() {
        const char * setting = std::getenv("GGML_FPGA_THREADS");
        const int requested = setting && setting[0] >= '1' && setting[0] <= '4' && !setting[1] ?
                              setting[0]-'0' : 1;
        while (width < requested) {
            slot & s = workers[width-1];
            s.owner = this;
            s.id = width;
            if (pthread_create(&s.handle,nullptr,[](void * arg) -> void * {
                auto & item = *static_cast<slot *>(arg);
                item.owner->worker(item.id);
                return nullptr;
            },&s)) break;
            ++width;
        }
    }
    ~row_pool() {
        pthread_mutex_lock(&control);
        stopping = true;
        pthread_mutex_unlock(&control);
        pthread_cond_broadcast(&ready);
        for (int i=0;i<width-1;++i) pthread_join(workers[i].handle,nullptr);
        pthread_cond_destroy(&ready);
        pthread_cond_destroy(&done);
        pthread_mutex_destroy(&control);
    }
    template<class Fn> bool run(int rows, int work, stats & profile, Fn fn) {
        if (width == 1 || work < 16384) {
            thread_timer cpu(profile.enabled, profile.worker_thread);
            return fn(0,rows,profile);
        }
        std::lock_guard<std::mutex> serial(dispatch);
        stats local[4]{};
        bool ok[4]{};
        task = [&](int id) {
            local[id].enabled = profile.enabled;
            thread_timer cpu(profile.enabled, local[id].worker_thread);
            try { ok[id] = fn(rows*id/width,rows*(id+1)/width,local[id]); }
            catch (...) { ok[id] = false; }
        };
        pthread_mutex_lock(&control);
        pending = width-1;
        ++generation;
        pthread_mutex_unlock(&control);
        pthread_cond_broadcast(&ready);
        task(0);
        pthread_mutex_lock(&control);
        while (pending) pthread_cond_wait(&done,&control);
        pthread_mutex_unlock(&control);
        task = {};
        for (int i=0;i<width;++i) {
            if (!ok[i]) return false;
            profile.worker_thread += local[i].worker_thread;
            profile.x_quant += local[i].x_quant;
            profile.x_pack += local[i].x_pack;
            profile.w_quant += local[i].w_quant;
            profile.w_pack += local[i].w_pack;
            profile.w_deq += local[i].w_deq;
        }
        return true;
    }
};

static row_pool & pool() {
    static row_pool instance;
    return instance;
}

static bool pack_weights(const ggml_tensor & w, int64_t j, int cols, int nt, int kt, panel & out, stats & p) {
    const int k = int(w.ne[0]);
    const auto convert = ggml_get_type_traits(w.type)->to_float;
    timer prep(p.enabled,p.cpu_prepare);
    if (cols != nt || k != kt) std::memset(out.data,0,nt*kt);
    return pool().run(cols, cols*k, p, [&](int first, int last, stats & part) {
        thread_local std::vector<float> row;
        thread_local std::vector<int8_t> q;
        row.resize(k);
        q.resize(k);
        for (int col = first; col < last; ++col) {
            const float * input = row.data();
            if (w.type == GGML_TYPE_F32) {
                input = static_cast<const float *>(w.data)+(j+col)*k;
            } else {
                timer t(part.enabled, part.w_deq);
                convert(static_cast<const uint8_t *>(w.data) + (j + col)*w.nb[1], row.data(), k);
            }
            {
                timer t(part.enabled, part.w_quant);
                if (!quantize(input, k, q.data(), out.scale[col])) {
                    return false;
                }
            }
            timer t(part.enabled, part.w_pack);
            for (int z = 0; z < k; ++z) {
                const int beat = z/block*nt + col/block*block + z%block;
                out.data[beat*block + col%block] = q[z];
            }
        }
        return true;
    });
}

static bool pack_features(const float * x, int rows, int k, shape s, panel & out, stats & p) {
    ++p.x_panels;
    p.x_elements += uint64_t(rows)*k;
    timer prep(p.enabled,p.cpu_prepare);
    if (rows != s.m) std::memset(out.data,0,s.m*s.k);
    return pool().run(rows, rows*k, p, [&](int first, int last, stats & part) {
        thread_local std::vector<int8_t> q;
        q.resize(s.k);
        std::fill(q.begin()+k,q.end(),0);
        for (int r = first; r < last; ++r) {
            {
                timer t(part.enabled, part.x_quant);
                if (!quantize(x + r*k, k, q.data(), out.scale[r])) {
                    return false;
                }
            }
            timer t(part.enabled, part.x_pack);
            for (int z = 0; z < s.k; z += block) {
                std::memcpy(out.data + (z/block*s.m + r)*block, q.data() + z, block);
            }
        }
        return true;
    });
}

static bool unpack(const uint8_t * result, shape s, int rows, int cols, const panel & a, const panel & b,
                   float * dst, int64_t stride, stats & p) {
    timer elapsed(p.enabled, p.unpack_deq);

    return pool().run(rows, rows*cols, p, [&](int first, int last, stats & ) {
        for (int r = first; r < last; ++r) {
            for (int c = 0; c < cols; c += block) {
                const uint8_t * src = result + 4*(c*s.m + r*block);
                const int count = std::min(block,cols-c);
                float * dest = dst + r*stride + c;
                int lane = 0;
#if defined(FPGA_SIMD) && defined(__AARCH64EL__)
                uint32x4_t finite = vdupq_n_u32(~0u);
                for (; lane+4 <= count; lane+=4) {
                    auto bits = vreinterpretq_s32_u8(vld1q_u8(src+4*lane));
                    auto scaled = vmulq_n_f32(vcvtq_f32_s32(bits),a.scale[r]);
                    auto values = vmulq_f32(scaled,vld1q_f32(b.scale+c+lane));
                    finite = vandq_u32(finite,vcleq_f32(vabsq_f32(values),
                             vdupq_n_f32(std::numeric_limits<float>::max())));
                    vst1q_f32(dest+lane,values);
                }
                if (!vminvq_u32(finite)) return false;
#endif
                for (; lane<count; ++lane) {
                    float value = float(decode(src+4*lane))*a.scale[r]*b.scale[c+lane];
                    if (!std::isfinite(value)) return false;
                    dest[lane] = value;
                }
            }
        }
        return true;
    });
}

bool multiply(ggml_tensor & op, runtime & hw, cache & weights) {
    if (hw.variant != weights.variant || hw.variant == mode::off) return false;
    if (hw.variant == mode::mem_opt) return mem_multiply(op, hw, weights);
    const auto & w = *op.src[0];
    const auto & x = *op.src[1];
    if (!w.data || !x.data || !op.data) {
        return false;
    }
    const int k = int(w.ne[0]);
    const int kt = padded(k, chunk);
    const int64_t m = x.ne[1], n = w.ne[1];
    auto & p = weights.profile;
    // Keep one panel in the original scratch budget. Bound extra DDR even for long prompts.
    const size_t stride = size_t(tile)*kt;
    const size_t room = m > tile && n > tile ? weights.room() : 0;
    const size_t extra = room > scratch ? std::min(16*mib, room - scratch) : 0;
    const size_t capacity = std::min(size_t(1 + (m-1)/tile), 1 + extra/(stride + sizeof(panel)));
    std::vector<int8_t> features(capacity*stride), fallback;
    std::vector<panel> activations(capacity);
    if (!hw.io) {
        return false;
    }
    uint8_t * result = hw.io->result_mapping();
    std::vector<uint8_t> temporary;
    if (!result) {
        temporary.resize(tile*tile*4);
        result = temporary.data();
    }
    // Each M panel and its row scales live until all N panels have consumed it.
    const int64_t group_rows = n <= tile ? m : int64_t(capacity)*tile;
    for (int64_t base = 0; base < m; base += group_rows) {
        const int64_t end = std::min(m, base + group_rows);
        for (int64_t j = 0; j < n; j += tile) {
            const int cols = int(std::min<int64_t>(tile, n - j));
            const int nt = padded(cols, block);
            panel local = {};
            panel * b;
            {
                thread_timer cpu(p.enabled,p.lookup_thread);
                timer t(p.enabled, p.lookup);
                b = weights.find(w, j, nt, kt);
            }
            if (!b) {
                b = weights.insert(w, j, nt, kt);
                if (!b) {
                    fallback.resize(nt*kt);
                    local.data = fallback.data();
                    b = &local;
                }
                if (!pack_weights(w, j, cols, nt, kt, *b, p)) {
                    return false;
                }
            }
            for (int64_t i = base; i < end; i += tile) {
                const size_t index = n <= tile ? 0 : size_t(i - base)/tile;
                panel & a = activations[index];
                a.data = features.data() + index*stride;
                const int rows = int(std::min<int64_t>(tile, m - i));
                const shape s = { padded(rows, block), kt, nt };
                if ((j == 0 && !pack_features(static_cast<const float *>(x.data) + i*k, rows, k, s, a, p)) ||
                    !hw.run(s, a.data, b->data, result, p) ||
                    !unpack(result, s, rows, cols, a, *b, static_cast<float *>(op.data) + i*n + j, n, p)) {
                    return false;
                }
                ++p.jobs;
                p.physical += double(s.m)*kt*nt;
                p.feature += s.m*kt;
                p.weight += nt*kt;
                p.output += s.result_bytes();
            }
        }
    }
    ++p.calls;
    p.useful += double(m)*n*k;
    return true;
}
} // namespace fpga
