# GEMM on Kria KV260

The primary accelerator is [GEMM V2.1](GEMM_V2_1/). Its 32 x 32 DSP array processes flexible tiles with ping-pong inputs, hardware K accumulation and INT32 output. [GEMM V1 MEM_OPT](GEMM_V1_MEM_OPT/) is the fallback when the original V1 computation and shifted INT8 output must be retained.

[llama.cpp-fpga](llama.cpp-fpga/FPGA.md) contains the shared GGML backend and CPU path. [KV260 deployment](KV260_DEPLOY/) contains separate firmware, overlays, drivers and ABI records plus one AArch64 userspace archive. Select one accelerator per boot session.

## Build and use

Use Vivado 2022.2 with K26 and KV260 SOM 1.4 support for hardware. For software use CMake and the Ubuntu 22.04 AArch64 GCC 11 toolchain. Follow the linked build guides. Check manifests before transferring a package, then verify the live device tree, exclusive ownership and loaded image before DMA.

## Evidence and limits

Both implementations have Vivado reports, bitstreams and matching XSA payloads. The MEM_OPT audit retains its current bitstream within the documented workload limits. Routed checkpoint equivalence is unverified. Board DT merge, kernel module operation, live identity, DMA, model inference and three-model benchmarks remain unverified. Reported power is an estimate. The supplied board project recreation scripts have not been rerun.

## Provenance

Project sources and generated reports retain their original notices. The software snapshot keeps its [upstream license](llama.cpp-fpga/LICENSE) and third-party notices. No Vivado installation, vendor simulation library, model weights or redistribution license for third-party IP is supplied. Use appropriately licensed tools and IP. Historical reports describe the original workspace. Current paths and status are given in the four guides above.
