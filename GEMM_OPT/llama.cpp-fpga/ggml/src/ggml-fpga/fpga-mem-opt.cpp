#include "fpga-internal.h"
#include <algorithm>
#include <cmath>
#include <memory>
#include <map>
#include <string>
#include <cstdio>
#include <thread>
#include <vector>

namespace fpga {

// Feeder holds one K block. Counts are in 256-bit stream beats.
bool mem_valid(shape s) {
    return s.m >= 2 && s.m <= 128 &&
           s.n >= 32 && s.n <= 128 && !(s.n%32) &&
           s.k >= 32 && s.k <= 31*32 && !(s.k%32) &&
           s.m*s.k <= 16384 && s.n*s.k <= 16384 && s.m*s.n <= 16384;
}

shape mem_plan(int64_t m, int k, int64_t n, int limit) {
    shape best{};
    double jobs = HUGE_VAL, traffic = HUGE_VAL;
    if ((limit != 16352 && limit != 16384) || m < 32 || n < 1 || k < 1 || k > 8192) return best;
    for (int a = int(std::min<int64_t>(m,128)); a >= 32; --a) {
        for (int b = 32; b <= 128; b += 32) {
            if (a*b > limit) continue;
            const int c = std::min((k+31)/32, limit/32/std::max(a,b))*32;
            const double ma = (m-1)/a+1, nb = (n-1)/b+1, kc = (k+c-1)/c;
            const double count = ma*nb*kc;
            const double pm = double(m) + (m%a == 1), pn = ((n-1)/32+1)*32.0;
            const double pk = ((k+31)/32)*32;
            const double bytes = pm*pk*nb + pn*pk*ma + pm*pn*kc;
            if (count < jobs || (count == jobs && bytes < traffic)) {
                best = {a,c,b};
                jobs = count;
                traffic = bytes;
            }
        }
    }
    return best;
}

int8_t mem_round(int32_t value, unsigned shift) {
    const int64_t divisor = int64_t(1) << (shift & 31);
    const int64_t biased = int64_t(value) + divisor/2;
    const int64_t q = biased/divisor - (biased%divisor < 0);
    return int8_t(std::clamp<int64_t>(q,-128,127));
}

static bool transfer(transport & io, shape s, unsigned shift, const int8_t * x, const int8_t * w,
                     uint8_t * y, stats & p) {
    const auto deadline = clock::now() + std::chrono::seconds(5);
    {
        timer t(p.enabled,p.config);
        if (!io.idle() || !io.write(0,shift) || !io.write(4,s.m) ||
            !io.write(8,s.k/32) || !io.write(12,s.n/32)) return false;
    }
    timer job(p.enabled,p.job);
    {
        timer t(p.enabled,p.submit);
        if (!io.arm(s.m*s.n) || !io.submit(0,x,s.m*s.k) || !io.submit(1,w,s.k*s.n)) return false;
    }
    timer poll(p.enabled,p.poll);
    while (clock::now() < deadline) {
        uint32_t unused;
        // Snapshot DMA state and V1 SHIFT/status. The kernel checks idle and done on finish.
        if (!io.read(0,unused)) return false;
        bool done = true;
        for (unsigned ch = 0; ch < 3; ++ch) {
            const auto status = io.poll(ch);
            if (status == state::failed) return false;
            done &= status == state::complete;
        }
        if (done) return io.receive(y,s.m*s.n);
        std::this_thread::yield();
    }
    return false;
}

// Legacy cached shift policy. Bound all activation rows by symmetric INT8 peak.
static unsigned bound_shift(const int8_t * w, int k, int n) {
    int sums[tile] = {};
    for (int z = 0; z < k; ++z)
        for (int j = 0; j < n; ++j) sums[j] += std::abs(int(w[z*n+j]));
    const int peak = 127 * *std::max_element(sums,sums+n);
    unsigned shift = 0;
    while (peak > (120 << shift)) ++shift;
    return shift;
}

// Read exact tensor/tile keys from a V1 calibration TSV. The M>=32 bucket is
// fixed by the scheduler. A table is scoped to a single model/process.
struct shift_table {
    std::map<std::string,unsigned> entries;
    shift_table() {
        const char * path = std::getenv("GGML_FPGA_SHIFT_TABLE");
        if (!path) return;
        std::unique_ptr<FILE,decltype(&std::fclose)> input(std::fopen(path,"r"),std::fclose);
        char line[1024];
        while (input && std::fgets(line,sizeof(line),input.get())) {
            std::string field[12];
            char * start = line;
            for (auto & f : field) {
                const size_t len = std::strcspn(start,"\t\r\n");
                f.assign(start,len);
                start += len;
                if (*start != '\t') break;
                ++start;
            }
            if (field[0].empty() || field[4] != "M32_PLUS") continue;
            char * end = nullptr;
            const auto value = std::strtoul(field[11].c_str(),&end,10);
            if (field[11].empty() || *end || value > 30) continue;
            std::string key = field[0] + "\t" + field[3];
            for (int i = 5; i <= 10; ++i) key += "\t" + field[i];
            auto & slot = entries[key];
            slot = std::max(slot,unsigned(value));
        }
        if (entries.empty()) std::fprintf(stderr,"FPGA: no valid shifts, using cached bounds\n");
    }
};

bool mem_multiply(ggml_tensor & op, runtime & hw, cache & weights) {
    auto & w = *op.src[0];
    auto & x = *op.src[1];
    const int k = int(w.ne[0]);
    const int64_t m = x.ne[1], n = w.ne[1];
    if (!hw.io) return false;
    const shape plan = mem_plan(m,k,n,hw.io->mem_limit());
    if (!mem_valid(plan) || !hw.healthy || !w.data || !x.data || !op.data) return false;
    static const shift_table table;
    const bool exact = flag("GGML_FPGA_EXACT_SHIFT");
    const bool verify = flag("GGML_FPGA_VERIFY");
    std::vector<int32_t> golden;
    if (exact || verify) golden.resize(plan.m*plan.n);
    auto & p = weights.profile;
    const int kt = (k+31)/32*32;
    std::vector<int8_t> features(plan.m*kt), fallback, q(k);
    std::vector<float> row(k);
    std::vector<uint8_t> temp;
    auto * result = hw.io->result_mapping();
    if (!result) {
        temp.resize(plan.m*plan.n);
        result = temp.data();
    }
    float scales[tile];
    for (int64_t j = 0; j < n; j += plan.n) {
        const int cols = int(std::min<int64_t>(plan.n,n-j)), nt = (cols+31)/32*32;
        panel local{}, *b;
        {
            timer t(p.enabled,p.lookup);
            b = weights.find(w,j,nt,kt);
        }
        if (!b) {
            b = weights.insert(w,j,nt,kt);
            if (!b) {
                fallback.resize(nt*kt);
                local.data = fallback.data();
                b = &local;
            }
            std::memset(b->data,0,nt*kt);
            for (int c = 0; c < cols; ++c) {
                {
                    timer t(p.enabled,p.w_deq);
                    ggml_get_type_traits(w.type)->to_float(static_cast<const char *>(w.data)+(j+c)*w.nb[1],row.data(),k);
                }
                {
                    timer t(p.enabled,p.w_quant);
                    if (!quantize(row.data(),k,q.data(),b->scale[c])) return false;
                }
                timer t(p.enabled,p.w_pack);
                for (int z = 0; z < k; ++z) b->data[z*nt+c] = q[z];
            }
        }
        if (!exact && b->shift_step != plan.k) {
            timer t(p.enabled,p.shift_ns);
            for (int z = 0; z < kt; z += plan.k)
                b->shifts[z/plan.k] = uint8_t(bound_shift(b->data+z*nt,std::min(plan.k,kt-z),nt));
            b->shift_step = plan.k;
        }
        for (int64_t i = 0; i < m; i += plan.m) {
            const int rows = int(std::min<int64_t>(plan.m,m-i)), mt = std::max(2,rows);
            if (!j || m > plan.m) {
                std::fill(features.begin(),features.end(),0);
                for (int r = 0; r < rows; ++r) {
                    {
                        timer t(p.enabled,p.x_quant);
                        if (!quantize(static_cast<const float *>(x.data)+(i+r)*k,k,q.data(),scales[r])) return false;
                    }
                    timer t(p.enabled,p.x_pack);
                    for (int z = 0; z < k; z += plan.k)
                        std::memcpy(features.data()+mt*z+r*std::min(plan.k,kt-z),q.data()+z,std::min(plan.k,k-z));
                }
            }
            for (int z = 0; z < kt; z += plan.k) {
                const shape s{mt,std::min(plan.k,kt-z),nt};
                unsigned shift = exact ? 0 : b->shifts[z/plan.k];
                if (w.name[0] && !exact && !table.entries.empty()) {
                    char key[256];
                    std::snprintf(key,sizeof(key),"%s\t%s\t%d\t%lld\t%d\t%d\t%lld\t%d",
                                  w.name,ggml_type_name(w.type),k,(long long)n,z,s.k,(long long)j,cols);
                    const auto it = table.entries.find(key);
                    if (it != table.entries.end()) {
                        shift = it->second;
                        ++p.table_hits;
                    } else ++p.table_misses;
                }
                if (verify || exact) {
                    timer t(p.enabled,exact ? p.shift_ns : p.verify_ns);
                    int peak = 0;
                    std::fill(golden.begin(),golden.end(),0);
                    for (int r = 0; r < mt; ++r)
                        for (int u = 0; u < s.k; ++u)
                            for (int c = 0; c < nt; ++c)
                                golden[r*nt+c] += features[mt*z+r*s.k+u]*b->data[(z+u)*nt+c];
                    if (exact) {
                        for (int v : golden) peak = std::max(peak,std::abs(v));
                        while (peak > 120) {
                            peak >>= 1;
                            ++shift;
                        }
                    }
                }
                if (exact && p.enabled && w.name[0]) {
                    std::fprintf(stderr,"FPGA_SHIFT %s\t-1\tGEMM\t%s\tM32_PLUS\t%d\t%lld\t%d\t%d\t%lld\t%d\t%u\tNA\tNA\tNA\t1\n",
                                 w.name,ggml_type_name(w.type),k,(long long)n,z,s.k,(long long)j,cols,shift);
                }
                if (!mem_valid(s)) return false;
                bool ok = false;
                try {
                    ok = transfer(*hw.io,s,shift,features.data()+mt*z,b->data+nt*z,result,p);
                } catch (...) {}
                if (!ok) {
                    hw.healthy = false;
                    hw.io->reset_all();
                    return false;
                }
                if (verify) {
                    timer t(p.enabled,p.verify_ns);
                    const int64_t step = int64_t(1) << shift;
                    for (int u = 0; u < mt*nt; ++u) {
                        const int64_t biased = golden[u]+step/2;
                        p.clipped += biased < -128*step || biased >= 128*step;
                        p.mismatches += uint8_t(mem_round(golden[u],shift)) != result[u];
                        ++p.checked;
                    }
                    if (p.mismatches) {
                        hw.healthy = false;
                        return false;
                    }
                }
                ++p.jobs;
                ++p.software_tiles;
                p.dma_transactions += 3;
                p.feature += mt*s.k;
                p.weight += nt*s.k;
                p.output += mt*nt;
                p.physical += double(mt)*nt*s.k;
                for (int r = 0; r < rows; ++r) {
                    float partial[tile];
                    {
                        timer t(p.enabled,p.deq);
                        const float factor = std::ldexp(scales[r],shift);
                        for (int c = 0; c < cols; ++c) {
                            const int u = result[r*nt+c];
                            const int v = u < 128 ? u : u-256;
                            if (p.enabled) p.endpoints += v == 127 || v == -128;
                            partial[c] = v*factor*b->scale[c];
                        }
                    }
                    timer t(p.enabled,p.accumulation);
                    auto * dst = static_cast<float *>(op.data)+(i+r)*n+j;
                    for (int c = 0; c < cols; ++c) {
                        dst[c] = z ? dst[c]+partial[c] : partial[c];
                        if (!std::isfinite(dst[c])) return false;
                    }
                }
            }
        }
    }
    ++p.calls;
    p.useful += double(m)*k*n;
    return true;
}
} // namespace fpga
