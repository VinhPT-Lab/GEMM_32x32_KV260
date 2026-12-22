#!/bin/bash
# sweep.sh - thử nhiều giá trị của MỘT knob cho MỘT bước, rồi in bảng so sánh QoR.
#   tools/sweep.sh <bước> <BIẾN> <giá trị>...
#   tools/sweep.sh floorplan CORE_UTIL 0.65 0.70 0.75
#   tools/sweep.sh place PLACE_EFFORT medium high
# Mỗi giá trị: mở checkpoint của bước trước (chuỗi chính), chạy bước đó, lưu block <top>_<bước>_sw<...>,
# report runs/reports/<bước>_sw<...>/, 1 hàng trong runs/qor.csv (cột tag). Chuỗi chính không bị đè.
# Chạy lần lượt (máy 15 GB RAM: không chạy song song). Chọn xong: sửa giá trị trong config.sh rồi chạy lại bước đó.
set -u
ROOT=$(cd "$(dirname "$0")/.." && pwd)
[ $# -ge 3 ] || { sed -n 2,8p "$0"; exit 2; }
st=$1 k=$2; shift 2
case $st in synth|floorplan|place|cts|route|signoff) ;; *) echo "bước phải là: synth floorplan place cts route signoff"; exit 2 ;; esac
[[ $k =~ ^[A-Z][A-Z0-9_]*$ ]] || { echo "tên biến lạ: $k (vd CORE_UTIL)"; exit 2; }
R=$ROOT/runs
[ "${SMOKE:-0}" = 1 ] && R+=_smoke
[ "${CHIP:-0}" = 1 ] && R+=_chip
id=sw$(date +%m%d%H%M)
n=0
for v in "$@"; do
    n=$((n+1))
    echo; echo "==================== sweep $st  $k=$v  ($n/$#)"
    env "$k=$v" RUN_TAG="${id}_$k=$v" "$ROOT/run_icc2.sh" "$st" || echo "   -> gate FAIL hoặc tool dừng: hàng QoR vẫn ghi, xem $R/reports/${st}_${id}_*"
done
echo; echo "==================== so sánh $st theo $k  ($R/qor.csv, tag ${id}_*)"
rows="^[^,]*,[^,]*,${id}_"
{ head -1 "$R/qor.csv"; grep "$rows" "$R/qor.csv"; } 2>/dev/null | column -t -s, 2>/dev/null || grep "$rows" "$R/qor.csv"
echo "Chọn giá trị: sửa $k trong config.sh (hoặc env $k=...) rồi ./run_icc2.sh $st"
