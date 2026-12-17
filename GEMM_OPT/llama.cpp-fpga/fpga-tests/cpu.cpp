#include "ggml-cpu.h"
#include <cstdio>
int main() {
    ggml_cpu_init();
    auto * c = ggml_init({2*1024*1024,nullptr,false});
    auto * x = ggml_new_tensor_2d(c,GGML_TYPE_F32,64,32);
    auto * w = ggml_new_tensor_2d(c,GGML_TYPE_F32,64,128);
    for (int i=0;i<64*32;++i) static_cast<float *>(x->data)[i] = 2;
    for (int i=0;i<64*128;++i) static_cast<float *>(w->data)[i] = -1;
    auto * y = ggml_mul_mat(c,w,x);
    auto * g = ggml_new_graph(c);
    ggml_build_forward_expand(g,y);
    if (ggml_graph_compute_with_ctx(c,g,1)!=GGML_STATUS_SUCCESS) return 1;
    for (int i=0;i<32*128;++i) if (static_cast<float *>(y->data)[i]!=-128) return 2;
    ggml_free(c);
    std::puts("PASS CPU F32 MUL_MAT");
}
