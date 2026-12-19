#include "fpgt.h"
#include <errno.h>
#include <inttypes.h>
#include <stdio.h>
#include <stdlib.h>

static uint32_t seed = 42;
static int8_t sample(void) {
    seed = seed*1664525u + 1013904223u;
    return (int8_t)((int)(seed>>24)-128);
}

static int check(fpgt_context *ctx, unsigned M, unsigned N, unsigned K, int mode) {
    int8_t *a=malloc(M*K), *b=malloc(K*N);
    int32_t *c=malloc(M*N*sizeof(*c));
    int ok=0;
    if (!a || !b || !c) goto done;
    for (unsigned i=0; i<M*K; ++i) a[i]=mode==1 ? -128 : mode==2 ? 0 : sample();
    for (unsigned i=0; i<K*N; ++i) b[i]=mode==1 ? (i%2 ? 127 : -128) : sample();

    int rc=fpgt_gemm(ctx,M,N,K,a,b,c);
    fpgt_stats s;
    if (fpgt_get_stats(ctx,&s)) goto done;
    if (rc || s.failed_jobs || s.jobs!=((M+127)/128)*((N+127)/128) ||
        s.dma_launches!=s.jobs*(2*((K+63)/64)+1)) {
        fprintf(stderr,"rc=%d jobs=%" PRIu64 " failed=%" PRIu64 " launches=%" PRIu64 "\n",
                rc,s.jobs,s.failed_jobs,s.dma_launches);
        goto done;
    }
    for (unsigned i=0; i<M; ++i)
        for (unsigned j=0; j<N; ++j) {
            int64_t ref=0;
            for (unsigned k=0; k<K; ++k) ref+=(int64_t)a[i*K+k]*b[k*N+j];
            if (c[i*N+j]!=ref) {
                fprintf(stderr,"C[%u,%u] expected=%" PRId64 " actual=%" PRId32 "\n",
                        i,j,ref,c[i*N+j]);
                goto done;
            }
        }
    ok=1;
done:
    printf("%ux%ux%u %s %s\n",M,N,K,mode==1?"extremes":mode==2?"zero":"random",ok?"PASS":"FAIL");
    free(c);
    free(b);
    free(a);
    return ok;
}

static int invalid(fpgt_context *ctx) {
    int8_t a=0,b=0;
    int32_t c=123;
    return fpgt_init(NULL)==-EINVAL &&
        fpgt_gemm(NULL,1,1,1,&a,&b,&c)==-EINVAL &&
        fpgt_gemm(ctx,1,1,1,NULL,&b,&c)==-EINVAL &&
        fpgt_gemm(ctx,1,1,1,&a,NULL,&c)==-EINVAL &&
        fpgt_gemm(ctx,1,1,1,&a,&b,NULL)==-EINVAL &&
        fpgt_gemm(ctx,0,1,1,&a,&b,&c)==-EINVAL &&
        fpgt_gemm(ctx,1,0,1,&a,&b,&c)==-EINVAL &&
        fpgt_gemm(ctx,1,1,0,&a,&b,&c)==-EINVAL &&
        fpgt_gemm(ctx,1,1,8193,&a,&b,&c)==-EINVAL &&
        fpgt_gemm(ctx,UINT32_MAX,UINT32_MAX,1,&a,&b,&c)==-EOVERFLOW && c==123;
}

int main(void) {
    fpgt_context *ctx=NULL;
    int rc=fpgt_init(&ctx);
    if (rc) {
        fprintf(stderr,"FAIL fpgt_init rc=%d\n",rc);
        return 1;
    }
    fpgt_device_info info;
    int ok=!fpgt_get_device_info(ctx,&info);
    if (ok) printf("Device %s ABI=0x%08" PRIx32 " max K=%u\n",info.version,info.abi,info.max_k);
    ok=ok && invalid(ctx);
    printf("Invalid arguments %s\n",ok?"PASS":"FAIL");
    const unsigned cases[][4]={
        {32,32,64,0},{32,96,128,0},{128,128,8192,1},{1,1,1,0},
        {33,65,67,0},{129,257,65,0},{32,96,128,2},{128,128,8192,0}
    };
    for (size_t i=0; ok && i<sizeof(cases)/sizeof(cases[0]); ++i)
        ok=check(ctx,cases[i][0],cases[i][1],cases[i][2],cases[i][3]);
    fpgt_destroy(ctx);
    puts(ok?"Correctness PASS":"Correctness FAIL");
    return !ok;
}
