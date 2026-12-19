#include "fpgt.h"
#include <algorithm>
#include <chrono>
#include <cinttypes>
#include <cstdio>
#include <random>
#include <vector>

constexpr unsigned M=128,N=128,K=1024;
using Clock=std::chrono::steady_clock;

static void cpu(const int8_t *a,const int8_t *b,int32_t *c) {
    for (unsigned i=0; i<M; ++i) {
        std::fill_n(c+i*N,N,0);
        for (unsigned k=0; k<K; ++k)
            for (unsigned j=0; j<N; ++j)
                c[i*N+j]+=int32_t(a[i*K+k])*b[k*N+j];
    }
}

static double median(double (&v)[3]) {
    std::sort(v,v+3);
    return v[1];
}

int main() {
    std::vector<int8_t> a(M*K), b(K*N);
    std::vector<int32_t> ref(M*N), c(M*N);
    std::mt19937 rng(42);
    for (auto &x:a) x=int(rng()%256)-128;
    for (auto &x:b) x=int(rng()%256)-128;
    fpgt_context *ctx=nullptr;
    int rc=fpgt_init(&ctx);
    if (rc) {
        std::fprintf(stderr,"FAIL fpgt_init rc=%d\n",rc);
        return 1;
    }
    double host[3], end[3], pack[3], job[3], unpack[3];
    fpgt_stats s{};
    for (int i=-1; i<3; ++i) {
        auto t0=Clock::now();
        cpu(a.data(),b.data(),ref.data());
        auto t1=Clock::now();
        rc=fpgt_gemm(ctx,M,N,K,a.data(),b.data(),c.data());
        auto t2=Clock::now();
        fpgt_get_stats(ctx,&s);
        if (rc || s.failed_jobs || ref!=c) {
            std::fprintf(stderr,"FAIL iteration=%d rc=%d jobs=%" PRIu64 " DMA=%" PRIu64
                         " failed_jobs=%" PRIu64 "\n",i,rc,s.jobs,s.dma_launches,s.failed_jobs);
            fpgt_destroy(ctx);
            return 1;
        }
        if (i>=0) {
            host[i]=std::chrono::duration<double,std::milli>(t1-t0).count();
            end[i]=std::chrono::duration<double,std::milli>(t2-t1).count();
            pack[i]=s.pack_ns/1e6;
            job[i]=s.job_ns/1e6;
            unpack[i]=s.unpack_ns/1e6;
        }
    }
    fpgt_destroy(ctx);
    double h=median(host), f=median(end);
    if (h<=0 || f<=0) return 1;
    std::printf("%ux%ux%u exact PASS | CPU scalar 1 thread -O3 vectorization off | 1 warm-up, 3 measured\n",M,N,K);
    std::printf("Median ms CPU %.4f FPGA end-to-end %.4f pack %.4f job (DMA + control included) %.4f unpack %.4f\n",
                h,f,median(pack),median(job),median(unpack));
    std::printf("Per call jobs=%" PRIu64 " DMA launches=%" PRIu64 " failed_jobs=%" PRIu64
                " speedup=%.3fx FPGA effective GOPS=%.3f\n",s.jobs,s.dma_launches,s.failed_jobs,h/f,2.0*M*N*K/(f*1e6));
}
