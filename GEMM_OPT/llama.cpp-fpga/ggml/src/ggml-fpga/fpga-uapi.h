// SPDX-License-Identifier: MIT
#ifndef GGML_FPGA_UAPI_H
#define GGML_FPGA_UAPI_H

#include <linux/ioctl.h>
#include <linux/types.h>

// Fixed-width wire layout. No userspace pointers or kernel-internal types.
struct gemm_info_old {
    __aligned_u64 address[3];
    __u32 size;
    __u32 reserved;
};

struct gemm_info_ex {
    __aligned_u64 address[3];
    __aligned_u64 size[3];
};

#define GEMM_GET_OLD _IOR('G', 1, struct gemm_info_old)
#define GEMM_GET_EX  _IOR('G', 2, struct gemm_info_ex)

#define GEMM_MEM_DEVICE "gemm_dma_buf_mem_opt"
#define GEMM_MEM_ABI 0x47010102U
#define GEMM_MEM_LIMIT _IOR('G', 5, __u32)
#define GEMM_V21_DEVICE "gemm_dma_buf_v21"
#define GEMM_V21_ABI 0x47210201U

enum gemm_command {
    GEMM_IDLE = 1,
    GEMM_WRITE,
    GEMM_READ,
    GEMM_LAUNCH,
    GEMM_FINISH,
    GEMM_ABORT
};

struct gemm_request {
    __u32 command;
    __u32 index;
    __u32 value;
    __u32 dma_status[3];
    __u32 received;
};

#define GEMM_GET_ABI _IOR('G', 3, __u32)
#define GEMM_REQUEST _IOWR('G', 4, struct gemm_request)

#endif
