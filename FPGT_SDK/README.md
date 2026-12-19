# FPGT Developer Kit v1.0.0-preview

A synchronous C API for signed INT8 × INT8 → INT32 GEMM on Kria KV260.
The C++17 implementation uses the V2.1 driver directly. It requires no model,
llama.cpp or GGML libraries. A failed hardware request returns an error.
There is no CPU fallback.

## Requirements

- Linux AArch64, KV260 with the verified GEMM V2.1 image already running.
- Loaded gemm_v21_dual module, ABI 0x47210201 and exclusive read/write access
  to /dev/gemm_dma_buf_v21. The device may require an authorized root session.
- A trusted loader must maintain /run/ggml-fpga.image as a root-owned regular
  file without group or other write access. Its exact content must be
  `v21 <sha256>` followed by one newline. FPGA manager state must be operating.
  Never create this record manually. Stop if the image is unknown.
- GNU Make, GCC/G++ with C11 and C++17 support. The board script uses Bash,
  coreutils and pgrep. It also uses fuser when available.

## Build

From the SDK directory on Linux, run

~~~sh
make clean
make all
~~~

This builds libfpgt.a, basic_gemm and benchmark. For a Linux cross build use

~~~sh
make clean
make CC=aarch64-linux-gnu-gcc CXX=aarch64-linux-gnu-g++ AR=aarch64-linux-gnu-ar
~~~

Compile C clients with gcc -Iinclude -c and link the object followed by
libfpgt.a using g++. For a host-only test run `make host-test` with native
compilers. This target links a stream mock instead of transport.cpp, never
opens a device and is excluded from the library and both production examples.

## Run on KV260

Copy the SDK directory to writable local storage on the board. Confirm that
no other benchmark or accelerator client is active. Keep the image and
driver unchanged throughout the run. From that directory run

~~~sh
bash run_kv260.sh --idle-confirmed
~~~

The script checks prerequisites, sets the expected digest, rebuilds locally,
runs correctness first and stops on failure. See logs/ for timestamped output.
Process checks cannot detect every workload. The driver enforces exclusive
access. The script does not install firmware, load modules or reset the board.

For individual runs on an idle board with the same prerequisites, use

~~~sh
export GGML_FPGA_IMAGE_SHA256=7181ba166754e6515eb9f6d9fbab409d44664c7225fc625446140d0933e3e526
./basic_gemm && ./benchmark
~~~

This variable is the existing loader convention. Its value is pinned to the
audited V2.1 firmware in the SDK. Setting it alone cannot authenticate a board.

## API example

~~~c
#include "fpgt.h"
int main(void) {
    fpgt_context *ctx = 0;
    int8_t a[] = {2, -3}, b[] = {4, 5, 6, 7};
    int32_t c[2];
    if (fpgt_init(&ctx)) return 1;
    int rc = fpgt_gemm(ctx, 1, 2, 2, a, b, c);
    fpgt_destroy(ctx);
    return rc || c[0] != -10 || c[1] != -11;
}
~~~

Use fpgt_get_device_info for the ABI, buffer sizes and configured limits.
fpgt_get_stats returns the latest call's counters and nanosecond timings.
Jobs count attempts. DMA counters count successful launches and their
requested bytes. All status functions return zero or negative errno.

## Dimensions and limitations

- Contiguous row-major A[M,K], B[K,N], C[M,N]. Supply valid storage for
  every element and keep C separate from both inputs. No transpose is needed.
- M and N are positive uint32_t values subject to addressable memory.
  K is 1 through 8192. Each job uses up to 128 rows and columns rounded up
  to multiples of 32. K is padded to 64 and accumulated entirely in hardware.
  The SDK removes padding. There is no bias, scaling or accumulation into old C.
- One caller per context. Do not share across fork or reprogram a live device.
  On error discard the entire output. EINVAL and EOVERFLOW indicate bad
  arguments. Check identity and permissions for EACCES, driver compatibility
  for EPROTO and device ownership for EBUSY.
- Each transaction uses a five-second polling deadline. A failed transaction
  requests ABORT and disables further jobs on that context. Destroy it and
  inspect driver logs. An armed job can quarantine the driver until board
  recovery by the operator. Do not retry automatically.
- The benchmark uses 128×128×1024, one warm-up and three measured calls.
  The default Makefile uses a single-thread scalar CPU baseline at -O3 with
  tree vectorization disabled. Each metric is a separate median. Job time
  includes DMA, copies, polling and software control. End-to-end effective
  GOPS uses 2×M×N×K divided by elapsed nanoseconds. Output must match exactly
  on every run before speedup is reported.


## Preview scope

The host mock exercises API behavior and packing. The Linux AArch64 build has been cross-compiled and inspected. This preview makes no claim of on-board SDK validation. Firmware, drivers and hardware design files are supplied separately by the platform owner.

See [third-party notices](THIRD_PARTY_NOTICES.md) for upstream terms.
