#include "internal.hpp"
#include <algorithm>
#include <cstring>
#include <new>

int fpgt_init(fpgt_context **out) {
    if (!out) return -EINVAL;
    *out = nullptr;
    auto *ctx = new(std::nothrow) fpgt_context;
    if (!ctx) return -ENOMEM;
    int rc = ctx->connect_device();
    if (rc) delete ctx;
    else *out = ctx;
    return rc;
}

void fpgt_destroy(fpgt_context *ctx) { delete ctx; }

int fpgt_get_device_info(const fpgt_context *ctx, fpgt_device_info *out) {
    if (!ctx || !out) return -EINVAL;
    *out = ctx->info;
    return 0;
}

int fpgt_get_stats(const fpgt_context *ctx, fpgt_stats *out) {
    if (!ctx || !out) return -EINVAL;
    *out = ctx->stats;
    return 0;
}

// Each 32-wide K strip contains m feature beats and n weight beats.
// Weight beats contain adjacent columns of B, not adjacent K values.
static void pack(fpgt_context &ctx, const int8_t *a, const int8_t *b,
                 size_t N, size_t K, unsigned rows, unsigned cols,
                 unsigned m, unsigned n, unsigned k) {
    std::memset(ctx.x,0,m*k);
    std::memset(ctx.w,0,n*k);
    for (unsigned z=0; z<K; z+=32) {
        unsigned depth = std::min<size_t>(32,K-z);
        for (unsigned r=0; r<rows; ++r)
            std::memcpy(ctx.x+z*m+r*32, a+r*K+z, depth);
        for (unsigned c=0; c<cols; c+=32)
            for (unsigned t=0; t<depth; ++t)
                std::memcpy(ctx.w+z*n+(c+t)*32, b+(z+t)*N+c, std::min(32u,cols-c));
    }
}

static void unpack(const uint8_t *src, int32_t *out, size_t stride,
                   unsigned rows, unsigned cols, unsigned m) {
    for (unsigned c=0; c<cols; c+=32)
        for (unsigned r=0; r<rows; ++r)
            for (unsigned l=0; l<std::min(32u,cols-c); ++l) {
                auto p = src+4*(c*m+r*32+l);
                uint32_t bits = p[0] | uint32_t(p[1])<<8 | uint32_t(p[2])<<16 | uint32_t(p[3])<<24;
                out[r*stride+c+l] = bits<=INT32_MAX ? int32_t(bits) : -1-int32_t(~bits);
            }
}

int fpgt_gemm(fpgt_context *ctx, uint32_t M, uint32_t N, uint32_t K,
              const int8_t *A, const int8_t *B, int32_t *C) {
    if (!ctx) return -EINVAL;
    const auto start = Timer::now();
    auto &s = ctx->stats;
    s = {};
    auto finish = [&](int rc) {
        s.total_ns = elapsed(start);
        return s.error = rc;
    };
    if (!A || !B || !C || !M || !N || !K || K>8192) return finish(-EINVAL);
    if (M>PTRDIFF_MAX/K || N>PTRDIFF_MAX/K || M>PTRDIFF_MAX/sizeof(*C)/N)
        return finish(-EOVERFLOW);
    if (!ctx->healthy) return finish(-EIO);
    unsigned k = (K+63)/64*64;
    for (size_t i=0; i<M; i+=128) {
        unsigned rows = std::min<size_t>(128,M-i), m = (rows+31)/32*32;
        for (size_t j=0; j<N; j+=128) {
            unsigned cols = std::min<size_t>(128,N-j), n = (cols+31)/32*32;
            auto t = Timer::now();
            pack(*ctx,A+i*K,B+j,N,K,rows,cols,m,n,k);
            s.pack_ns += elapsed(t);
            ++s.jobs;
            t = Timer::now();
            int rc = ctx->run_job(m,n,k/64);
            s.job_ns += elapsed(t);
            if (rc) {
                ++s.failed_jobs;
                ctx->healthy = false;
                return finish(rc);
            }
            t = Timer::now();
            unpack(ctx->map[2],C+i*N+j,N,rows,cols,m);
            s.unpack_ns += elapsed(t);
        }
    }
    return finish(0);
}
