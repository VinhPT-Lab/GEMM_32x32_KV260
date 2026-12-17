# KV260 deployment

Use **one** image, overlay and driver per session. V2_1 uses mode v21, module gemm_v21_dual and ABI 0x47210201. MEM_OPT uses mode mem_opt, module gemm_mem_opt and ABI 0x47010102. Each identity.json names its exact firmware, compatible and BTT widths. The two hardware ABIs are distinct.

## Before programming

From KV260_DEPLOY on the target, install Python 3, device-tree-compiler with fdtget and fdtoverlay, build tools and matching kernel headers. Select the primary package below or set pkg=MEM_OPT and mode=mem_opt together.

~~~sh
set -eu
pkg=V2_1
mode=v21
(cd "$pkg" && sha256sum -c SHA256SUMS && cd app && sha256sum -c SHA256SUMS && cd ../driver && sha256sum -c SHA256SUMS)
(cd LLAMA_CPP && sha256sum -c kv260_dual_mode_bin.sha256)
python3 -B preflight.py "$mode"
make -C "$pkg/driver" KDIR="/lib/modules/$(uname -r)/build"
~~~

For offline DT merge supply a base DTB as the second argument. The live check uses /sys/firmware/devicetree/base. Check fpga_full, zynqmp_clk 71, actual PL clock, resets, bridges and /proc/iomem including translated buses. Stop on any mismatch, active accelerator, conflicting resource, DMAengine, UIO, XRT owner or pending lease.

## Trusted load and identity

Use the board's approved FPGA manager loader. Invalidate the stale record before any change. Verify the app firmware against an independently approved digest and the identity manifest. Stage only the selected app files for the loader. Ensure firmware-name resolves to those exact bytes. Apply the corresponding DTBO via the trusted loader once and verify the loaded image, manager state operating, live compatible, MMIO ranges and exclusive ownership. No board-specific loader is bundled. Neither device exposes an immutable hardware ID. DT and software ABI alone cannot prove the loaded image.

Only the trusted loader may publish /run/ggml-fpga.image after verification. The backend requires a root-owned regular file without group or other write access, containing mode, one space, lowercase SHA256 and LF. Never create it manually to bypass verification. Stop if the loader or identity evidence is unavailable.

Load only the selected module after these checks. For v21 use sudo insmod V2_1/driver/gemm_v21_dual.ko. For mem_opt use sudo insmod MEM_OPT/driver/gemm_mem_opt.ko btt_bits=26. Verify /dev/gemm_dma_buf_v21 or /dev/gemm_dma_buf_mem_opt, GET_ABI, GET_EX, idle state and exclusive lease. Do not change the overlay while a client or module is active. Close clients, unload the driver and invalidate the record before unloading hardware.

## Userspace

Extract in a clean directory with tar preserving symlinks. CPU-only execution can use GGML_FPGA_MODE=off without loading PL. For hardware proceed only after all gates above. APPROVED_SHA256 comes from a trusted release channel.

~~~sh
tar -xzf LLAMA_CPP/kv260_dual_mode_bin.tar.gz
export LD_LIBRARY_PATH="$PWD/bin${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
export GGML_FPGA_MODE="$mode" GGML_FPGA_IMAGE_SHA256="${APPROVED_SHA256:?verified digest required}"
export GGML_FPGA_ENABLE=1 GGML_FPGA_APPROX_INT8=1 GGML_FPGA_PROFILE=1 GGML_FPGA_CACHE_MIB=256
bin/fpga-board
bin/test-backend-ops -b FPGA -o MUL_MAT
bin/llama-cli -m "$MODEL" -ngl 0 --no-repack -t 4 -b 512 -ub 512 -n 32 -p "$PROMPT" --single-turn
~~~

Stop on skipped hardware, missing FPGA work or errors. Check DMA lengths, TLAST, timeout recovery and repeated jobs before model use. [Software guide](../llama.cpp-fpga/FPGA.md) covers controls.

Offline checks covered firmware, XSA, overlay fields, UAPI, manifests and the AArch64 archive. Full DT preflight, kernel modules, live hardware, DMA, inference and model benchmarks are unverified. [MEM_OPT audit](MEM_OPT/AUDIT.md) retains the bitstream. Run the shared preflight above in this layout.
