#!/bin/bash
# check_env.sh - chỉ đọc, vài giây: server đủ đồ để chạy run_icc2.sh chưa?
#   FAIL = chắc chắn hỏng: sửa config.sh rồi chạy lại.  WARN = chạy được nhưng thiếu một phần.
ROOT=$(cd "$(dirname "$0")/.." && pwd)
source "$ROOT/config.sh"
nf=0; nw=0
ok()   { printf "  OK    %s\n" "$*"; }
warn() { printf "  WARN  %s\n" "$*"; nw=$((nw+1)); }
fail() { printf "  FAIL  %s\n" "$*"; nf=$((nf+1)); }
need() { [ -n "$2" ] && [ -e "$2" ] && ok "$1 = $2" || fail "$1 = '$2' không có: đặt trong config.sh"; }

echo "== 1. Tool Synopsys"
case $SYN in dc) syn=dc_shell;; fc) syn=fc_shell;; *) fail "SYN phải là dc hoặc fc"; syn=dc_shell;; esac
for t in $syn $PNR_SHELL; do p=$(command -v $t) && ok "$t: $p" || fail "không có '$t' trong PATH"; done
[ "${BASH_VERSINFO[0]}" -ge 4 ] && ok "bash $BASH_VERSION" || fail "bash < 4"

echo "== 2. License"
L=${SNPSLMD_LICENSE_FILE:-$LM_LICENSE_FILE}
if [ -z "$L" ]; then warn "SNPSLMD_LICENSE_FILE / LM_LICENSE_FILE trống (có thể trường đặt chỗ khác)"
else
    ok "license = $L"
    for s in ${L//:/ }; do case $s in *@*)
        h=${s#*@}; p=${s%@*}
        timeout 5 bash -c "</dev/tcp/$h/$p" 2>/dev/null && ok "kết nối được $s" || warn "không kết nối được license server $s: preflight sẽ thử mở tool thật";;
    esac; done
fi

echo "== 3. Thư viện SAED32 (SAED_REF=$SAED_REF)"
[ -d "$SAED_REF" ] && ok "SAED_REF có" || fail "không thấy SAED_REF: tìm bằng  find / -type d -name saed32_rvt.ndm 2>/dev/null  rồi đặt SAED_REF= thư mục chứa CLIBs/"
for f in $NDM_STD; do need NDM_STD "$f"; done
case $SRAM_SET in big|small) ok "SRAM_SET=$SRAM_SET";; *) fail "SRAM_SET phải là big hoặc small";; esac
case $NDM_SRAM in "$ROOT"/runs_lib/*)   # tự tạo từ EDK (bước sramlib)
    if [ -e "$NDM_SRAM" ]; then ok "NDM_SRAM = $NDM_SRAM (đã tạo)"
    else
        ok "NDM_SRAM chưa có: bước sramlib sẽ tạo $NDM_SRAM"
        need SRAM_LEF "$SRAM_LEF"
        for c in SRAM1RW256x128 SRAM1RW64x128 SRAM2RW128x32; do grep -qsE "^MACRO $c[[:space:]]*$" "$SRAM_LEF" && ok "LEF có $c" || fail "LEF không có $c: dùng SRAM_SET=small"; done
        [ "$(echo $SRAM_DB | wc -w)" -eq 4 ] && for f in $SRAM_DB; do need SRAM_DB "$f"; done || fail "SRAM_DB cần 4 file saed32sram_{ss0p95v,ff1p16v}{125c,n40c}.db trong \$EDK_SRAM/db_nldm (EDK_SRAM=$EDK_SRAM), thấy: '$SRAM_DB'"
        [ -n "$TECH_TF" ] || fail "cần TECH_TF (tạo NDM SRAM)"
        p=$(command -v $LM_SHELL) && ok "$LM_SHELL: $p" || fail "không có '$LM_SHELL' trong PATH (cùng thư mục bin với fc_shell/icc2_shell)"
    fi ;;
*) need NDM_SRAM "$NDM_SRAM" ;; esac
if [ "$SYN" != fc ]; then   # FC lấy timing thẳng từ NDM, không cần .db
    for f in $DB_SS; do need DB_SS "$f"; done
    [ "$(echo $DB_SS | wc -w)" -ge 1 ] || fail "DB_SS trống: cần saed32rvt_ss0p75v125c.db, bộ SRAM big thì ss0p95v125c.db (repo GitHub Anilesh-Benjamin/saed32nm_edk)"
    if [ -n "$DB_SRAM" ]; then need DB_SRAM "$DB_SRAM"; else warn "DB_SRAM trống: DC coi SRAM là hộp đen (rtl/sram_bbox.v), ICC2 vẫn có timing SRAM từ NDM"; fi
fi
if [ -n "$TECH_TF" ]; then need TECH_TF "$TECH_TF"; else warn "TECH_TF trống: dùng tech nhúng trong NDM (create_lib -use_technology_lib)"; fi
need TLU_MAX "$TLU_MAX"; need TLU_MIN "$TLU_MIN"; need TLU_MAP "$TLU_MAP"
if [ -n "$TLU_NOM" ]; then need TLU_NOM "$TLU_NOM"; else warn "TLU_NOM trống: góc tt dùng TLU+ Cmax"; fi
if [ -n "$ANT_RULES" ]; then need ANT_RULES "$ANT_RULES"; else warn "ANT_RULES trống: không kiểm antenna (tìm: find \$SAED_REF -iname \"*ant*.tcl\")"; fi
case $V_TT in none) ok "V_TT=none: không thêm góc tt (NDM SRAM của lab không có tt)";; *) echo "$V_TT" | grep -qE "^[0-9.]+$" && ok "góc tt $V_TT V" || fail "V_TT phải là số hoặc none";; esac
for c in $CORNERS; do case $c in ss125|ssm40|ffm40|ff125|tt) ;; *) fail "CORNERS có góc lạ: $c (chỉ ss125 ssm40 ffm40 ff125 tt)";; esac; done
echo " $CORNERS " | grep -q " ss" && echo " $CORNERS " | grep -q " ff" && ok "CORNERS=$CORNERS" || fail "CORNERS cần ít nhất 1 góc ss và 1 góc ff"
for v in ECO_ROUNDS NDR_WEIGHT OPT_POWER; do echo "${!v}" | grep -qE "^[0-9]+$" && ok "$v=${!v}" || fail "$v phải là số nguyên"; done
if [ -n "$GDS_STD$GDS_SRAM$GDS_MAP" ]; then for f in $GDS_STD; do need GDS_STD "$f"; done; for f in $GDS_SRAM; do need GDS_SRAM "$f"; done; need GDS_MAP "$GDS_MAP"
    [ -n "$GDS_STD" ] && [ -n "$GDS_SRAM" ] || fail "GDS_STD và GDS_SRAM phải có cả hai"
else warn "GDS_* trống: không xuất GDS"; fi
if [ "$CHIP" = 1 ]; then
    echo "== 3b. Vòng pad (CHIP=1, EDK_IO=$EDK_IO)"
    [ "$SYN" = fc ] && ok "SYN=fc" || fail "CHIP=1 chỉ chạy với SYN=fc (dc_syn chưa có vòng pad)"
    need PAD_LEF "$PAD_LEF"
    [ "$(echo $PAD_DB | wc -w)" -eq 4 ] && for f in $PAD_DB; do need PAD_DB "$f"; done || fail "PAD_DB cần 4 file saed32io_wb_{ss0p95v,ff1p16v}{125c,n40c}*.db trong \$EDK_IO/db_nldm, thấy: '$PAD_DB'"
    [ -n "$TECH_TF" ] || fail "CHIP=1 cần TECH_TF (tạo NDM pad)"
    p=$(command -v $LM_SHELL) && ok "$LM_SHELL: $p" || fail "không có '$LM_SHELL' trong PATH (cùng thư mục bin với icc2_shell)"
    ok "lõi V_SS=$V_SS V_FF=$V_FF, VDDIO 2,25/2,75 V"
fi

echo "== 4. Mã nguồn"
core=$ROOT/../pd45_chip/rtl/gemm_io.v
[ "$SMOKE" = 1 ] && core=$ROOT/rtl/smoke_core.v
ram=memory_saed32.v; [ "$SRAM_SET" = small ] && ram=gemm_ram_saed32.v
for f in "$ROOT/rtl/$ram" $([ "$CHIP" = 1 ] && echo "$ROOT/rtl/gemm_chip32.v") "$ROOT/../pd45_chip/rtl/GEMM_top.v" "$core" "$ROOT/../pd45_chip/rtl/PE.v"; do
    [ -s "$f" ] && ok "có $(basename "$f")" || fail "thiếu $f (cần pd32_icc2/ và pd45_chip/ cạnh nhau)"
done
crlf=$(find "$ROOT" -path '*/runs*' -prune -o -type f \( -name '*.sh' -o -name '*.tcl' \) \
       -exec sh -c 'for f; do [ "$(tr -dc "\r" < "$f" | wc -c)" -gt 0 ] && echo "$f"; done' _ {} +)
[ -z "$crlf" ] && ok "không file nào dính CRLF" || fail "file dính CRLF, sửa: find pd32_icc2 -type f \\( -name '*.sh' -o -name '*.tcl' \\) -exec sed -i 's/\\r\$//' {} +"

echo "== 5. Máy"
R=$ROOT/runs
[ "$SMOKE" = 1 ] && R+=_smoke
[ "$CHIP" = 1 ] && R+=_chip
mkdir -p "$R" 2>/dev/null && [ -w "$R" ] && ok "ghi được $R/" || fail "không ghi được $R"
free_g=$(df -Pk "$ROOT" | awk 'NR==2 {printf "%d", $4/1048576}')
[ "${free_g:-0}" -ge 20 ] && ok "đĩa trống ${free_g} GB" || warn "đĩa trống ${free_g} GB (< 20 GB)"
np=$(nproc 2>/dev/null || echo 1)
[ "$CORES" -le "$np" ] && ok "CORES=$CORES (máy có $np)" || warn "CORES=$CORES > $np nhân"
echo "$CLK_PERIOD" | grep -qE '^[0-9]+(\.[0-9]+)?$' && ok "CLK_PERIOD=$CLK_PERIOD ns" || fail "CLK_PERIOD không phải số"

echo
echo "CHECK_ENV fail=$nf warn=$nw  ($([ $nf -eq 0 ] && echo "đủ đồ: chạy ./run_icc2.sh" || echo "sửa các dòng FAIL rồi chạy lại"))"
[ $nf -eq 0 ]
