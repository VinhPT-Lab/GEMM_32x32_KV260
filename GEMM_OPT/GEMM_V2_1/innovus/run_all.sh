#!/bin/bash
# Chạy lần lượt các thí nghiệm (một job một lúc), rồi gom bảng so sánh.
#   CLK_PERIOD=10.0 ./run_all.sh
#   CLK_PERIOD=10.0 ./run_all.sh base cg cts      (chỉ vài thí nghiệm)
ROOT=$(cd "$(dirname "$0")" && pwd)
EXPS=${*:-"base cg mbff mvt cts act dens combo"}
for e in $EXPS; do
    echo "################ $e ################"
    "$ROOT/run_exp.sh" "$e" || echo "!! $e lỗi, xem runs/${PDK:-tsmc18}/$e/log"
done
python3 "$ROOT/tools/collect_metrics.py" "$ROOT"
