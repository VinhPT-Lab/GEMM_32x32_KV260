// Only linked by host-test. Reconstruct matrices by consuming 32-byte stream
// beats in RTL order, independently of the SDK's packing offsets.
#include "internal.hpp"
#include <cstdio>
#include <cstring>
#include <vector>
extern "C" int check_examples(void);

static unsigned calls, fail_at;
static uint8_t output[65536];

int fpgt_context::connect_device() {
    std::strcpy(info.version,"MOCK");
    map[2]=output;
    return 0;
}
fpgt_context::~fpgt_context() = default;

int fpgt_context::run_job(unsigned m, unsigned n, unsigned chunks) {
    if (++calls==fail_at) return -ETIMEDOUT;
    if (!m || !n || m%32 || n%32 || m>128 || n>128 || !chunks || chunks>128)
        return -EINVAL;
    unsigned k=64*chunks;
    std::vector<int8_t> a(m*k), b(k*n);
    auto ax=x, bw=w;
    for (unsigned z=0; z<k; z+=32) {
        for (unsigned i=0; i<m; ++i)
            for (unsigned t=0; t<32; ++t) a[i*k+z+t]=*ax++;
        for (unsigned j=0; j<n; j+=32)
            for (unsigned t=0; t<32; ++t)
                for (unsigned l=0; l<32; ++l) b[(z+t)*n+j+l]=*bw++;
    }
    std::vector<int32_t> c(m*n);
    for (unsigned i=0; i<m; ++i)
        for (unsigned z=0; z<k; ++z)
            for (unsigned j=0; j<n; ++j)
                c[i*n+j]+=a[i*k+z]*b[z*n+j];
    auto p=output;
    for (unsigned j=0; j<n; j+=32)
        for (unsigned i=0; i<m; ++i)
            for (unsigned l=0; l<32; ++l) {
                uint32_t bits=c[i*n+j+l];
                for (int shift=0; shift<32; shift+=8) *p++=uint8_t(bits>>shift);
            }
    stats.dma_launches+=2*chunks+1;
    stats.dma_bytes+=k*(m+n)+4*m*n;
    return 0;
}

int main() {
    std::puts("HOST MOCK ONLY - no FPGA or Linux driver");
    if (check_examples()) return 1;
    fpgt_context *ctx=nullptr;
    if (fpgt_init(&ctx)) return 1;
    int8_t a=2,b[257]{};
    int32_t c[257]{};
    fpgt_stats s{};
    fail_at=calls+2;
    bool ok=fpgt_gemm(ctx,1,257,1,&a,b,c)==-ETIMEDOUT &&
            !fpgt_get_stats(ctx,&s) && s.failed_jobs==1 && s.jobs==2 &&
            s.error==-ETIMEDOUT && fpgt_gemm(ctx,1,1,1,&a,b,c)==-EIO && calls==fail_at;
    fpgt_destroy(ctx);
    std::puts(ok?"HOST TEST PASS (including injected job failure)":"HOST TEST FAIL");
    return !ok;
}
