// Linux V2.1 transport adapted from fpga-linux.cpp. MMIO stays in the driver.
#include "internal.hpp"
#include "fpga-uapi.h"
#include <atomic>
#include <initializer_list>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <fcntl.h>
#include <sched.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <unistd.h>

static_assert(sizeof(gemm_info_old)==32 && offsetof(gemm_info_old,size)==24);
static_assert(sizeof(gemm_info_ex)==48 && offsetof(gemm_info_ex,size)==24);
static_assert(sizeof(gemm_request)==28);

static bool identity() {
    constexpr char digest[] = "7181ba166754e6515eb9f6d9fbab409d44664c7225fc625446140d0933e3e526";
    const char *configured = std::getenv("GGML_FPGA_IMAGE_SHA256");
    if (!configured || std::strcmp(configured,digest)) return false;
    int fd = open("/run/ggml-fpga.image",O_RDONLY|O_NOFOLLOW|O_CLOEXEC|O_NONBLOCK);
    if (fd<0) return false;
    struct stat st{};
    char line[96]{}, expected[96]{};
    int len = std::snprintf(expected,sizeof(expected),"v21 %s\n",digest);
    bool ok = !fstat(fd,&st) && S_ISREG(st.st_mode) && !st.st_uid && !(st.st_mode&022)
              && read(fd,line,sizeof(line))==len && !std::memcmp(line,expected,len);
    close(fd);
    if (!ok) return false;
    FILE *manager = std::fopen("/sys/class/fpga_manager/fpga0/state","r");
    if (!manager) return false;
    ok = std::fgets(line,sizeof(line),manager) && !std::strcmp(line,"operating\n");
    std::fclose(manager);
    return ok;
}

fpgt_context::~fpgt_context() {
    if (owner==getpid())
        for (int ch=0; ch<3; ++ch)
            if (map[ch]) munmap(map[ch],info.buffer_bytes[ch]);
    if (fd>=0) close(fd);
}

static int command(fpgt_context &ctx, unsigned op, unsigned index=0,
                   unsigned value=0, gemm_request *snapshot=nullptr) {
    if (getpid()!=ctx.owner) return -EPERM;
    gemm_request r{};
    r.command=op;
    r.index=index;
    r.value=value;
    if (ioctl(ctx.fd,GEMM_REQUEST,&r)) return -errno;
    if (snapshot) *snapshot=r;
    return 0;
}

int fpgt_context::connect_device() {
    owner=getpid();
    if (!identity()) return -EACCES;
    long page=sysconf(_SC_PAGESIZE);
    if (page<=0) return -EINVAL;
    fd=open("/dev/" GEMM_V21_DEVICE,O_RDWR|O_CLOEXEC|O_NOFOLLOW);
    if (fd<0) return -errno;
    struct stat st{};
    gemm_info_ex ex{};
    if (fstat(fd,&st)) return -errno;
    if (!S_ISCHR(st.st_mode)) return -ENODEV;
    if (ioctl(fd,GEMM_GET_ABI,&info.abi)) return -errno;
    if (info.abi!=GEMM_V21_ABI) return -EPROTO;
    if (ioctl(fd,GEMM_GET_EX,&ex)) return -errno;
    if (!identity()) return -EACCES;
    int rc=command(*this,GEMM_IDLE);
    if (rc) return rc;
    for (int ch=0; ch<3; ++ch) {
        size_t span=((ch==2 ? 65536 : 8192)+page-1)/page*page;
        uint64_t addr=ex.address[ch];
        if (ex.size[ch]!=span || addr%32 || span%32 || addr>UINT32_MAX ||
            span-1>UINT32_MAX-addr) return -EPROTO;
        for (int p=0; p<ch; ++p)
            if (addr<ex.address[p]+ex.size[p] && ex.address[p]<addr+span) return -EPROTO;
        void *ptr=mmap(nullptr,span,PROT_READ|PROT_WRITE,MAP_SHARED,fd,off_t(ch)*page);
        if (ptr==MAP_FAILED) return -errno;
        info.buffer_bytes[ch]=span;
        map[ch]=static_cast<uint8_t *>(ptr);
        if (madvise(ptr,span,MADV_DONTFORK)) return -errno;
    }
    return 0;
}

static int launch(fpgt_context &ctx, unsigned ch, unsigned bytes, const int8_t *src) {
    if (!bytes || bytes%32 || bytes>ctx.info.buffer_bytes[ch]) return -EINVAL;
    if (src) std::memcpy(ctx.map[ch],src,bytes);
    std::atomic_thread_fence(std::memory_order_release);
    int rc=command(ctx,GEMM_LAUNCH,ch,bytes);
    if (!rc) {
        ++ctx.stats.dma_launches;
        ctx.stats.dma_bytes+=bytes;
    }
    return rc;
}

static int transaction(fpgt_context &ctx, unsigned m, unsigned n, unsigned chunks) {
    constexpr unsigned CHUNKS=0, CONTROL=4, STATUS=8, TILE=12;
    constexpr unsigned BUSY=1, DONE=2, ERROR_BIT=4;
    auto deadline=Timer::now()+std::chrono::seconds(5);
    gemm_request r{};
    int rc=command(ctx,GEMM_IDLE);
    if (rc) return rc;
    if ((rc=command(ctx,GEMM_READ,STATUS,0,&r))) return rc;
    if (r.value&(BUSY|ERROR_BIT)) return -EIO;
    for (unsigned reg : {TILE, CHUNKS}) {
        unsigned value=reg==TILE ? (n<<8)|m : chunks;
        if ((rc=command(ctx,GEMM_WRITE,reg,value))) return rc;
        if ((rc=command(ctx,GEMM_READ,reg,0,&r))) return rc;
        if (r.value!=value) return -EIO;
    }
    const unsigned result=4*m*n;
    if ((rc=launch(ctx,2,result,nullptr))) return rc;
    std::atomic_thread_fence(std::memory_order_seq_cst);
    if ((rc=command(ctx,GEMM_WRITE,CONTROL,1))) return rc;

    const int8_t *input[]={ctx.x,ctx.w};
    const unsigned bytes[]={64*m,64*n};
    unsigned sent[2]{};
    bool complete[3]{};
    while (Timer::now()<deadline) {
        if (sent[0]) {
            if ((rc=command(ctx,GEMM_READ,STATUS,0,&r))) return rc;
            if (r.value&ERROR_BIT) return -EIO;
            for (int ch=0; ch<3; ++ch) {
                unsigned sr=r.dma_status[ch];
                if (sr & (0x770u|0x4000u|8u|1u)) return -EIO;
                complete[ch]=(sr&0x1002u)==0x1002u;
            }
            if (sent[0]==chunks && sent[1]==chunks && complete[0] && complete[1] &&
                complete[2] && (r.value&(BUSY|DONE))==DONE) {
                if (r.received!=result) return -EIO;
                if ((rc=command(ctx,GEMM_FINISH))) return rc;
                std::atomic_thread_fence(std::memory_order_acquire);
                return 0;
            }
        }
        bool progress=false;
        for (unsigned ch=0; ch<2; ++ch) {
            if (sent[ch]<chunks && (!sent[ch] || complete[ch])) {
                rc=launch(ctx,ch,bytes[ch],input[ch]+sent[ch]*bytes[ch]);
                if (rc) return rc;
                ++sent[ch];
                progress=true;
            }
        }
        if (!progress) sched_yield();
    }
    return -ETIMEDOUT;
}

int fpgt_context::run_job(unsigned m, unsigned n, unsigned chunks) {
    if (owner!=getpid()) return -EPERM;
    int rc=transaction(*this,m,n,chunks);
    if (rc) command(*this,GEMM_ABORT);
    return rc;
}
