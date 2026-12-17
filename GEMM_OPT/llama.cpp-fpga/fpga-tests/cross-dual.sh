#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
out=fpga-build/dual-jammy
cc=aarch64-linux-gnu-gcc-11
cxx=aarch64-linux-gnu-g++-11
cmake -S . -B "$out" -DCMAKE_SYSTEM_NAME=Linux -DCMAKE_SYSTEM_PROCESSOR=aarch64 \
  -DCMAKE_C_COMPILER="$cc" -DCMAKE_CXX_COMPILER="$cxx" -DCMAKE_C_FLAGS=-march=armv8-a \
  -DCMAKE_CXX_FLAGS=-march=armv8-a -DCMAKE_BUILD_TYPE=Release -DGGML_NATIVE=OFF \
  -DGGML_FPGA=ON -DGGML_BACKEND_DL=OFF -DBUILD_SHARED_LIBS=ON -DGGML_BLAS=OFF \
  -DLLAMA_BUILD_TESTS=ON -DLLAMA_BUILD_TOOLS=ON
cmake --build "$out" -j "${JOBS:-4}" --target ggml-fpga llama-cli llama-bench llama-perplexity test-backend-ops
for t in board phases; do
    "$cxx" -std=c++17 -march=armv8-a -O2 -Iinclude -Iggml/include "fpga-tests/$t.cpp" \
      -L"$out/bin" -Wl,-rpath-link,"$out/bin" -Wl,-rpath,'$ORIGIN' -lllama -lggml -lggml-cpu -lggml-base \
      -pthread -o "$out/bin/fpga-$t"
done
