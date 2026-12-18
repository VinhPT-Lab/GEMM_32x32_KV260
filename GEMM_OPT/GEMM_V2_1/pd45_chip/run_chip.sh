#!/bin/bash
# run_chip.sh - chip GEMM32 45nm từ RTL tới signoff, có ring pad.
#   ./run_chip.sh                     chạy hết: check preflight abstract row syn pnr report
#   ./run_chip.sh check               chỉ kiểm môi trường (tool, license, thư viện, đĩa...), vài giây
#   ./run_chip.sh row                 chỉ một bước (có thể ghi nhiều bước, cách nhau dấu cách)
#   FROM=05 ./run_chip.sh pnr         chạy lại Innovus chip từ bước 05 (đọc db của 04)
#   TO=02 ./run_chip.sh pnr           dừng sau bước 02 (xem floorplan + ring pad trước)
# Bước nào hỏng thì dừng ngay, in lý do và file log cần xem.
set -e
ROOT=$(cd "$(dirname "$0")" && pwd)
source "$ROOT/config.sh"
ROWFLOW=$(cd "$ROOT/../innovus" && pwd)
R=$ROOT/runs
mkdir -p "$R/log" "$R/abstract" "$R/row" "$R/chip/log"
export TECH_TCL=$R/abstract/tech.tcl PDK=gpdk045
die() { echo "!! $*"; exit 1; }
# log cũ của cùng tool chuyển vào log/old/<giờ>/: grep chỉ thấy lần chạy này (Innovus/Genus không tự xoá log cũ)
fresh() { local d; d=$(dirname "$1")/old/$(date +%Y%m%d_%H%M%S); for f in "$1".log* "$1".cmd*; do [ -e "$f" ] && mkdir -p "$d" && mv "$f" "$d/"; done; return 0; }

st_check() { bash "$ROOT/tools/check_env.sh" || die "môi trường chưa đủ: sửa các dòng FAIL ở trên"; }

st_preflight() {
    for t in genus innovus python3; do command -v $t >/dev/null || die "không có lệnh $t trong PATH (module load ...?)"; done
    for f in "$STD_LEF" "$LIB_SS" "$LIB_TT" "$LIB_FF"; do [ -f "$f" ] || die "thiếu $f: sửa config.sh"; done
    [ -z "$GIO_LEF" ] || [ -f "$GIO_LEF" ] || die "GIO_LEF=$GIO_LEF không tồn tại"
    fresh "$R/log/preflight"
    (cd "$R/log" && innovus $INNOVUS_OPTS -files "$ROOT/scripts/preflight.tcl" -log "$R/log/preflight" < /dev/null) || true
    grep -h "PREFLIGHT" "$R"/log/preflight.log* || true
    grep -q "PREFLIGHT_OK" "$R"/log/preflight.log* || die "preflight lỗi: xem $R/log/preflight.log"
}

st_abstract() {
    python3 "$ROOT/abstract/gen.py" "$R/abstract" "$STD_LEF" "$LIB_SS" "$LIB_TT" "$LIB_FF" $GIO_LEF
}

# Thang mật độ: thử từ cao xuống, lấy mức đầu tiên sạch. Mức đã chạy xong và đạt thì không chạy lại.
st_row() {
    [ -f "$TECH_TCL" ] || die "chưa có $TECH_TCL: chạy bước abstract trước"
    for u in $ROW_UTILS; do
        local exp=macro$u run=$ROWFLOW/runs/gpdk045/macro$u
        if [ -d "$run" ] && python3 "$ROOT/tools/row_ok.py" "$run" >/dev/null; then
            echo "== row $exp: đã đạt từ lần trước"
        else
            echo "== row $exp: Genus + Innovus"
            # kết quả cũ của mức này bị xoá: row_ok.py chỉ được đọc kết quả của lần chạy này
            rm -rf "$run/out" "$run/metrics" "$run/syn/netlist.v"
            mkdir -p "$run/log"; fresh "$run/log/genus"; fresh "$run/log/innovus"
            if ! (cd "$run" && export EXP=$exp \
                  && genus -no_gui -files "$ROWFLOW/scripts/genus/syn.tcl" -log "$run/log/genus" < /dev/null \
                  && [ -s "$run/syn/netlist.v" ] \
                  && innovus $INNOVUS_OPTS -files "$ROWFLOW/scripts/innovus/run_pnr.tcl" -log "$run/log/innovus" < /dev/null); then
                echo "-- $exp: tool dừng giữa chừng (xem $run/log), thử mức thấp hơn"; continue
            fi
        fi
        if python3 "$ROOT/tools/row_ok.py" "$run"; then
            cp "$run"/out/ProcessingElementRow.lef "$run"/out/ProcessingElementRow_{ss,tt,ff}.lib "$run"/out/macro.txt "$R/row/"
            echo "$exp" > "$R/row/chosen.txt"
            echo "== row chọn $exp: $(tr '\n' ' ' < "$R/row/macro.txt")"
            return 0
        fi
    done
    die "không mức nào trong ROW_UTILS=\"$ROW_UTILS\" đạt: xem tools/row_ok.py của từng mức"
}

st_syn() {
    [ -f "$R/row/chosen.txt" ] || die "chưa có row cứng: chạy bước row trước"
    # hình RAM theo row đã chọn (chỉ biết sau bước row): RAM weight phủ đúng đỉnh mảng (mỗi RAM trên 8 cột
    # PE nó cấp), cột RAM feature cao tới đỉnh RAM weight, hàng RAM accumulator rộng tới mép phải mảng
    local shapes
    shapes=$(ROW_MACRO="$R/row/macro.txt" st_abstract) || die "sinh lại abstract theo $R/row/macro.txt không được (xem lỗi ở trên)"
    echo "== $(echo "$shapes" | grep "^RAM shapes")"
    rm -f "$R/chip/out/chip.v" "$R/chip/out/chip.sdc"; fresh "$R/chip/log/genus"
    (cd "$R/chip" && genus -no_gui -files "$ROOT/scripts/chip_syn.tcl" -log "$R/chip/log/genus" < /dev/null) || true
    grep -h "ERROR_STOP\|^macros:" "$R"/chip/log/genus.log* 2>/dev/null || true
    grep -q "GENUS CHIP DONE" "$R"/chip/log/genus.log* 2>/dev/null && [ -s "$R/chip/out/chip.v" ] \
        || die "Genus chip dừng giữa chừng: xem $R/chip/log/genus.log"
}

st_pnr() {
    [ -f "$R/chip/out/chip.v" ] || die "chưa có netlist chip: chạy bước syn trước"
    local rc=0
    fresh "$R/chip/log/innovus"
    (cd "$R/chip" && innovus $INNOVUS_OPTS -files "$ROOT/scripts/chip_pnr.tcl" -log "$R/chip/log/innovus" < /dev/null) || rc=$?
    grep -h "^GATE\|ERROR_STOP" "$R"/chip/log/innovus.log* 2>/dev/null | tail -12 || true
    [ $rc -eq 0 ] || die "Innovus chip dừng (mã $rc): xem dòng GATE/ERROR_STOP ở trên, $R/chip/gate/ và $R/chip/log/innovus.log"
    grep -q "INNOVUS CHIP DONE" "$R"/chip/log/innovus.log* 2>/dev/null || die "Innovus chip dừng giữa chừng (không tới INNOVUS CHIP DONE): xem $R/chip/log/innovus.log"
}

st_report() {
    echo "==== row: $(cat "$R/row/chosen.txt" 2>/dev/null)"; cat "$R/row/macro.txt" 2>/dev/null || true
    echo "==== cổng chặn chip"
    for g in "$R"/chip/gate/*.txt; do [ -f "$g" ] && echo "$(basename "$g" .txt): $(tr '\n' ' ' < "$g")"; done
    echo "==== tóm tắt"; cat "$R/chip/summary.txt" 2>/dev/null || echo "(chưa tới signoff)"
    grep -h -A1 "WARNING_TRY" "$R"/chip/log/*.log* "$ROWFLOW"/runs/gpdk045/macro*/log/*.log* 2>/dev/null > "$R/log/warnings_try.txt" || true
    echo "==== $(grep -c WARNING_TRY "$R/log/warnings_try.txt" || true) lệnh lệch version (đã bỏ qua): $R/log/warnings_try.txt"
}

STAGES=${*:-check preflight abstract row syn pnr report}
for s in $STAGES; do
    type "st_$s" >/dev/null 2>&1 || die "không có bước '$s' (check preflight abstract row syn pnr report)"
    echo; echo "######## $s  $(date '+%F %T')"
    "st_$s"
done
