#!/bin/bash
# check_env.sh - CHỈ ĐỌC, vài giây, không cần license: server đủ đồ để chạy run_chip.sh chưa?
#   bash pd45_chip/tools/check_env.sh        (hoặc ./run_chip.sh check)
#   FAIL = chắc chắn chạy hỏng: sửa config.sh (hoặc module load) rồi chạy lại script này
#   WARN = chạy được nhưng kém đi / thiếu báo cáo; đọc rồi tự quyết
# Lối tắt: PDK ở chỗ khác thì chạy  PDK_DIR=/duong/dan bash pd45_chip/tools/check_env.sh
ROOT=$(cd "$(dirname "$0")/.." && pwd)
source "$ROOT/config.sh"
nf=0; nw=0
ok()   { printf "  OK    %s\n" "$*"; }
warn() { printf "  WARN  %s\n" "$*"; nw=$((nw+1)); }
fail() { printf "  FAIL  %s\n" "$*"; nf=$((nf+1)); }
file_ok() { [ -s "$2" ] && [ -r "$2" ] && ok "$1 = $2" || fail "$1 = '$2' không có / rỗng / không đọc được: sửa config.sh"; }

echo "== 1. Tool (thiếu thì: module load / source file setup của trường)"
for t in innovus genus; do
    p=$(command -v $t) && ok "$t: $p" || fail "không có '$t' trong PATH"
done
if command -v innovus >/dev/null; then
    v=$(timeout 120 innovus -version 2>/dev/null | grep -m1 -iE "innovus|v[0-9]+\.[0-9]+") || true
    [ -n "$v" ] && ok "innovus version: $v" || warn "innovus -version không in gì (license? xem preflight sau)"
fi
command -v genus >/dev/null && { v=$(timeout 120 genus -version 2>/dev/null | grep -m1 -iE "genus|v[0-9]+\.[0-9]+"); [ -n "$v" ] && ok "genus version: $v" || warn "genus -version không in gì"; }
pv=$(python3 -c 'import sys; print("%d.%d.%d" % sys.version_info[:3]) if sys.version_info >= (3, 6) else sys.exit(1)' 2>/dev/null)
[ -n "$pv" ] && ok "python3 $pv: $(command -v python3)" || fail "python3 không có / không chạy được / < 3.6 (abstract/gen.py cần)"
[ "${BASH_VERSINFO[0]}" -ge 4 ] && ok "bash $BASH_VERSION" || fail "bash < 4"
for t in timeout grep sed awk find df nproc; do command -v $t >/dev/null || warn "thiếu lệnh $t"; done

echo "== 2. License"
if [ -n "$LM_LICENSE_FILE$CDS_LIC_FILE" ]; then ok "LM_LICENSE_FILE=$LM_LICENSE_FILE CDS_LIC_FILE=$CDS_LIC_FILE"
else warn "LM_LICENSE_FILE / CDS_LIC_FILE trống (có thể trường đặt trong file setup; preflight sẽ biết chắc)"; fi
if command -v lmstat >/dev/null; then
    lmstat -a 2>/dev/null | grep -iE "Users of (Innovus|Genus|invs|Genus_Synthesis)[^:]*:" | head -4 | sed 's/^/        /'
fi

echo "== 3. Thư viện trong config.sh"
[ -d "$PDK_DIR" ] && ok "PDK_DIR = $PDK_DIR" || fail "PDK_DIR = '$PDK_DIR' không có thư mục: sửa config.sh hoặc chạy với PDK_DIR=..."
file_ok STD_LEF "$STD_LEF"
for c in SS TT FF; do v=LIB_$c; file_ok $v "${!v}"; done
if [ -s "$STD_LEF" ]; then
    nl=$(grep -cE "^\s*TYPE\s+ROUTING" "$STD_LEF")
    [ "$nl" -ge 6 ] && ok "LEF: $nl lớp routing" || fail "LEF chỉ có $nl lớp routing (cần >= 6: ring/stripe dùng 2 lớp trên cùng + Metal4/5)"
    grep -qE "^\s*SITE\s" "$STD_LEF" && ok "LEF có SITE" || fail "LEF không có SITE: đây không phải LEF tech+cell (cần gsclib045.lef bản có lớp)"
    # cùng mẫu tên với abstract/gen.py
    for k in "FILL[0-9]*:FAIL" "TIE(HI|LO):FAIL" "DECAP:WARN" "CLKBUFX:WARN" "CLKINVX:WARN" "ANTENNA:WARN" "(TLATNTSCA|ICG|CKLNQ):WARN"; do
        pat=${k%:*}; lvl=${k##*:}
        n=$(grep -ciE "^\s*MACRO\s+$pat" "$STD_LEF")
        if [ "$n" -gt 0 ]; then ok "cell $pat: $n"; elif [ $lvl = FAIL ]; then fail "LEF không có cell $pat"; else warn "LEF không có cell $pat (flow bỏ qua bước dùng nó)"; fi
    done
fi
for c in SS TT FF; do v=LIB_$c; f=${!v}
    [ -s "$f" ] || continue
    n=$(grep -cE "^\s*cell\s*\(" "$f")
    [ "$n" -gt 50 ] && ok "$v: $n cell" || fail "$v chỉ có $n cell: không phải lib cell chuẩn"
done

echo "== 4. File tuỳ chọn (trống thì flow tự lùi về cách khác)"
if [ -n "$GPDK_KIT" ]; then
    for c in SS TT FF; do v=QRC_$c; [ -s "${!v}" ] && ok "$v = ${!v}" || fail "GPDK_KIT đã đặt mà $v = '${!v}' không có (xem WARNING ở trên)"; done
else warn "GPDK_KIT trống: RC lấy từ LEF (kém chính xác hơn QRC)"; fi
if [ -n "$GIO_LEF" ]; then
    [ -s "$GIO_LEF" ] && ok "GIO_LEF = $GIO_LEF" || fail "GIO_LEF = '$GIO_LEF' không có"
    for p in PADDI PADDO; do grep -qE "^\s*MACRO\s+$p\b" "$GIO_LEF" 2>/dev/null || fail "GIO_LEF không có pad $p (rtl/gemm_chip.v dùng tên này)"; done
else ok "GIO_LEF trống: dùng pad abstract (GIẢ ĐỊNH 60 x 150 um)"; fi
[ -z "$GDS_MAP" ] && ok "GDS_MAP trống: không xuất GDS" || { [ -s "$GDS_MAP" ] && ok "GDS_MAP = $GDS_MAP" || fail "GDS_MAP = '$GDS_MAP' không có"; }

echo "== 5. Thử đọc LEF/lib bằng chính gen.py (vào thư mục tạm, không đụng runs/)"
if [ -n "$pv" ] && [ -s "$STD_LEF" ] && [ -s "$LIB_SS" ] && [ -s "$LIB_TT" ] && [ -s "$LIB_FF" ]; then
    t=$(mktemp -d)
    if out=$(python3 "$ROOT/abstract/gen.py" "$t" "$STD_LEF" "$LIB_SS" "$LIB_TT" "$LIB_FF" $GIO_LEF 2>&1); then ok "$(echo "$out" | tail -1)"
    else fail "gen.py lỗi:"; echo "$out" | tail -5 | sed 's/^/        /'; fi
    rm -rf "$t"
else warn "bỏ qua (thiếu python3 hoặc file thư viện ở trên)"; fi

echo "== 6. Mã nguồn project"
RF=$ROOT/../innovus
for d in "$ROOT/rtl" "$ROOT/scripts" "$ROOT/abstract" "$RF/scripts/genus" "$RF/scripts/innovus" "$RF/rtl"; do
    [ -d "$d" ] && ok "có $(basename "$(dirname "$d")")/$(basename "$d")" || fail "thiếu thư mục $d (chép thiếu? cần cả pd45_chip/ và innovus/ cạnh nhau)"
done
# chép từ Windows/OneDrive hay dính CRLF (Verilog thì không sao): bash/tcl/python trên Linux sẽ lỗi khó hiểu
# đếm CR bằng tr | wc: Git Bash nuốt CR trong $(...) và awk của nó bỏ CR khi đọc, nên grep/awk báo sai trên Windows
crlf=$(find "$ROOT" "$RF" -path '*/runs' -prune -o -type f \( -name '*.sh' -o -name '*.tcl' -o -name '*.py' \) \
       -exec sh -c 'for f; do [ "$(tr -dc "\r" < "$f" | wc -c)" -gt 0 ] && echo "$f"; done' _ {} +)
[ -z "$crlf" ] && ok "không file nào dính CRLF" || fail "$(echo "$crlf" | wc -l) file dính CRLF (Windows), sửa: find pd45_chip innovus -type f \\( -name '*.sh' -o -name '*.tcl' -o -name '*.py' \\) -exec sed -i 's/\\r\$//' {} +"

echo "== 7. Máy và cấu hình chạy"
mkdir -p "$ROOT/runs" 2>/dev/null && [ -w "$ROOT/runs" ] && ok "ghi được $ROOT/runs" || fail "không ghi được $ROOT/runs (chép project vào thư mục của mình)"
free_g=$(df -Pk "$ROOT" | awk 'NR==2 {printf "%d", $4/1048576}'); free_g=${free_g:-0}
[ "$free_g" -ge 20 ] && ok "đĩa trống ${free_g} GB" || warn "đĩa trống ${free_g} GB (< 20 GB: db mỗi bước + 7 mức row có thể đầy)"
np=$(nproc 2>/dev/null || echo 1)
[ "$CORES" -le "$np" ] && ok "CORES=$CORES (máy có $np)" || warn "CORES=$CORES > $np nhân của máy: đặt CORES=$np"
mem_g=$(awk '/MemAvailable/ {printf "%d", $2/1048576}' /proc/meminfo 2>/dev/null)
[ -z "$mem_g" ] || { [ "$mem_g" -ge 8 ] && ok "RAM trống ${mem_g} GB" || warn "RAM trống ${mem_g} GB (< 8 GB: Innovus chip có thể chậm/chết)"; }
echo "$CLK_PERIOD" | grep -qE '^[0-9]+(\.[0-9]+)?$' && ok "CLK_PERIOD=$CLK_PERIOD ns" || fail "CLK_PERIOD='$CLK_PERIOD' không phải số"
echo "$ROW_UTILS" | grep -qE '^[0-9 ]+$' && ok "ROW_UTILS=$ROW_UTILS" || fail "ROW_UTILS='$ROW_UTILS' phải là các số nguyên cách nhau dấu cách"
[ -z "$SRAM_UM2_PER_BIT" ] || echo "$SRAM_UM2_PER_BIT" | grep -qE '^[0-9]+(\.[0-9]+)?$' || fail "SRAM_UM2_PER_BIT='$SRAM_UM2_PER_BIT' không phải số"

echo
echo "CHECK_ENV fail=$nf warn=$nw  ($([ $nf -eq 0 ] && echo "đủ đồ: chạy tiếp ./run_chip.sh" || echo "sửa các dòng FAIL rồi chạy lại"))"
[ $nf -eq 0 ]
