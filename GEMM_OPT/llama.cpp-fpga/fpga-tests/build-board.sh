#!/usr/bin/env bash
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"
out="${1:-build-fpga}"
adapter="${GGML_FPGA_DRIVER:-}"
cmake -S . -B "$out" -DCMAKE_BUILD_TYPE=Release -DBUILD_SHARED_LIBS=ON \
    -DGGML_FPGA=ON -DGGML_BACKEND_DL=OFF -DGGML_FPGA_DRIVER:FILEPATH="$adapter" \
    -DGGML_BLAS=OFF -DLLAMA_BUILD_TESTS=ON -DLLAMA_BUILD_TOOLS=ON
cmake --build "$out" -j "${JOBS:-2}" --target llama-cli llama-bench llama-perplexity test-backend-ops
bin="$(cd "$out/bin" && pwd)"
tests="$root/fpga-tests"
flags=(-std=c++17 -O2 -Iinclude -Iggml/include -Iggml/src -Iggml/src/ggml-fpga -L"$bin" -Wl,-rpath,"$bin" -pthread)
# Test the loopback with hardware discovery disabled.
c++ "${flags[@]}" "$tests/host.cpp" ggml/src/ggml-fpga/*.cpp -lggml-cpu -lggml-base -o "$bin/fpga-host"
c++ "${flags[@]}" "$tests/mem-opt.cpp" ggml/src/ggml-fpga/*.cpp -lggml-cpu -lggml-base -o "$bin/fpga-mem-host"
GGML_FPGA_MODE=off "$bin/fpga-mem-host"
c++ "${flags[@]}" "$tests/board.cpp" -lggml -lggml-cpu -lggml-base -o "$bin/fpga-board"
c++ "${flags[@]}" "$tests/phases.cpp" -lllama -lggml -lggml-base -o "$bin/fpga-phases"
GGML_FPGA_MODE=off GGML_FPGA_ENABLE=0 GGML_FPGA_APPROX_INT8=0 GGML_FPGA_CACHE_MIB=256 "$bin/fpga-host"
if [[ "${GGML_FPGA_MODE:-off}" == v21 && -n "${GGML_FPGA_IMAGE_SHA256:-}" ]]; then
    if [[ -z "$adapter" ]]; then
        make -C "$root/KV260_DMA_V21" smoke
        "$root/KV260_DMA_V21/smoke" --board
    fi
    export GGML_FPGA_ENABLE=1 GGML_FPGA_APPROX_INT8=1 GGML_FPGA_PROFILE=1
    "$bin/fpga-board"
    "$bin/test-backend-ops" -b FPGA -o MUL_MAT
fi
if [[ "${GGML_FPGA_MODE:-off}" == mem_opt && -n "${GGML_FPGA_IMAGE_SHA256:-}" ]]; then
    GGML_FPGA_PROFILE=1 GGML_FPGA_VERIFY=1 GGML_FPGA_EXACT_SHIFT=1 "$bin/fpga-board"
fi
