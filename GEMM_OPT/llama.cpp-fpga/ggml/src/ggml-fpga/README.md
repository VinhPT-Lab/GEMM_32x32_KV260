# GGML FPGA backend for KV260 GEMM V2.1 and V1 MEM_OPT

Experimental synchronous ACCEL backend. Linux builds include a transport for the exclusive V2.1 kernel ABI. Missing or incompatible drivers expose zero devices. It never uses a software emulator for inference.

## Build and opt in

From the llama.cpp root on ARM64 Linux:

~~~sh
cmake -S . -B build-fpga -DCMAKE_BUILD_TYPE=Release -DGGML_FPGA=ON -DGGML_BLAS=OFF
cmake --build build-fpga -j2 --target llama-cli llama-bench llama-perplexity test-backend-ops
~~~

To override the built-in transport with another verified adapter add -DGGML_FPGA_DRIVER:FILEPATH=/absolute/path/to/adapter.cpp. Use -DGGML_BACKEND_DL=ON -DBUILD_SHARED_LIBS=ON for modules or disable both for a static build. GGML_FPGA defaults to OFF. Configure the environment before process startup. Set GGML_FPGA_MODE to v21 or mem_opt before startup. Missing or invalid values select off. The built-in transport requires an operating FPGA manager and a trusted loader record in /run/ggml-fpga.image containing the mode, one space, the approved lowercase SHA-256 and a newline. Set GGML_FPGA_IMAGE_SHA256 independently to the approved hash. See FPGA_DUAL_MODE_IMPLEMENTATION_REPORT.md in the parent workspace for trust assumptions and deployment limits. Missing hardware, permission, ABI or lease must give zero devices.

~~~sh
export GGML_FPGA_MODE=v21 GGML_FPGA_IMAGE_SHA256="$APPROVED_SHA256"
export GGML_FPGA_CACHE_MIB=256 GGML_FPGA_PROFILE=1
build-fpga/bin/test-backend-ops -b FPGA -o MUL_MAT
build-fpga/bin/llama-cli -m "$MODEL" -ngl 0 --no-repack -t 4 -b 512 -ub 512 -n 32 -p "$PROMPT" --single-turn
GGML_FPGA_PROFILE=0 build-fpga/bin/llama-bench -m "$MODEL" -ngl 0 --repack 0 -t 4 -b 512 -ub 512 -p 32,64,96,128,256,512 -n 32 -r 3 -o jsonl
build-fpga/bin/llama-perplexity -m "$MODEL" --no-repack -ngl 0 -t 4 -c 512 -b 512 -ub 512 -f "$CORPUS"
export GGML_FPGA_MODE=off
~~~

Repeat the same commands with mode off for a CPU baseline. Verify actual FPGA jobs in a profiling run. A successful CLI invocation can run entirely on CPU. Keep BLAS and GPU off for this comparison. The scheduler chooses by buffer compatibility and backend priority.

## Scope and accuracy

MUL_MAT only. W[K,N] uses Q4_K, Q6_K, Q4_0, Q5_K or Q8_0 with a valid GGML row. X[K,M] and Y[N,M] are F32. Only dense 2D CPU or CPU_Mapped tensors, default precision, no external scales. M >= 32, N positive, K in 1..8192. No model filters. Decode and unsupported operations stay on other backends. No CPU kernel modifications.

This changes numerical behavior. Dequantize each GGUF weight row with GGML traits. Use one scale max(abs(row))/127 across the whole K for each feature row and output channel. Zero rows use 1. Round half away from zero, clamp to [-127,127], then zero pad. Reject nonfinite inputs and unusable scales. V2.1 returns float(C32)*sx*sw. MEM_OPT uses row-major INT8 DMA, independently shifts each K tile and adds float(C8)*2^shift*sx*sw on the host. Its separate /dev/gemm_dma_buf_mem_opt ABI 0x47010102 uses three 16 KiB buffers. Treat MEM_OPT as experimental pending validation of the resized RTL and driver. Validate model quality independently. A compute failure invalidates the request. Discard partial output and KV state before retrying with a new CPU context.

## V2.1 adapter contract

The Linux transport opens /dev/gemm_dma_buf_v21 once per process. It requires GEMM_GET_ABI = 0x47210201, GET_EX and the bounded request ioctl in fpga-uapi.h. It rejects the old shared /dev/gemm_dma_buf. The kernel must own all four MMIO regions, check the V2.1 DT declaration and read-only TILE_CONFIG sanity, and lease three coherent mappings to one opener. The lease stays with the runtime until process shutdown. Do not fork or change overlays while using it.

The kernel ABI uses GET_EX with three 64-bit addresses then three 64-bit sizes. mmap selectors are 0, 1 and 2 times the system page size. Required spans are 8192, 8192 and 65536 bytes rounded up to pages. No /dev/mem or arbitrary DMA address submission. The kernel serializes access to its MMIO, launches transfers only to the leased buffers and returns DMA status with each accelerator status poll. Output is read directly after the completion barrier.

Alternative implementations of fpga::probe_linux() must meet the same contract:

- GEMM base 0xA0000000. Provide ordered 32-bit read/write with device barriers and posted-write completion. K_CHUNKS at 0, START at 4, STATUS at 8 (busy/done/error), TILE_CONFIG at 12. Idle must include clean DMA state. The host checks both configuration readbacks.
- Return validated mapping, DMA bus address and capacity for each channel. Use 32-byte alignment and 32-bit addressing. Implement sync for CPU/device ownership, including cache maintenance for noncoherent mappings. CPU fences alone do not flush caches or order device I/O.
- Arm S2MM channel 2 before START. Launch one simple packet per channel 0/1 per chunk. A launch must clear stale completion, program address before length and return promptly. Poll must expose current completion or errors independently. Completion means safe buffer reuse. Verify actual S2MM length in received_bytes. Recovery requires a shared reset of DMA, core and streams. The built-in driver quarantines an interrupted job until a full board reboot because there is no verified shared software reset. CLEAR cannot abort. Unrecoverable failures quarantine the runtime.
- M and N tiles use the next multiple of 32 up to 128. Write (Nt << 8) | Mt before every job. Kt = ceil(K/64)*64. Send 64*Mt and 64*Nt bytes per chunk, receive 4*Mt*Nt bytes per job. Input TLAST on beats 2*Mt-1 and 2*Nt-1. Result TLAST on Mt*Nt/8-1. All beat indices start at zero.
- Within a chunk feature beat b*Mt+r stores K lane l. Weight beat b*Nt+32*g+t stores channel lane l. Result beat 4*(g*Mt+r)+h holds eight signed little-endian INT32 lanes for channels 32*g+8*h+u. No shift or saturation.

## Cache and profiling

The backend context owns a persistent cache for GGML weight buffers. It stores an exact source panel snapshot and compares it on each hit after matching tensor, buffer, layout, mode and version. Snapshots count against the cache budget. Each packed panel is reused across M tiles even when caching is disabled. The cache admits panels until full and bypasses further insertions. GGML_FPGA_CACHE_MIB defaults to 256, 0 disables it. Invalid input disables it. Linux accounts for metadata and page rounding, reserves 512 MiB headroom plus scratch and samples MemAvailable and cgroup limits. Additional allocations can still fail under contention.

GGML_FPGA_PROFILE=1 emits an FPGA_PROFILE JSON record on backend destruction. Times are monotonic nanoseconds. Total covers the graph split. job includes submit and poll, plus receive. Do not add nested counters. w_deq/w_quant/w_pack, x_quant/x_pack, lookup, config, job, unpack and deq are separate intervals. Shapes are [M,K,N,calls]. Useful MACs exclude padding. Physical MACs are calculated from configured tiles. Rejected probes are process-wide scheduler queries, not execution counts. No internal cycles, stalls, energy or speedup can be inferred from these counters alone.
