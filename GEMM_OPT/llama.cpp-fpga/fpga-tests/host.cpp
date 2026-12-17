#include "ggml-fpga.h"
#include "ggml-cpu.h"
#include "ggml-backend-impl.h"
#include "fpga-internal.h"
#include <algorithm>
#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <random>
#include <vector>
#define CHECK(x) do { if (!(x)) { std::fprintf(stderr,"FAIL line %d: %s\n",__LINE__,#x); std::exit(1); } } while (0)
using namespace fpga;

#ifdef _WIN32
static bool fail_alloc = false;
void * operator new(size_t bytes, const std::nothrow_t &) noexcept {
    if (fail_alloc) return nullptr;
    try { return ::operator new(bytes); } catch (...) { return nullptr; }
}
#endif

struct golden {
    int k;
    std::vector<int8_t> q;
    std::vector<float> scale;
    golden(int rows, int k) : k(k), q(rows*k), scale(rows) {}
    void set(int r, const float * src) {
        float peak = 0;
        for (int z=0; z<k; ++z) peak=std::max(peak,std::fabs(src[z]));
        scale[r] = peak ? peak/127 : 1;
        for (int z=0; z<k; ++z) {
            const float v = src[z]/scale[r];
            q[r*k+z] = int8_t(std::copysign(std::floor(std::fabs(double(v))+0.5),v));
        }
    }
    int at(int r,int z) const {
        return z<k && size_t(r)<scale.size() ? q[r*k+z] : 0;
    }
};

struct loopback : linux_transport {
    std::vector<uint8_t> staging[3] = {std::vector<uint8_t>(8192),std::vector<uint8_t>(8192),std::vector<uint8_t>(65536)};
    size_t length=0;
    bool flushed[3]={};
    dma_buffer buffer(unsigned ch) override {
        CHECK(ch<3);
        return {staging[ch].data(),(ch+1)*65536u,staging[ch].size()};
    }
    bool sync(unsigned ch,size_t bytes,bool for_cpu) override {
        if (for_cpu) {
            CHECK(ch==2 && bytes==length);
            return finish(staging[2].data(),bytes);
        }
        flushed[ch]=true;
        return true;
    }
    bool launch(unsigned ch,uint32_t address,size_t bytes) override {
        CHECK(flushed[ch] && address==buffer(ch).address);
        flushed[ch]=false;
        if (ch==2) {
            length=bytes;
            return start_output(bytes);
        }
        return packet(ch,reinterpret_cast<const int8_t *>(staging[ch].data()),bytes);
    }
    uint8_t * result_mapping() override { return staging[2].data(); }
    size_t received_bytes() override { return length; }
    golden & a;
    golden & b;
    int i=0,j=0,m=0,n=0,c=0, sent[2]={}, wait[2]={};
    bool armed=false, running=false, fail=false, recovered=false, bad_read=false, stuck=false;
    std::vector<int8_t> data[2];
    loopback(golden & a,golden & b): a(a),b(b) {}
    bool idle() override { return !running; }
    bool write(unsigned offset,uint32_t value) override {
        if (offset==12) { m=value&255; n=value>>8; }
        else if (offset==0) c=value;
        else {
            CHECK(offset==4 && value==1 && armed);
            running=true;
            for(int ch=0;ch<2;++ch) { sent[ch]=0; data[ch].clear(); wait[ch]=0; }
        }
        return true;
    }
    bool done() { return running && sent[0]==c && sent[1]==c && !wait[0] && !wait[1]; }
    bool read(unsigned off,uint32_t & out) override {
        out=off==12 ? (n*256+m+bad_read) : off==0 ? c : done() ? 2 : running ? 1 : 0;
        return true;
    }
    bool start_output(size_t bytes) {
        CHECK(!running && bytes==size_t(m*n*4));
        CHECK(m==((std::min(128,int(a.scale.size())-i)+31)/32)*32);
        CHECK(n==((std::min(128,int(b.scale.size())-j)+31)/32)*32);
        CHECK(c==(a.k+63)/64);
        return armed=true;
    }
    bool packet(unsigned ch,const int8_t * ptr,size_t size) {
        CHECK(running && !wait[ch] && size==size_t(64*(ch?n:m)) && sent[ch]<c);
        for (int z=0;z<64;++z) {
            const int k=sent[ch]*64+z;
            if (!ch) {
                for (int r=0;r<m;++r) CHECK(ptr[(z/32*m+r)*32+z%32]==a.at(i+r,k));
            } else {
                for (int s=0;s<n;++s) CHECK(ptr[(z/32*n+s/32*32+z%32)*32+s%32]==b.at(j+s,k));
            }
        }
        data[ch].insert(data[ch].end(),ptr,ptr+size);
        ++sent[ch];
        wait[ch]=ch+1;
        return true;
    }
    state poll(unsigned ch) override {
        if (fail && ch==0) return state::failed;
        if (stuck) return state::active;
        if (ch==2) return done()?state::complete:state::active;
        if (wait[ch]) --wait[ch];
        return wait[ch]?state::active:state::complete;
    }
    bool finish(uint8_t * out,size_t size) {
        CHECK(done() && size==size_t(m*n*4));
        for (int r=0;r<m;++r) for (int s=0;s<n;++s) {
            int32_t sum=0;
            for (int z=0;z<c*64;++z) {
                sum += int(data[0][(z/32*m+r)*32+z%32])*int(data[1][(z/32*n+s/32*32+z%32)*32+s%32]);
            }
            int64_t ref=0;
            for (int z=0;z<a.k;++z) ref+=int64_t(a.at(i+r,z))*b.at(j+s,z);
            CHECK(sum==ref);
            auto * dst=out+4*((s/32*m+r)*32+s%32);
            for (int h=0;h<4;++h) dst[h]=uint32_t(sum)>>(8*h);
            CHECK(decode(dst)==ref);
        }
        running=armed=false;
        i+=m;
        if (size_t(i)>=a.scale.size()) { i=0;j+=n; }
        if (size_t(j)>=b.scale.size()) j=0;
        return true;
    }
    bool reset_all() override { recovered=true;running=armed=false;return false; }
};

static size_t room() { return 1024*mib; }
static void run(int m,int k,int n,ggml_type type,bool numerical=false) {
    auto * ctx=ggml_init({size_t(32*mib),nullptr,false});
    CHECK(ctx);
    auto * w=ggml_new_tensor_2d(ctx,type,k,n);
    auto * x=ggml_new_tensor_2d(ctx,GGML_TYPE_F32,k,m);
    auto * y=ggml_mul_mat(ctx,w,x);
    std::vector<uint8_t> aligned(ggml_nbytes(w)+256);
    w->data=reinterpret_cast<void *>((uintptr_t(aligned.data())+255) & ~uintptr_t(255));
    auto * buffer=ggml_backend_cpu_buffer_from_ptr(w->data,ggml_nbytes(w));
    ggml_backend_buffer_set_usage(buffer,GGML_BACKEND_BUFFER_USAGE_WEIGHTS);
    w->buffer=buffer;
    CHECK((reject(*y)==nullptr)==(type!=GGML_TYPE_F16));
    const auto rows=x->ne[1];
    x->ne[1]=1; CHECK(reject(*y)); x->ne[1]=31; CHECK(reject(*y)); x->ne[1]=rows;
    w->ne[0]=8193; CHECK(reject(*y)); w->ne[0]=k;
    x->nb[1]++; CHECK(reject(*y)); x->nb[1]--;
    std::mt19937 rng(2709);
    std::uniform_real_distribution<float> random(-1,1);
    golden a(m,k), b(n,k);
    float * src=static_cast<float *>(x->data);
    for (int r=0;r<m;++r) {
        for (int z=0;z<k;++z) src[r*k+z]=r==0?0:random(rng);
        if (!numerical && r==1) src[r*k+k-1]=-500;
        a.set(r,src+r*k);
    }
    std::vector<float> raw(k*n);
    for(auto & v:raw) v=random(rng);
    std::fill_n(raw.begin(),k,0);
    CHECK(ggml_quantize_chunk(type,raw.data(),w->data,0,n,k,nullptr)==ggml_nbytes(w));
    for(int s=0;s<n;++s) {
        ggml_get_type_traits(type)->to_float(static_cast<uint8_t *>(w->data)+s*w->nb[1],raw.data(),k);
        b.set(s,raw.data());
    }
    runtime hw;
    auto * mock=new loopback(a,b);
    hw.io.reset(mock);
    hw.healthy=true;
    stats p;
    p.enabled=true;
    {
        cache panels(2*mib,p,room);
        CHECK(multiply(*y,hw,panels));
        CHECK(p.jobs==uint64_t((m+127)/128*((n+127)/128)));
        CHECK(p.peak<=2*mib && p.peak>0);
        if (numerical) {
            CHECK(multiply(*y,hw,panels));
            CHECK(p.hits==uint64_t((n+127)/128));
            w->view_offs+=32;
            CHECK(!panels.find(*w,0,128,k));
            w->view_offs-=32;
            panels.trim(0);
            CHECK(!p.allocated && !panels.find(*w,0,128,k));
        }
    }
    CHECK(!p.allocated);
    cache none(0,p,room);
    CHECK(!none.insert(*w,0,32,64));
    cache pressure(mib,p,[]()->size_t{return 0;});
    CHECK(!pressure.insert(*w,0,32,64));
#ifdef _WIN32
    {
        cache refused(2*mib,p,room);
        fail_alloc=true;
        CHECK(!refused.insert(*w,0,32,64) && !p.allocated);
        fail_alloc=false;
    }
#endif
    auto * result=static_cast<float *>(y->data);
    for(int r=0;r<m;++r) for(int s=0;s<n;++s) {
        int64_t ref=0;
        for(int z=0;z<k;++z) ref+=int64_t(a.at(r,z))*b.at(s,z);
        CHECK(result[r*n+s]==float(ref)*a.scale[r]*b.scale[s]);
    }
    if(numerical) {
        std::vector<float> got(result,result+m*n);
        auto * graph=ggml_new_graph(ctx);
        ggml_build_forward_expand(graph,y);
        CHECK(ggml_graph_compute_with_ctx(ctx,graph,1)==GGML_STATUS_SUCCESS);
        double sq=0,den=0,maxerr=0;
        for(int t=0;t<m*n;++t) {
            const double d=double(result[t])-got[t];
            CHECK(std::isfinite(d));
            sq+=d*d;den+=double(result[t])*result[t];maxerr=std::max(maxerr,std::fabs(d));
        }
        std::printf("%s max=%.8g relative_l2=%.8g nmse=%.8g\n",ggml_type_name(type),maxerr,std::sqrt(sq/den),sq/den);
        CHECK(den>0 && sq/den<=5e-4);
    }
    w->buffer=nullptr;
    ggml_backend_buffer_free(buffer);
    ggml_free(ctx);
    std::printf("PASS %d %d %d\n",m,k,n);
}

int main() {
    std::setbuf(stdout,nullptr);
    ggml_cpu_init();
    auto * reg=ggml_backend_fpga_reg();
    CHECK(!reg->iface.get_device_count(reg));
    CHECK(cache_limit()==256*mib);
#ifdef _WIN32
    for (int cap : {0,128,256,512,768,1024}) {
        char text[64];
        std::sprintf(text,"GGML_FPGA_CACHE_MIB=%d",cap);
        _putenv(text);
        CHECK(cache_limit()==size_t(cap)*mib);
    }
    _putenv("GGML_FPGA_CACHE_MIB=invalid");
    CHECK(cache_limit()==0);
    _putenv("GGML_FPGA_CACHE_MIB=256");
#endif
    CHECK(valid_dma(32,2048,2048) && !valid_dma(33,32,32) && !valid_dma(0xffffffe0u,64,64));
    CHECK(!(shape{0,64,32}.valid()) && !(shape{64,8193,32}.valid()) && !(shape{32,64,33}.valid()));
    const uint8_t lo[]={0,0,0,128},hi[]={255,255,255,127};
    CHECK(decode(lo)==INT32_MIN && decode(hi)==INT32_MAX);
    float f[]={127,-127,0.5f,-0.5f,0};
    int8_t q[5];float scale;
    CHECK(quantize(f,5,q,scale) && scale==1 && q[2]==1 && q[3]==-1);
    f[0]=NAN;CHECK(!quantize(f,5,q,scale));
    f[0]=INFINITY;CHECK(!quantize(f,5,q,scale));
    for (int mode=0; mode<3; ++mode) {
        golden a(32,64),b(32,64);
        runtime hw;
        auto * io=new loopback(a,b);
        hw.io.reset(io);hw.healthy=true;
        io->bad_read=mode==0;io->fail=mode==1;io->stuck=mode==2;
        uint8_t out[4096]; stats p;
        CHECK(!hw.run({32,64,32},a.q.data(),b.q.data(),out,p,std::chrono::milliseconds(2)));
        CHECK(!hw.healthy && io->recovered);
    }
    for(int m=32;m<=128;m+=32) for(int n=32;n<=128;n+=32) run(m,64,n,GGML_TYPE_Q8_0);
    for(shape s : {shape{32,896,128},{64,896,128},{96,1152,96},{128,2048,128},{32,4864,128},
                    {32,6912,128},{32,8192,128},{128,8192,128},{160,96,160}}) run(s.m,s.k,s.n,GGML_TYPE_Q8_0);
    run(129,65,129,GGML_TYPE_F16);
    for(auto t:{GGML_TYPE_Q4_K,GGML_TYPE_Q6_K,GGML_TYPE_Q4_0,GGML_TYPE_Q5_K,GGML_TYPE_Q8_0}) run(64,1024,128,t,true);
    std::puts("ALL PASS");
    return 0;
}
