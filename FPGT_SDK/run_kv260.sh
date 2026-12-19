#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "$0")"
umask 077
mkdir -p logs
log=$(mktemp "logs/kv260-$(date -u +%Y%m%dT%H%M%SZ)-XXXXXX.log")
echo "Log: $log"
exec > >(tee -a "$log") 2>&1
trap 'echo "Exit status $?"' EXIT
stop() { echo "STOP: $*" >&2; exit 1; }
date -u
uname -a
[[ $(uname -s) == Linux && $(uname -m) == aarch64 ]] || stop "Linux AArch64 required"
[[ ${1:-} == --idle-confirmed ]] || stop "Check other benchmarks first, then pass --idle-confirmed"
for tool in make gcc g++ ar pgrep sha256sum; do
    command -v "$tool" >/dev/null || stop "Missing $tool"
done

dev=/dev/gemm_dma_buf_v21
digest=7181ba166754e6515eb9f6d9fbab409d44664c7225fc625446140d0933e3e526
[[ ${GGML_FPGA_IMAGE_SHA256-$digest} == "$digest" ]] || stop "Unexpected configured digest"
export GGML_FPGA_IMAGE_SHA256="$digest"
preflight() {
    [[ -d /sys/module/gemm_v21_dual ]] || stop "gemm_v21_dual missing"
    [[ -c $dev && -r $dev && -w $dev ]] || stop "Missing device or permissions"
    [[ $(cat /sys/class/fpga_manager/fpga0/state) == operating ]] || stop "FPGA not operating"
    [[ -f /run/ggml-fpga.image && ! -L /run/ggml-fpga.image ]] || stop "Missing trusted loader record"
    [[ $(cat /run/ggml-fpga.image) == "v21 $digest" ]] || stop "Image mismatch"
    if pgrep -ax 'llama-bench|llama-cli|llama-server|fpga-board|fpga-phases|benchmark|basic_gemm'; then
        stop "Possible benchmark active"
    else
        [[ $? == 1 ]] || stop "Cannot check processes"
    fi
    if command -v fuser >/dev/null && fuser "$dev"; then stop "Device in use"; fi
    echo "Expected V2.1 SHA256 $digest. SDK checks ownership, ABI, mappings and idle before DMA."
}
preflight
gcc --version
g++ --version
make clean
make all
sha256sum libfpgt.a basic_gemm benchmark
preflight
./basic_gemm
preflight
./benchmark
echo "KV260 correctness and benchmark completed"
