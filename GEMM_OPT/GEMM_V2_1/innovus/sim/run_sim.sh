#!/bin/bash
# Tạo file activity cho PE row. Chạy lại mỗi khi đổi CLK_PERIOD
# (activity phải cùng chu kỳ với SDC, nếu không công suất sẽ lệch).
#   CLK_PERIOD=10.0 ./sim/run_sim.sh
# Tham số thêm (không bắt buộc): N_TILES, TILE_M, WOVERLAP, DATA_MODE, SEED
set -e
cd "$(dirname "$0")"
mkdir -p out
P=${CLK_PERIOD:-10.0}
DEFS="CLK_PERIOD_NS=$P MAC_MODEL"
for v in N_TILES TILE_M WOVERLAP DATA_MODE SEED; do
    [ -n "${!v}" ] && DEFS="$DEFS $v=${!v}"
done

if command -v xrun >/dev/null 2>&1; then
    XD=""; for d in $DEFS; do XD="$XD +define+$d"; done
    xrun -64bit -access +rwc -timescale 1ns/1ps +define+XCELIUM $XD \
         -incdir ../rtl ../rtl/PE.v ../rtl/PE_row.v tb_pe_row.v -l out/xrun.log
elif command -v iverilog >/dev/null 2>&1; then
    ID=""; for d in $DEFS; do ID="$ID -D$d"; done
    iverilog -g2005 $ID -I ../rtl -o out/sim.vvp ../rtl/PE.v ../rtl/PE_row.v tb_pe_row.v
    vvp out/sim.vvp | tee out/iverilog.log
else
    echo "Không có xrun hay iverilog"; exit 1
fi
if grep -q "TB FAIL" out/*.log || ! grep -q "TB DONE" out/*.log; then echo "!! PE row sai so với mô hình"; exit 1; fi
echo "--- out/window.txt ---"; cat out/window.txt
ls -la out/
