#include "fpga-internal.h"

#include <algorithm>
#include <cmath>
#include <cstring>
#include <limits>
#include <vector>

namespace fpga {

bool quantize(const float * row, int k, int8_t * dst, float & scale) {
    float peak = 0;
    for (int i = 0; i < k; ++i) {
        if (!std::isfinite(row[i])) {
            return false;
        }
        peak = std::max(peak, std::fabs(row[i]));
    }
    scale = peak == 0 ? 1.0f : peak/127.0f;
    if (!(scale > 0)) {
        return false;
    }
    for (int i = 0; i < k; ++i) {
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

static bool pack_weights(const ggml_tensor & w, int64_t j, int cols, int nt, int kt, panel & out, stats & p) {
    const int k = int(w.ne[0]);
    const auto convert = ggml_get_type_traits(w.type)->to_float;
    std::vector<float> row(k);
    std::vector<int8_t> q(k);
    std::memset(out.data, 0, nt*kt);
    for (int col = 0; col < cols; ++col) {
        {
            timer t(p.enabled, p.w_deq);
            convert(static_cast<const uint8_t *>(w.data) + (j + col)*w.nb[1], row.data(), k);
        }
        {
            timer t(p.enabled, p.w_quant);
            if (!quantize(row.data(), k, q.data(), out.scale[col])) {
                return false;
            }
        }
        timer t(p.enabled, p.w_pack);
        for (int z = 0; z < k; ++z) {
            const int beat = z/block*nt + col/block*block + z%block;
            out.data[beat*block + col%block] = q[z];
        }
    }
    return true;
}

static bool pack_features(const float * x, int rows, int k, shape s, panel & out, stats & p) {
    std::vector<int8_t> q(s.k);
    std::memset(out.data, 0, s.m*s.k);
    for (int r = 0; r < rows; ++r) {
        {
            timer t(p.enabled, p.x_quant);
            if (!quantize(x + r*k, k, q.data(), out.scale[r])) {
                return false;
            }
        }
        timer t(p.enabled, p.x_pack);
        for (int z = 0; z < s.k; z += block) {
            std::memcpy(out.data + (z/block*s.m + r)*block, q.data() + z, block);
        }
    }
    return true;
}

static bool unpack(const uint8_t * result, shape s, int rows, int cols, const panel & a, const panel & b,
                   float * dst, int64_t stride, stats & p) {
    int32_t line[tile];
    for (int r = 0; r < rows; ++r) {
        {
            timer t(p.enabled, p.unpack);
            for (int col = 0; col < cols; ++col) {
                const int word = col/block*s.m + r;
                line[col] = decode(result + 4*(block*word + col%block));
            }
        }
        timer t(p.enabled, p.deq);
        for (int col = 0; col < cols; ++col) {
            const float value = float(line[col])*a.scale[r]*b.scale[col];
            if (!std::isfinite(value)) {
                return false;
            }
            dst[r*stride + col] = value;
        }
    }
    return true;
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
    std::vector<int8_t> features(tile*kt), fallback;
    if (!hw.io) {
        return false;
    }
    uint8_t * result = hw.io->result_mapping();
    std::vector<uint8_t> temporary;
    if (!result) {
        temporary.resize(tile*tile*4);
        result = temporary.data();
    }
    panel a = {};
    a.data = features.data();
    for (int64_t j = 0; j < n; j += tile) {
        const int cols = int(std::min<int64_t>(tile, n - j));
        const int nt = padded(cols, block);
        panel local = {};
        panel * b;
        {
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
        for (int64_t i = 0; i < m; i += tile) {
            const int rows = int(std::min<int64_t>(tile, m - i));
            const shape s = { padded(rows, block), kt, nt };
            if (((j == 0 || m > tile) && !pack_features(static_cast<const float *>(x.data) + i*k, rows, k, s, a, p)) ||
                !hw.run(s, a.data, b->data, result, p) ||
                !unpack(result, s, rows, cols, a, *b, static_cast<float *>(op.data) + i*n + j, n, p)) {
                return false;
            }
            ++p.jobs;
            p.dma_transactions += 2*(kt/chunk) + 1;
            p.physical += double(s.m)*kt*nt;
            p.feature += s.m*kt;
            p.weight += nt*kt;
            p.output += s.result_bytes();
        }
    }
    ++p.calls;
    p.useful += double(m)*n*k;
    return true;
}
} // namespace fpga
