#!/bin/bash
# run_icc2.sh - lõi GEMM32 V2.1 trên SAED32 (32nm): DC -> ICC2 tới signoff.
#   ./run_icc2.sh                 chạy hết: check preflight syn pnr report
#   ./run_icc2.sh check           chỉ kiểm môi trường (tool, license, file SAED32), vài giây
#   ./run_icc2.sh preflight       mở thử DC + ICC2: license, lệnh, NDM, TLU+ (vài phút)
#   FROM=cts ./run_icc2.sh pnr    chạy lại ICC2 từ bước cts (mở snapshot của place)
#   TO=fp ./run_icc2.sh pnr       dừng sau floorplan để xem trước
# Bước ICC2: init fp pwr place cts route finish signoff. Hỏng ở đâu thì dừng, in lý do và log cần xem.
set -e
ROOT=$(cd "$(dirname "$0")" && pwd)
source "$ROOT/config.sh"
R=$ROOT/runs
mkdir -p "$R/log"
die() { echo "!! $*"; exit 1; }
# log cũ chuyển vào log/old/<giờ>/ để grep chỉ thấy lần chạy này
fresh() { local d; d=$R/log/old/$(date +%Y%m%d_%H%M%S); [ -e "$1" ] && mkdir -p "$d" && mv "$1" "$d/"; return 0; }

st_check() { bash "$ROOT/tools/check_env.sh" || die "môi trường chưa đủ: sửa các dòng FAIL ở trên"; }

# vài phút: license DC/ICC2, lệnh, NDM, TLU+ đọc được chưa. Hỏng ở đây thì chưa tốn giờ nào
st_preflight() {
    fresh "$R/log/preflight_dc.log"; fresh "$R/log/preflight_icc2.log"
    (cd "$R" && dc_shell -f "$ROOT/scripts/preflight_dc.tcl" < /dev/null > "$R/log/preflight_dc.log" 2>&1) || true
    grep -h "PREFLIGHT" "$R/log/preflight_dc.log" || true
    grep -q "DC_PREFLIGHT_OK" "$R/log/preflight_dc.log" || die "preflight DC lỗi: xem $R/log/preflight_dc.log"
    (cd "$R" && icc2_shell -f "$ROOT/scripts/preflight_icc2.tcl" < /dev/null > "$R/log/preflight_icc2.log" 2>&1) || true
    grep -h "PREFLIGHT" "$R/log/preflight_icc2.log" || true
    grep -q "PREFLIGHT_OK" "$R/log/preflight_icc2.log" || die "preflight ICC2 lỗi: xem $R/log/preflight_icc2.log"
}

st_syn() {
    rm -f "$R/out/gemm_io.v" "$R/out/gemm_io.sdc"; fresh "$R/log/dc.log"
    (cd "$R" && dc_shell -f "$ROOT/scripts/dc_syn.tcl" < /dev/null > "$R/log/dc.log" 2>&1) || true
    grep -h "ERROR_STOP\|^macros:\|SYN WNS\|^Error" "$R/log/dc.log" | head -20 || true
    grep -q "DC DONE" "$R/log/dc.log" && [ -s "$R/out/gemm_io.v" ] || die "DC dừng giữa chừng: xem $R/log/dc.log"
}

st_pnr() {
    [ -s "$R/out/gemm_io.v" ] || die "chưa có netlist: chạy bước syn trước"
    local rc=0; fresh "$R/log/icc2.log"
    (cd "$R" && icc2_shell -f "$ROOT/scripts/icc2_pnr.tcl" < /dev/null > "$R/log/icc2.log" 2>&1) || rc=$?
    grep -h "^GATE\|ERROR_STOP\|^SNAPSHOT\|^ROUTE\|^SUMMARY\|^INIT\|^NDR\|^Error" "$R/log/icc2.log" | tail -30 || true
    [ $rc -eq 0 ] || die "ICC2 dừng (mã $rc): xem dòng GATE/ERROR_STOP ở trên, $R/gate/ và $R/log/icc2.log"
    grep -q "ICC2 DONE" "$R/log/icc2.log" || die "ICC2 dừng giữa chừng: xem $R/log/icc2.log"
}

st_report() {
    echo "==== cổng chặn"
    for g in "$R"/gate/*.txt; do [ -f "$g" ] && echo "$(basename "$g" .txt): $(tr '\n' ' ' < "$g")"; done
    echo "==== tóm tắt"; cat "$R/summary.txt" 2>/dev/null || echo "(chưa tới signoff)"
    grep -h -A1 "WARNING_TRY" "$R"/log/*.log 2>/dev/null > "$R/log/warnings_try.txt" || true
    echo "==== $(grep -c WARNING_TRY "$R/log/warnings_try.txt" || true) lệnh lệch version (đã bỏ qua): $R/log/warnings_try.txt"
}

STAGES=${*:-check preflight syn pnr report}
for s in $STAGES; do
    type "st_$s" >/dev/null 2>&1 || die "không có bước '$s' (check preflight syn pnr report)"
    echo; echo "######## $s  $(date '+%F %T')"
    "st_$s"
done
