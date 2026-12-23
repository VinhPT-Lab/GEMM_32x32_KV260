#!/bin/bash
# run_icc2.sh - lõi GEMM32 V2.1 trên SAED32 (32nm): tổng hợp -> ICC2 tới signoff, từng bước hoặc cả chuỗi.
#   ./run_icc2.sh synth | floorplan | place | cts | route | signoff     chạy 1 bước (đọc checkpoint bước trước)
#   ./run_icc2.sh all [--from place] [--to route]                        chạy nhiều bước (mặc định synth..signoff)
#   ./run_icc2.sh                 = all (kèm check + preflight + padlib)
#   ./run_icc2.sh sramlib         tạo (lại) NDM của 3 loại SRAM to; các lệnh khác tự gọi khi chưa có (SRAM_SET=big)
#   ./run_icc2.sh smoke           thử synth..signoff với thiết kế tí hon 10 SRAM để dò lệnh lỗi, không dừng ở gate FAIL
#   ./run_icc2.sh check           chỉ kiểm môi trường (tool, license, file SAED32), vài giây
#   ./run_icc2.sh preflight       mở thử FC/DC + ICC2: license, lệnh, NDM, TLU+ (vài phút)
#   CHIP=1 SYN=fc ./run_icc2.sh   bản full chip có vòng pad: top gemm_chip, kết quả trong runs_chip/
#   tools/sweep.sh place PLACE_EFFORT medium high    thử nhiều giá trị knob cho 1 bước, in bảng QoR
# Bước ICC2 bên trong: init fp pwr (= floorplan) place cts route finish (= route) signoff.
# Checkpoint: runs/out/<top>.v (synth), block <top>_<bước> trong runs/gemm.nlib. Report: runs/reports/<bước>/.
# Mỗi bước in 1 dòng QOR và thêm 1 hàng vào runs/qor.csv; gate (ngưỡng GATE_* trong config.sh) FAIL thì lưu block rồi dừng.
set -e
ROOT=$(cd "$(dirname "$0")" && pwd)
[ "$1" = smoke ] && export SMOKE=1
source "$ROOT/config.sh"
R=$ROOT/runs; TOP=gemm_io
[ "$SMOKE" = 1 ] && R+=_smoke
[ "$CHIP" = 1 ] && { R+=_chip; TOP=gemm_chip; }
# sweep: RUN_TAG -> hậu tố SFX cho block/report/netlist (không đè chuỗi chính)
SFX=${RUN_TAG:+_$(printf %s "$RUN_TAG" | sed 's/\./p/g' | tr -c 'A-Za-z0-9' '_')}   # 0.65 -> 0p65: tên block không có dấu chấm
export SFX
mkdir -p "$R/log" "$R/reports"
die() { echo "!! $*"; exit 1; }
# log cũ chuyển vào log/old/<giờ>/ để grep chỉ thấy lần chạy này
fresh() { local d; d=$R/log/old/$(date +%Y%m%d_%H%M%S); [ -e "$1" ] && mkdir -p "$d" && mv "$1" "$d/"; return 0; }
# chạy tool, ghi đủ vào $1, đồng thời in ngay các dòng quan trọng ra màn hình (log đầy đủ: tail -F $1)
LIVE='^(SMOKE|PREFLIGHT|GATE|QOR|SNAPSHOT|PLACE|WARNING:|PWR|ROUTE|SUMMARY|INIT|NDR|PAD|ERROR_STOP|WARNING_TRY|SYN WNS|macros:|Error|Fatal|Unable to get)|^=+ (ICC2|FC)'
run_live() {
    local log=$1; shift
    ( set -o pipefail; cd "$R" && "$@" < /dev/null 2>&1 | tee "$log" | { grep --line-buffered -E "$LIVE" || true; } )
}
# tóm tắt cảnh báo theo bước: $1 log, $2 bước (trống: tách theo banner "ICC2 <bước>" trong log)
warn_split() {
    local log=$1 st sec d
    for st in ${2:-$(grep -oE '^=+ ICC2 [a-z]+' "$log" | awk '{print $3}')}; do
        d=$R/reports/$st$SFX; mkdir -p "$d"
        if [ -n "$2" ]; then sec=$(cat "$log"); else
            sec=$(awk -v s="$st" '$0 ~ "^=+ ICC2 "s" " {on=1; next} /^=+ ICC2 / {on=0} on' "$log"); fi
        {   echo "# mã cảnh báo nhiều nhất ($st)"
            printf '%s\n' "$sec" | awk '/^(Warning|Error|Information|Fatal):/ && match($0,/\([A-Z]{2,6}-[0-9]+\)/) {print substr($0,RSTART,RLENGTH)}' | sort | uniq -c | sort -rn | head -20
            echo "# Error / ERROR_STOP / lệnh lệch version (WARNING_TRY)"
            printf '%s\n' "$sec" | grep -E '^(Error|ERROR_STOP|WARNING_TRY)' | head -40
        } > "$d/warnings.txt" || true
    done
}

st_check() { bash "$ROOT/tools/check_env.sh" || die "môi trường chưa đủ: sửa các dòng FAIL ở trên"; }

# vài phút: license DC/ICC2, lệnh, NDM, TLU+ đọc được chưa. Hỏng ở đây thì chưa tốn giờ nào
# mở thử một tool với script preflight; $1 tên log, $2 tool, $3 script, $4 chữ báo OK
try_tool() {
    fresh "$R/log/$1.log"
    (cd "$R" && $2 -f "$ROOT/scripts/$3" < /dev/null > "$R/log/$1.log" 2>&1) || true
    grep -hE '^(PREFLIGHT|DC_PREFLIGHT|Fatal|Error|DCSH-1|Unable to get)' "$R/log/$1.log" || true
    grep -q "^$4[[:space:]]*$" "$R/log/$1.log" || die "preflight $2 lỗi: xem $R/log/$1.log"
}
st_preflight() {
    need_sramlib
    # SYN=fc: fc_shell cũng mở NDM/TLU+ như ICC2, nên dùng chung script preflight của ICC2
    if [ "$SYN" = fc ]; then try_tool preflight_fc fc_shell preflight_icc2.tcl PREFLIGHT_OK
    else try_tool preflight_dc dc_shell preflight_dc.tcl DC_PREFLIGHT_OK; fi
    [ "$SYN" = fc ] && [ "$PNR_SHELL" = fc_shell ] && return 0
    try_tool preflight_icc2 "$PNR_SHELL" preflight_icc2.tcl PREFLIGHT_OK
}

# NDM từ LEF + .db của EDK: $1 = sram | pad
make_ndm() {
    [ -s "$TECH_TF" ] || die "không thấy file công nghệ .tf (TECH_TF=[$TECH_TF]): kiểm SAED_REF=$SAED_REF còn thư mục tech không, hoặc đặt TECH_TF"
    local log=$R/log/$1lib.log; fresh "$log"
    echo ">> tạo NDM $1 bằng $LM_SHELL (xem trực tiếp: tail -F $log)"
    (cd "$R" && NDM_KIND=$1 $LM_SHELL -f "$ROOT/scripts/make_ndm.tcl" < /dev/null > "$log" 2>&1) || true
    grep -hE '^(ERROR_STOP|WARNING_TRY|SRAMLIB_OK|PADLIB_OK|Error|Fatal|Unable to get)' "$log" | head -20 || true
    grep -qE "^(SRAM|PAD)LIB_OK[[:space:]]" "$log" || die "$LM_SHELL không tạo được NDM $1: xem $log"
}
# CHIP=1: NDM pad; bản lõi bỏ qua bước này
st_padlib() { [ "$CHIP" = 1 ] || { echo "CHIP=0: bỏ qua"; return 0; }; make_ndm pad; }
# SRAM_SET=big: NDM 3 loại SRAM to
st_sramlib() {
    case $NDM_SRAM in "$ROOT"/runs_lib/*) ;; *) [ -e "$NDM_SRAM" ] || die "không thấy NDM_SRAM=$NDM_SRAM"; echo "NDM_SRAM=$NDM_SRAM có sẵn: bỏ qua"; return 0 ;; esac
    mkdir -p "$ROOT/runs_lib"
    # LEF của EDK có loại ghi chân nguồn là SIGNAL: sửa trên bản sao để tool coi là chân nguồn
    export SRAM_LEF_PG=$ROOT/runs_lib/saed32sram_pg.lef
    awk '$1=="PIN" {p=$2} $1=="USE" && p~/^VDD/ {sub(/SIGNAL/,"POWER")} $1=="USE" && p~/^VSS/ {sub(/SIGNAL/,"GROUND")} 1' "$SRAM_LEF" > "$SRAM_LEF_PG"
    make_ndm sram
}
need_sramlib() { [ -e "$NDM_SRAM" ] || st_sramlib; }

# 01 synth: runs/out/<top>.v + .sdc
st_syn() {
    local sh=dc_shell rc=0 log=$R/log/$SYN$SFX.log; [ "$SYN" = fc ] && sh=fc_shell
    need_sramlib
    rm -f "$R/out/$TOP$SFX.v" "$R/out/$TOP$SFX.sdc"; fresh "$log"
    run_live "$log" $sh -f "$ROOT/scripts/${SYN}_syn.tcl" || rc=$?
    warn_split "$log" synth
    [ $rc -eq 0 ] || die "$sh dừng (mã $rc): xem dòng GATE/ERROR_STOP ở trên và $log"
    grep -qE '^(DC|FC) DONE[[:space:]]*$' "$log" && [ -s "$R/out/$TOP$SFX.v" ] || die "$sh dừng giữa chừng: xem $log"
}

# ICC2 từ FROM tới TO (bước bên trong), một phiên tool
st_pnr() {
    [ -s "$R/out/$TOP.v" ] || die "chưa có netlist $TOP.v: chạy bước synth trước"
    need_sramlib
    local rc=0 log=$R/log/icc2$SFX.log; fresh "$log"
    run_live "$log" $PNR_SHELL -f "$ROOT/scripts/icc2_pnr.tcl" || rc=$?
    warn_split "$log"
    if [ $rc -eq 3 ]; then   # gate FAIL: block đã lưu, chỉ cách đi tiếp khỏi làm lại
        local g n; g=$(sed -n 's/^GATE \([a-z]*\): FAIL.*/\1/p' "$log" | tail -1)
        n=$(echo "init fp pwr place cts route finish signoff" | sed -n "s/.*$g \([a-z]*\).*/\1/p")
        [ -n "$n" ] && echo ">> bước $g chưa đạt nhưng block đã lưu. Vẫn muốn đi tiếp: env FROM=$n TO=$n ./run_icc2.sh pnr"
    fi
    [ $rc -eq 0 ] || die "ICC2 dừng (mã $rc): xem dòng GATE/ERROR_STOP ở trên, $R/reports/ và $log"
    grep -q "^ICC2 DONE[[:space:]]*$" "$log" || die "ICC2 dừng giữa chừng: xem $log"
}

st_report() {
    echo "==== cổng chặn"
    for g in "$R"/gate/*.txt; do [ -f "$g" ] && echo "$(basename "$g" .txt): $(tr '\n' ' ' < "$g")"; done
    echo "==== tóm tắt"; cat "$R/summary.txt" 2>/dev/null || echo "(chưa tới signoff)"
    echo "==== QoR 12 lần gần nhất ($R/qor.csv)"
    [ -f "$R/qor.csv" ] && { head -1 "$R/qor.csv"; tail -n +2 "$R/qor.csv" | tail -12; } | column -t -s, 2>/dev/null || true
    grep -h -A1 "^WARNING_TRY" "$R"/log/*.log 2>/dev/null > "$R/log/warnings_try.txt" || true
    echo "==== $(grep -c '^WARNING_TRY' "$R/log/warnings_try.txt" || true) lệnh lệch version (đã bỏ qua): $R/log/warnings_try.txt"
}

smoke_report() {
    local log logs=() steps="synth init fp pwr place cts route finish signoff"
    [ "$CHIP" = 1 ] && steps="padlib $steps"
    [ -f "$R/log/sramlib.log" ] && steps="sramlib $steps"
    for log in "$R/log/sramlib.log" "$R/log/padlib.log" "$R/log/$SYN$SFX.log" "$R/log/icc2$SFX.log"; do
        [ -f "$log" ] && logs+=("$log")
    done
    set -o pipefail
    awk -v steps="$steps" -v rc="$1" '
        BEGIN { st="synth" }
        FNR==1 { st="synth"; if (match(FILENAME, /(sram|pad)lib\.log$/)) st=substr(FILENAME,RSTART,RLENGTH-4); else if (FILENAME ~ /\/icc2/) st="init"; arrow=0 }
        { sub(/\r$/, "") }
        /^=+ ICC2 / { st=$3 }
        /^GATE / { gate[st]=$3 }
        arrow && /^[ \t]*->/ { detail[++n]=$0 }
        { arrow=0 }
        /^(Error|ERROR_STOP|WARNING_TRY)/ {
            if (/^WARNING_TRY/) warn[st]++
            else { err[st]++; if (/^ERROR_STOP/) stop++; else total++ }
            if (!seen[$0]++) { detail[++n]=$0; arrow=1 }
        }
        END {
            if (rc && !stop) { stop++; detail[++n]="ERROR_STOP: flow dừng giữa chừng (mã " rc ")" }
            printf "%-10s %-6s %6s %11s\n", "SMOKE","GATE","Error","WARNING_TRY"
            m=split(steps,s," ")
            for (i=1;i<=m;i++) {
                st=s[i]
                printf "%-10s %-6s %6d %11d\n", st,(gate[st] ? gate[st] : "-"),err[st],warn[st]; w+=warn[st]
            }
            for (i=1;i<=n;i++) print detail[i]
            if (stop) { print "SMOKE_FAIL " stop " bước hỏng"; exit 1 }
            print "SMOKE_OK chạy hết các bước, còn " total+0 " dòng Error và " w+0 " lệnh bỏ qua ở trên"
        }' "${logs[@]}" </dev/null | tee "$R/smoke.txt"
}

# ---- bước cho người dùng -> khoảng bước ICC2 bên trong
STEPS="synth floorplan place cts route signoff"
pnr_range() {
    case $1 in
        # sweep floorplan bắt đầu từ fp: init xoá cả thư viện (mất block của lần sweep trước)
        floorplan) [ -n "$SFX" ] && echo "fp pwr" || echo "init pwr" ;;
        place) echo "place place" ;; cts) echo "cts cts" ;;
        route) echo "route finish" ;; signoff) echo "signoff signoff" ;;
    esac
}
run_steps() {
    local from=$1 to=$2 on=0 f="" t="" s r
    for s in "$from" "$to"; do case " $STEPS " in *" $s "*) ;; *) die "bước '$s' không có; chọn trong: $STEPS" ;; esac; done
    for s in $STEPS; do
        [ "$s" = "$from" ] && on=1
        if [ $on = 1 ]; then
            if [ "$s" = synth ]; then echo; echo "######## synth  $(date '+%F %T')"; st_syn
            else r=$(pnr_range "$s"); [ -z "$f" ] && f=${r% *}; t=${r#* }; fi
        fi
        [ "$s" = "$to" ] && break
    done
    [ $on = 1 ] || die "--to $to đứng trước --from $from"
    if [ -n "$f" ]; then
        echo; echo "######## pnr $f -> $t  $(date '+%F %T')"
        export FROM=$f TO=$t; st_pnr
    fi
}

[ $# -eq 0 ] && set -- all --full
# hai lượt cùng thư mục kết quả: lượt sau xoá thư viện của lượt trước. Tool giữ khoá tới khi tắt hẳn
case $1 in check|report) ;; *)
    exec 9> "$R/.lock"
    ! command -v flock >/dev/null || flock -n 9 || die "đang có lượt khác chạy trong $R (xem: tail -F $R/log/icc2$SFX.log), chờ xong rồi chạy lại" ;;
esac
case $1 in
    smoke)
        for log in "$R/log/sramlib.log" "$R/log/padlib.log" "$R/log/$SYN$SFX.log" "$R/log/icc2$SFX.log"; do fresh "$log"; done
        # Luôn tổng kết, kể cả khi tool dừng trước banner đầu tiên.
        set +e
        ( set -e; st_check; st_padlib; run_steps synth signoff )
        smoke_report "$?" ;;
    all)
        shift; from=synth; to=signoff; full=0
        while [ $# -gt 0 ]; do
            case $1 in --from) from=$2; shift 2 ;; --to) to=$2; shift 2 ;; --full) full=1; shift ;;
                *) die "tham số lạ '$1' (dùng: all [--from <bước>] [--to <bước>])" ;; esac
        done
        st_check
        [ $full = 1 ] && st_preflight
        [ "$from" = synth ] && st_padlib
        run_steps "$from" "$to"
        st_report ;;
    synth|floorplan|place|cts|route|signoff)
        [ $# -eq 1 ] || die "chạy 1 bước không nhận thêm tham số; nhiều bước: all --from $1 --to <bước>"
        run_steps "$1" "$1" ;;
    *)  # tên bước cũ vẫn chạy: check preflight sramlib padlib syn pnr report (pnr đọc FROM/TO trong môi trường)
        for s in "$@"; do
            type "st_$s" >/dev/null 2>&1 || die "không có bước '$s' (synth floorplan place cts route signoff | smoke | all | check preflight sramlib padlib syn pnr report)"
            echo; echo "######## $s  $(date '+%F %T')"
            "st_$s"
        done ;;
esac
