#define main v21_regression_main
#include "host.cpp"
#undef main

struct legacy : transport {
    golden & a;
    golden & b;
    int m,n,k,shift=0,z=0,stage=0;
    int row=0,col=0,limit=16384;
    int mem_limit() const override { return limit; }
    int64_t mismatches=0, saturated=0, samples=0;
    bool fail=false, aborted=false;
    std::vector<float> ref;
    legacy(golden & x, golden & w) : a(x), b(w), ref(x.scale.size()*w.scale.size()) {}
    bool idle() override { return stage==0; }
    bool write(unsigned offset,uint32_t value) override {
        CHECK(offset==unsigned(stage++*4));
        if (!offset) shift=value;
        if (offset==4) m=value;
        if (offset==8) k=32*value;
        if (offset==12) n=32*value;
        return true;
    }
    bool read(unsigned offset,uint32_t &) override { return !offset && stage==7; }
    bool arm(size_t bytes) override {
        CHECK(stage++==4 && bytes==size_t(m*n) && bytes<=size_t(limit));
        return true;
    }
    bool submit(unsigned ch,const int8_t * data,size_t bytes) override {
        CHECK(unsigned(stage++)==5+ch && bytes==size_t(k*(ch?n:m)) && bytes<=size_t(limit));
        for (int t=0;t<k;++t) {
            if (ch) {
                for (int c=0;c<n;++c) CHECK(data[t*n+c]==b.at(col+c,z+t));
            } else {
                for (int r=0;r<m;++r) CHECK(data[r*k+t]==a.at(row+r,z+t));
            }
        }
        return true;
    }
    state poll(unsigned) override { return fail ? state::failed : state::complete; }
    bool reset_all() override { aborted=true; return false; }
    bool receive(uint8_t * dst,size_t bytes) override {
        CHECK(bytes==size_t(m*n) && stage==7);
        for (int r=0;r<m;++r) for (int c=0;c<n;++c) {
            int acc=0;
            for (int t=0;t<k;++t) acc+=a.at(row+r,z+t)*b.at(col+c,z+t);
            const int v=int(std::floor(std::ldexp(double(acc),-shift)+0.5));
            const int q=std::clamp(v,-128,127);
            mismatches+=mem_round(acc,shift)!=q;
            dst[r*n+c]=uint8_t(q);
            if (size_t(row+r)<a.scale.size() && size_t(col+c)<b.scale.size()) {
                ++samples;
                saturated+=v!=q;
                auto & y=ref[(row+r)*b.scale.size()+col+c];
                if (!z) y=0;
                y+=std::ldexp(float(q),shift)*a.scale[row+r]*b.scale[col+c];
            }
        }
        stage=0;
        z+=k;
        if (z>=a.k) {
            z=0;
            row+=m;
            if (size_t(row)>=a.scale.size()) {
                row=0;
                col+=n;
                if (size_t(col)>=b.scale.size()) col=0;
            }
        }
        return true;
    }
};

static void verify_mem(int k,int m=33,int n=35,ggml_type type=GGML_TYPE_Q8_0,int limit=16384) {
    auto * ctx=ggml_init({size_t(12*mib),nullptr,false});
    auto * w=ggml_new_tensor_2d(ctx,type,k,n);
    ggml_set_name(w,"fixture");
    auto * x=ggml_new_tensor_2d(ctx,GGML_TYPE_F32,k,m);
    auto * y=ggml_mul_mat(ctx,w,x);
    std::vector<uint8_t> aligned(ggml_nbytes(w)+256);
    w->data=reinterpret_cast<void *>((uintptr_t(aligned.data())+255) & ~uintptr_t(255));
    auto * buffer=ggml_backend_cpu_buffer_from_ptr(w->data,ggml_nbytes(w));
    ggml_backend_buffer_set_usage(buffer,GGML_BACKEND_BUFFER_USAGE_WEIGHTS);
    w->buffer=buffer;
    std::mt19937 gen(42);
    std::uniform_real_distribution<float> rnd(-1,1);
    golden a(m,k),b(n,k);
    auto * src=static_cast<float *>(x->data);
    std::vector<float> raw(k*n);
    for (auto & v:raw) v=rnd(gen);
    for (int i=0;i<m*k;++i) src[i]=rnd(gen);
    for (int r=0;r<m;++r) a.set(r,src+r*k);
    CHECK(ggml_quantize_chunk(w->type,raw.data(),w->data,0,n,k,nullptr)==ggml_nbytes(w));
    for (int c=0;c<n;++c) {
        ggml_get_type_traits(w->type)->to_float(static_cast<char *>(w->data)+c*w->nb[1],raw.data()+c*k,k);
        b.set(c,raw.data()+c*k);
    }
    runtime hw;
    auto * mock=new legacy(a,b);
    mock->limit=limit;
    hw.io.reset(mock);
    hw.healthy=true;
    hw.variant=mode::mem_opt;
    stats p;
    p.enabled=true;
    cache panels(4*mib,p,room,true);
    CHECK(!multiply(*y,hw,panels));
    panels.variant=hw.variant;
    CHECK(multiply(*y,hw,panels) && multiply(*y,hw,panels));
    const auto plan=mem_plan(m,k,n,limit);
    const uint64_t panels_n=(n+plan.n-1)/plan.n;
    CHECK(p.hits==panels_n && p.jobs==2*panels_n*((m+plan.m-1)/plan.m)*((k+plan.k-1)/plan.k));
    CHECK(p.dma_transactions==3*p.jobs && mock->row==0 && mock->col==0);
    CHECK(p.checked && !p.mismatches && !mock->mismatches && !mock->z);
    double sq=0,den=0,mx=0;
    for (int r=0;r<m;++r) for (int c=0;c<n;++c) {
        const float actual=static_cast<float *>(y->data)[r*n+c];
        CHECK(actual==mock->ref[r*n+c]);
        double dot=0;
        for (int t=0;t<k;++t) dot+=double(src[r*k+t])*raw[c*k+t];
        sq+=(dot-actual)*(dot-actual);
        den+=dot*dot;
        mx=std::max(mx,std::fabs(dot-actual));
    }
    std::printf("K=%d mismatch=%lld saturation=%lld/%lld L2=%g NMSE=%g max=%g\n",k,
        (long long)mock->mismatches,(long long)mock->saturated,(long long)mock->samples,std::sqrt(sq/den),sq/den,mx);
    panels.variant=mode::v21;
    CHECK(!panels.find(*w,0,plan.n,k));
    panels.variant=hw.variant;
    static_cast<char *>(w->data)[5]^=1;
    CHECK(!panels.find(*w,0,plan.n,k));
    static_cast<char *>(w->data)[5]^=1;
    mock->fail=true;
    CHECK(!multiply(*y,hw,panels) && !hw.healthy && mock->aborted);
    w->buffer=nullptr;
    ggml_backend_buffer_free(buffer);
    ggml_free(ctx);
}

int main(int argc, char ** argv) {
    if (argc==2 && !std::strcmp(argv[1],"--golden")) {
        int acc,expected,count=0,errors=0;
        unsigned shift;
        while (std::scanf("%d %u %d",&acc,&shift,&expected)==3) {
            errors+=mem_round(acc,shift)!=expected;
            ++count;
        }
        std::printf("V1 golden samples=%d mismatches=%d\n",count,errors);
        return !count || errors;
    }
    ggml_cpu_init();
#ifdef _WIN32
    _putenv("GGML_FPGA_VERIFY=1");
#else
    setenv("GGML_FPGA_VERIFY","1",1);
#endif
    CHECK(parse_mode(nullptr)==mode::off && parse_mode("bad")==mode::off);
    CHECK(parse_mode("mem_opt")==mode::mem_opt && parse_mode("v21")==mode::v21);
    CHECK(mem_valid({2,512,32}) && mem_valid({127,128,128}) && !mem_valid({1,32,32}));
    for (int m=2;m<=128;++m) for (int n=32;n<=128;n+=32) {
        for (int k=32;k<=1024;k+=32)
            CHECK(mem_valid({m,k,n})==(k/32<=std::min(31,std::min(512/m,512/n))));
    }
    for (int m : {32,33,64,127,128,129,256,512}) for (int k : {896,1152,2048,4864,6912,8192})
        for (int n : {32,35,96,128,129,4864}) for (int limit : {16352,16384}) {
            auto s=mem_plan(m,k,n,limit);
            CHECK(mem_valid(s) && s.m*s.k<=limit && s.n*s.k<=limit && s.m*s.n<=limit);
        }
    CHECK(!mem_valid({160,32,32}) && !mem_valid({32,32,160}) && !mem_valid({32,33,32}));
    CHECK(!mem_valid(mem_plan(1,896,64)) && !mem_valid(mem_plan(32,8193,64)));
    for (int m=32;m<=128;m+=32) for (int n=32;n<=128;n+=32) {
        int limit=512/std::max(m,n)*32;
        CHECK(mem_valid({m,limit,n}) && !mem_valid({m,limit+32,n}));
    }
    for (int s=0;s<=31;++s) for (int a=-65536;a<=65536;++a)
        CHECK(mem_round(a,s)==std::clamp(int(std::floor(std::ldexp(double(a),-s)+0.5)),-128,127));
    for (int k:{896,1152,2048,4864,6912,8192}) verify_mem(k);
    for (auto type : {GGML_TYPE_Q4_K,GGML_TYPE_Q5_K,GGML_TYPE_Q6_K,GGML_TYPE_Q4_0,GGML_TYPE_Q8_0})
        verify_mem(512,129,161,type,16352);
    verify_mem(128,129,129);
    verify_mem(512,32,32);
    std::puts("MEM_OPT HOST PASS");
}
