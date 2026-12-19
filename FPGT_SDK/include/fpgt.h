#ifndef FPGT_H
#define FPGT_H
#include <stdint.h>
#ifdef __cplusplus
extern "C" {
#endif

typedef struct fpgt_context fpgt_context;
typedef struct {
    uint32_t abi, max_tile, max_k;
    uint64_t buffer_bytes[3]; /* feature, weight, result */
    char version[8];
} fpgt_device_info;

typedef struct {
    uint64_t jobs, failed_jobs, dma_launches, dma_bytes;
    uint64_t pack_ns, job_ns, unpack_ns, total_ns;
    int error;
} fpgt_stats;

/* Synchronous, one caller per context. Returns 0 or negative errno. */
int fpgt_init(fpgt_context **out);
int fpgt_get_device_info(const fpgt_context *ctx, fpgt_device_info *out);
/* Contiguous row-major A[M,K], B[K,N], C[M,N]. C must not overlap inputs.
   Discard all of C on any error. */
int fpgt_gemm(fpgt_context *ctx, uint32_t M, uint32_t N, uint32_t K,
              const int8_t *A, const int8_t *B, int32_t *C);
int fpgt_get_stats(const fpgt_context *ctx, fpgt_stats *out);
void fpgt_destroy(fpgt_context *ctx);

#ifdef __cplusplus
}
#endif
#endif
