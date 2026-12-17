// Run only with a verified adapter. Do not accept CPU-only results as FPGA coverage.
#include "ggml-backend.h"
#include "ggml-cpu.h"
#include "ggml-alloc.h"
#include <cstdio>
#include <chrono>
#include <cstdlib>
#include <cmath>
#include <vector>

#define REQUIRE(x) do { if (!(x)) { std::fprintf(stderr,"FAIL line %d\n",__LINE__); std::exit(1); } } while (0)

static void check(ggml_backend_t fpga, ggml_backend_t cpu, int m, int k, int n) {
    auto * ctx = ggml_init({2*1024*1024,nullptr,true});
    auto * w = ggml_new_tensor_2d(ctx,GGML_TYPE_Q8_0,k,n);
    auto * activations = ggml_init({1024*1024,nullptr,true});
    auto * x = ggml_new_tensor_2d(activations,GGML_TYPE_F32,k,m);
    auto * xb = ggml_backend_alloc_ctx_tensors(activations,cpu);
    REQUIRE(xb);
    auto * inputs = ggml_backend_alloc_ctx_tensors(ctx,cpu);
    REQUIRE(inputs);
    ggml_backend_buffer_set_usage(inputs,GGML_BACKEND_BUFFER_USAGE_WEIGHTS);
    std::vector<float> a(m*k), b(n*k);
    for (int r=0;r<m;++r) for (int z=0;z<k;++z) a[r*k+z]=float((z+r*3)%17-8);
    for (int s=0;s<n;++s) for (int z=0;z<k;++z) b[s*k+z]=float((z*7+s)%23-11);
    std::vector<unsigned char> packed(ggml_nbytes(w));
    REQUIRE(ggml_quantize_chunk(w->type,b.data(),packed.data(),0,n,k,nullptr)==packed.size());
    ggml_backend_tensor_set(w,packed.data(),0,packed.size());
    ggml_backend_tensor_set(x,a.data(),0,ggml_nbytes(x));
    auto * y = ggml_mul_mat(ctx,w,x);
    auto * graph = ggml_new_graph(ctx);
    ggml_build_forward_expand(graph,y);
    ggml_backend_t backends[] = {fpga,cpu};
    auto * sched = ggml_backend_sched_new(backends,nullptr,2,GGML_DEFAULT_GRAPH_SIZE,false,true);
    REQUIRE(ggml_backend_sched_alloc_graph(sched,graph));
    REQUIRE(ggml_backend_sched_get_tensor_backend(sched,y)==(m>=32 ? fpga : cpu));
    using clock = std::chrono::steady_clock;
    const auto start = clock::now();
    REQUIRE(ggml_backend_sched_graph_compute(sched,graph)==GGML_STATUS_SUCCESS);
    ggml_backend_sched_synchronize(sched);
    const auto end = clock::now();
    std::vector<float> got(m*n);
    ggml_backend_tensor_get(y,got.data(),0,ggml_nbytes(y));
    const auto cpu_start = clock::now();
    REQUIRE(ggml_backend_graph_compute(cpu,graph)==GGML_STATUS_SUCCESS);
    ggml_backend_synchronize(cpu);
    const double cpu_s = std::chrono::duration<double>(clock::now()-cpu_start).count();
    const double sched_s = std::chrono::duration<double>(end-start).count();
    std::printf("GEMM %d %d %d cpu_s=%.9g scheduled_s=%.9g speedup=%.6g\n",m,k,n,cpu_s,sched_s,cpu_s/sched_s);
    double err=0,den=0;
    for(int t=0;t<m*n;++t) {
        const double ref=static_cast<float *>(y->data)[t];
        const double diff=got[t]-ref;
        err+=diff*diff;
        den+=ref*ref;
    }
    std::printf("M=%d K=%d N=%d NMSE=%g\n",m,k,n,err/den);
    REQUIRE(den>0 && err/den<=5e-4);
    ggml_backend_sched_free(sched);
    ggml_backend_buffer_free(inputs);
    ggml_backend_buffer_free(xb);
    ggml_free(activations);
    ggml_free(ctx);
}

int main() {
    ggml_backend_load_all();
    auto * dev=ggml_backend_dev_by_name("FPGA");
    if (!dev) {
        std::fprintf(stderr,"BLOCKED: FPGA device absent\n");
        return 77;
    }
    auto * fpga=ggml_backend_dev_init(dev,nullptr);
    auto * cpu=ggml_backend_cpu_init();
    REQUIRE(cpu && fpga);
    check(fpga,cpu,1,896,128);
    check(fpga,cpu,32,896,128);
    for (int k : {1152,2048,4864,6912,8192}) check(fpga,cpu,64,k,128);
    check(fpga,cpu,160,8192,160);
    ggml_backend_free(fpga);
    ggml_backend_free(cpu);
}
