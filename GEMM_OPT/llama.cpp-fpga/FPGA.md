# Shared FPGA backend

This is the working tree of feat/fpga-backend based on [llama.cpp 26c4f74c](https://github.com/ggml-org/llama.cpp/commit/26c4f74c721af944961d61e71f27a9ad41021027), including the uncommitted FPGA additions recorded in source-state.json. See [backend sources](ggml/src/ggml-fpga/), [implementation notes](docs/fpga/) and [upstream README](README.md). GGUF files including vocabulary fixtures are excluded. Upstream tests depending on those files require separate inputs.

## Build from this directory

Use WSL Ubuntu 22.04, glibc 2.35, CMake and the AArch64 GCC/G++ 11.4 cross toolchain with target sysroot. Run **bash fpga-tests/cross-dual.sh**. It uses -march=armv8-a, GGML_FPGA=ON, GGML_NATIVE=OFF, GGML_BACKEND_DL=OFF and BUILD_SHARED_LIBS=ON. The CMake targets include ggml-fpga, llama-cli, llama-bench, llama-perplexity and test-backend-ops. The script invokes aarch64-linux-gnu-g++-11 separately for board.cpp and phases.cpp to produce fpga-board and fpga-phases in fpga-build/dual-jammy/bin. The relocated script has not been rebuilt here.

See [test sources](fpga-tests/) for host and MEM_OPT numerical checks, CPU smoke, shift calibration, metrics tests and benchmark power sampling. Run python3 fpga-tests/test_metrics.py from this directory. The Windows host scripts require their original MinGW environment. Use the benchmark script here with the full source tree for provenance. The unchanged tarball also carries its original script, which expects external source metadata.

## Runtime

Follow [board prerequisites](../KV260_DEPLOY/) first. Set variables before startup. GGML_FPGA_MODE=off selects CPU, mem_opt selects V1 and v21 selects V2.1. Missing or unknown modes disable FPGA. The backend uses approximate INT8 arithmetic. GGML_FPGA_ENABLE=1 and GGML_FPGA_APPROX_INT8=1 are conventions set by benchmark.py. The checked backend selects via mode and identity and does not read those two flags as independent gates. GGML_FPGA_IMAGE_SHA256 must match a trusted loader record. An unavailable device may cause CPU fallback. Check actual offload before counting any measurements.

GGML_FPGA_PROFILE=1 enables counters. GGML_FPGA_CACHE_MIB defaults to 256 and 0 disables caching. MEM_OPT accepts GGML_FPGA_SHIFT_TABLE pointing to a model-specific TSV, GGML_FPGA_EXACT_SHIFT=1 and GGML_FPGA_VERIFY=1 for diagnostics. Never reuse calibration across models. No live inference or benchmark is claimed.
