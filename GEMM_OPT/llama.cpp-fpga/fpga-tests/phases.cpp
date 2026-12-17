// Standalone measurement harness for the matching llama.cpp checkout.
#include "llama.h"
#include "ggml-backend.h"

#include <algorithm>
#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <fstream>
#include <string>
#include <vector>
#include <chrono>

static int64_t now() {
    using namespace std::chrono;
    return duration_cast<nanoseconds>(steady_clock::now().time_since_epoch()).count();
}

static bool observe(ggml_tensor * node, bool ask, void * opaque) {
    if (ask && node->op == GGML_OP_MUL_MAT && (node->flags & GGML_TENSOR_FLAG_COMPUTE)) {
        *static_cast<double *>(opaque) += double(ggml_nelements(node))*node->src[0]->ne[0];
    }
    return false;
}

int main(int argc, char ** argv) {
    if (argc != 10) return 2;
    const int m = std::atoi(argv[3]), decode = std::atoi(argv[4]), threads = std::atoi(argv[5]);
    const int repeats = std::atoi(argv[6]);
    const bool fpga = std::atoi(argv[7]) != 0;
    const bool profile = std::atoi(argv[8]) != 0;
    if (m<1 || m>512 || decode<1 || decode>2048 || repeats<1 || threads<1) return 2;
    ggml_backend_load_all();
    llama_backend_init();
    if ((ggml_backend_dev_by_name("FPGA") != nullptr) != fpga) {
        std::fprintf(stderr,"Requested device set unavailable\n");
        return 77;
    }
    auto mp = llama_model_default_params();
    mp.n_gpu_layers = 0;
    mp.use_extra_bufts = false;
    auto * model = llama_model_load_from_file(argv[1],mp);
    if (!model) return 3;
    auto cp = llama_context_default_params();
    cp.n_ctx = 512 + decode + 8;
    cp.n_batch = cp.n_ubatch = m;
    cp.n_threads = cp.n_threads_batch = threads;
    double macs = 0;
    if (profile) {
        cp.cb_eval = observe;
        cp.cb_eval_user_data = &macs;
    }
    auto * ctx = llama_init_from_model(model,cp);
    if (!ctx || llama_n_ubatch(ctx) < unsigned(m)) return 4;
    auto * vocab = llama_model_get_vocab(model);
    std::ifstream file(argv[2],std::ios::binary);
    std::string text((std::istreambuf_iterator<char>(file)),std::istreambuf_iterator<char>());
    if (text.empty() || text.size()>10000000) return 5;
    std::vector<llama_token> tokens(text.size()+64);
    const int count = llama_tokenize(vocab,text.data(),int(text.size()),tokens.data(),int(tokens.size()),true,false);
    if (count<m) {
        std::fprintf(stderr,"Prompt must contain at least %d tokens\n",m);
        return 6;
    }
    auto * batch=llama_batch_ext_init(ctx);
    if (!batch) return 7;
    auto process = [&](llama_token * ids, int length, int start) {
        llama_batch_ext_clear(batch);
        for (int i=0;i<length;++i) {
            int index=llama_batch_ext_add_token(batch,0,ids[i]);
            llama_pos pos=start+i;
            if (index<0 || !llama_batch_ext_set_pos(batch,index,&pos) ||
                !llama_batch_ext_set_output_logits(batch,index,i+1==length)) std::exit(8);
        }
        if (llama_process(ctx,LLAMA_PROCESS_TYPE_DECODE,batch)!=0) std::exit(9);
        llama_synchronize(ctx);
        float * logits=llama_get_logits_ith(ctx,-1);
        if (!logits) std::exit(10);
        return logits;
    };
    const int size=llama_vocab_n_tokens(vocab);
    auto greedy = [size](float * logits) {
        const int id=int(std::max_element(logits,logits+size)-logits);
        if (!std::isfinite(logits[id])) std::exit(11);
        return llama_token(id);
    };
    for (int r=0;r<repeats;++r) {
        llama_memory_clear(llama_get_memory(ctx),true);
        macs=0;
        const auto start=now();
        auto * logits=process(tokens.data(),m,0);
        const auto prefill=now();
        auto next=greedy(logits);
        const auto first=now();
        const double prefill_macs=macs;
        std::vector<float> saved;
        if (profile && r==0) saved.assign(logits,logits+size);
        const auto decode_start=now();
        for (int i=0;i<decode;++i) next=greedy(process(&next,1,m+i));
        const auto end=now();
        if (!saved.empty()) {
            std::ofstream dump(argv[9],std::ios::binary);
            dump.write(reinterpret_cast<const char *>(saved.data()),saved.size()*sizeof(float));
            if (!dump) return 12;
        }
        std::printf("PHASE %d %lld %lld %lld %lld %lld %.0f %.0f\n",r,(long long)start,(long long)prefill,
                    (long long)first,(long long)decode_start,(long long)end,prefill_macs,macs-prefill_macs);
        std::fflush(stdout);
    }
    llama_batch_ext_free(batch);
    llama_free(ctx);
    llama_model_free(model);
    llama_backend_free();
}
