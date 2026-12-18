#!/bin/bash
# Chạy một thí nghiệm từ RTL tới signoff: Genus -> Innovus -> gom metric.
#   CLK_PERIOD=10.0 ./run_exp.sh base
#   CLK_PERIOD=10.0 STOP_AFTER=05 ./run_exp.sh cg     (chỉ tới CTS)
# Tên thí nghiệm: base cg mbff mvt cts act dens decapir combo (xem scripts/exp.tcl)
set -e
ROOT=$(cd "$(dirname "$0")" && pwd)
export EXP=${1:-base}
export PDK=${PDK:-tsmc18}            # tsmc18 (env.tcl) hoặc gpdk045 (env_gpdk045.tcl)
export CLK_PERIOD=${CLK_PERIOD:-10.0}
INNOVUS_OPTS=${INNOVUS_OPTS:-"-stylus -no_gui"}   # bản cũ dùng: INNOVUS_OPTS="-stylus -nowin"
L=$ROOT/runs/$PDK/$EXP/log
mkdir -p "$L"

if [ ! -f "$ROOT/sim/out/window.txt" ] || ! grep -q "clk_period_ns=$(printf %.4f "$CLK_PERIOD")" "$ROOT/sim/out/window.txt"; then
    echo "!! Chưa có activity cho chu kỳ $CLK_PERIOD ns: chạy CLK_PERIOD=$CLK_PERIOD ./sim/run_sim.sh trước"
    exit 1
fi

cd "$ROOT/runs/$PDK/$EXP"      # file tạm của tool nằm trong thư mục run
echo "== $PDK/$EXP: Genus";   genus -no_gui -files "$ROOT/scripts/genus/syn.tcl" -log "$L/genus"
echo "== $EXP: Innovus"; innovus $INNOVUS_OPTS -files "$ROOT/scripts/innovus/run_pnr.tcl" -log "$L/innovus"

# lệnh nào lệch version đều có dòng WARNING_TRY trong log
grep -h -A1 "WARNING_TRY\|WARNING_SKIP" "$L"/*.log* 2>/dev/null > "$L/warnings_try_skip.txt" || true
echo "== $EXP: $(grep -c WARNING_TRY "$L/warnings_try_skip.txt" || true) WARNING_TRY, xem $L/warnings_try_skip.txt"
python3 "$ROOT/tools/collect_metrics.py" "$ROOT"
