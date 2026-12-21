#!/bin/bash
# run_icc2.sh - lõi GEMM32 V2.1 trên SAED32 (32nm): DC -> ICC2 tới signoff.
#   ./run_icc2.sh                 chạy hết: check preflight padlib syn pnr report
#   CHIP=1 SYN=fc ./run_icc2.sh   bản full chip có vòng pad: top gemm_chip, kết quả trong runs_chip/
#   ./run_icc2.sh check           chỉ kiểm môi trường (tool, license, file SAED32), vài giây
#   ./run_icc2.sh preflight       mở thử DC + ICC2: license, lệnh, NDM, TLU+ (vài phút)
#   FROM=cts ./run_icc2.sh pnr    chạy lại ICC2 từ bước cts (mở snapshot của place)
#   TO=fp ./run_icc2.sh pnr       dừng sau floorplan để xem trước
# Bước ICC2: init fp pwr place cts route finish signoff. Hỏng ở đâu thì dừng, in lý do và log cần xem.
set -e
ROOT=$(cd "$(dirname "$0")" && pwd)
source "$ROOT/config.sh"
R=$ROOT/runs; TOP=gemm_io
[ "$CHIP" = 1 ] && { R=$ROOT/runs_chip; TOP=gemm_chip; }
mkdir -p "$R/log"
die() { echo "!! $*"; exit 1; }
# log cũ chuyển vào log/old/<giờ>/ để grep chỉ thấy lần chạy này
fresh() { local d; d=$R/log/old/$(date +%Y%m%d_%H%M%S); [ -e "$1" ] && mkdir -p "$d" && mv "$1" "$d/"; return 0; }

st_check() { bash "$ROOT/tools/check_env.sh" || die "môi trường chưa đủ: sửa các dòng FAIL ở trên"; }

# vài phút: license DC/ICC2, lệnh, NDM, TLU+ đọc được chưa. Hỏng ở đây thì chưa tốn giờ nào
# mở thử một tool với script preflight; $1 tên log, $2 tool, $3 script, $4 chữ báo OK
try_tool() {
    fresh "$R/log/$1.log"
    (cd "$R" && $2 -f "$ROOT/scripts/$3" < /dev/null > "$R/log/$1.log" 2>&1) || true
    grep -h "PREFLIGHT\|Fatal\|DCSH-1" "$R/log/$1.log" || true
    grep -q "$4" "$R/log/$1.log" || die "preflight $2 lỗi: xem $R/log/$1.log"
}
st_preflight() {
    # SYN=fc: fc_shell cũng mở NDM/TLU+ như ICC2, nên dùng chung script preflight của ICC2
    if [ "$SYN" = fc ]; then try_tool preflight_fc fc_shell preflight_icc2.tcl PREFLIGHT_OK
    else try_tool preflight_dc dc_shell preflight_dc.tcl DC_PREFLIGHT_OK; fi
    [ "$SYN" = fc ] && [ "$PNR_SHELL" = fc_shell ] && return 0
    try_tool preflight_icc2 "$PNR_SHELL" preflight_icc2.tcl PREFLIGHT_OK
}

# CHIP=1: NDM pad từ LEF + .db của EDK (vài phút); bản lõi bỏ qua bước này
st_padlib() {
    [ "$CHIP" = 1 ] || { echo "CHIP=0: bỏ qua"; return 0; }
    fresh "$R/log/padlib.log"
    (cd "$R" && $LM_SHELL -f "$ROOT/scripts/pad_lib.tcl" < /dev/null > "$R/log/padlib.log" 2>&1) || true
    grep -h "ERROR_STOP\|PADLIB_OK\|^Error\|Fatal" "$R/log/padlib.log" | head -20 || true
    grep -q "PADLIB_OK" "$R/log/padlib.log" || die "$LM_SHELL không tạo được NDM pad: xem $R/log/padlib.log"
}

st_syn() {
    rm -f "$R/out/$TOP.v" "$R/out/$TOP.sdc"; fresh "$R/log/$SYN.log"
    local sh=dc_shell; [ "$SYN" = fc ] && sh=fc_shell
    (cd "$R" && $sh -f "$ROOT/scripts/${SYN}_syn.tcl" < /dev/null > "$R/log/$SYN.log" 2>&1) || true
    grep -h "ERROR_STOP\|^macros:\|SYN WNS\|^Error\|Fatal" "$R/log/$SYN.log" | head -20 || true
    grep -q "DC DONE\|FC DONE" "$R/log/$SYN.log" && [ -s "$R/out/$TOP.v" ] || die "$sh dừng giữa chừng: xem $R/log/$SYN.log"
}

st_pnr() {
    [ -s "$R/out/$TOP.v" ] || die "chưa có netlist $TOP.v: chạy bước syn trước"
    local rc=0; fresh "$R/log/icc2.log"
    (cd "$R" && $PNR_SHELL -f "$ROOT/scripts/icc2_pnr.tcl" < /dev/null > "$R/log/icc2.log" 2>&1) || rc=$?
    grep -h "^GATE\|ERROR_STOP\|^SNAPSHOT\|^ROUTE\|^SUMMARY\|^INIT\|^NDR\|^PAD\|^Error" "$R/log/icc2.log" | tail -30 || true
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

STAGES=${*:-check preflight padlib syn pnr report}
for s in $STAGES; do
    type "st_$s" >/dev/null 2>&1 || die "không có bước '$s' (check preflight padlib syn pnr report)"
    echo; echo "######## $s  $(date '+%F %T')"
    "st_$s"
done
