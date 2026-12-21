#!/bin/bash
# find_on_server.sh - CHỈ ĐỌC: khảo sát server cho bản full chip 32nm (SAED32, DC + ICC2, có vòng pad IO).
# Ghi ra find_report.txt rồi gửi file đó lại. Không sửa, không xoá, không chép gì; không cần sudo; không mở tool.
#   bash tools/find_on_server.sh                       (vài phút)
#   ROOTS="/data /home" bash tools/find_on_server.sh   (chỉ tìm trong các thư mục này)
OUT=${OUT:-find_report.txt}
ROOTS=${ROOTS:-"/data /opt /tools /cad /eda /usr/local /usr/synopsys /home"}
T=${T:-600}     # giây tối đa cho mỗi lần find (ổ mạng chậm thì tăng)
fnd() { timeout "$T" find $ROOTS "$@" 2>/dev/null; }
f() { echo; echo "### $1"; shift; fnd "$@" | head -40; }
# LEF: mỗi MACRO một dòng: tên | loại | kích thước (µm) | chân(hướng)[dùng]
lef_macros() {
    awk '/^MACRO /{m=$2;c="";s="";ps="";p=""}
         m && /^ *CLASS /{c=$2" "$3; gsub(";","",c)}
         m && /^ *SIZE /{s=$2"x"$4}
         m && /^ *PIN /{p=$2}
         p && /^ *DIRECTION /{ps=ps" "p"("$2")"}
         p && /^ *USE /{ps=ps"["$2"]"}
         /^ *END /{if($2==p)p=""; if(m && $2==m){gsub(";","",ps); print m" | "c" | "s" |"ps; m=""}}' "$1"
}
LIBT="io_std stdcell_rvt stdcell_hvt stdcell_lvt sram sram_lp pll"
{
echo "host=$(hostname)  date=$(date '+%F %T')  roots=$ROOTS"

echo; echo "### 0. Máy"
grep -h "^PRETTY_NAME" /etc/os-release 2>/dev/null
echo "cpu=$(nproc 2>/dev/null)  ram=$(free -g 2>/dev/null | awk '/^Mem/{print $2" GB"}')  đĩa trống HOME=$(df -h "$HOME" 2>/dev/null | awk 'NR==2{print $4}')"

echo; echo "### 1a. Tool trong PATH (không mở tool, chỉ xem đường dẫn; version thường nằm trong tên thư mục)"
for t in dc_shell icc2_shell icc2_lm_shell lc_shell pt_shell fm_shell icv StarXtract grdgenxo vcs verdi lmutil lmstat genus innovus; do
    p=$(command -v $t); printf "%-14s %s\n" $t "${p:+$(readlink -f "$p")}${p:--}"
done
f "1b. Tool Synopsys đã cài (kể cả chưa có trong PATH; nhiều tool là symlink)" -maxdepth 7 \( -type f -o -type l \) -path "*bin*" \( -name dc_shell -o -name icc2_shell -o -name icc2_lm_shell -o -name lc_shell -o -name pt_shell -o -name fm_shell -o -name icv -o -name StarXtract -o -name grdgenxo \)

echo; echo "### 2. License"
echo "SNPSLMD_LICENSE_FILE=$SNPSLMD_LICENSE_FILE"; echo "LM_LICENSE_FILE=$LM_LICENSE_FILE"
for e in $(echo "$SNPSLMD_LICENSE_FILE:$LM_LICENSE_FILE" | tr ':' ' '); do
    case $e in
        *@*) p=${e%@*}; h=${e#*@}
             if timeout 3 bash -c "</dev/tcp/$h/$p" 2>/dev/null; then echo "  mở được cổng $p trên $h"; else echo "  KHÔNG tới được $p@$h"; fi;;
        *)   [ -e "$e" ] && echo "  file license có: $e" || echo "  file license không có: $e";;
    esac
done
LM=$(command -v lmutil); [ -n "$LM" ] && LM="$LM lmstat" || LM=$(command -v lmstat)
if [ -n "$LM" ] && [ -n "$SNPSLMD_LICENSE_FILE$LM_LICENSE_FILE" ]; then
    echo "  feature Synopsys trên server license (Users of ...):"
    timeout 60 $LM -a -c "${SNPSLMD_LICENSE_FILE:-$LM_LICENSE_FILE}" 2>/dev/null | grep "Users of" |
        grep -iE "design-compiler|dc-ultra|dc-expert|dc-extension|icc2|iccompiler|ic-compiler|library-compiler|primetime|formality|starrc|icvalidator|vcs" | head -30
fi

f "3a. Thư mục SAED32 EDK" -maxdepth 7 -type d \( -iname "SAED32*EDK*" -o -iname "saed32nm*" -o -iname "32_28nm" \)
f "3b. Bộ lab ICC2 (thư mục CLIBs chứa NDM)" -maxdepth 9 -type d -name CLIBs

echo; echo "### 4. Từng thư viện: thư mục con, số file theo đuôi, các góc (.db)"
fnd -maxdepth 10 -type d \( -name io_std -o -name stdcell_rvt -o -name stdcell_hvt -o -name stdcell_lvt -o -name sram -o -name sram_lp -o -name pll \) | head -20 |
while read -r d; do
    echo; echo "-- $d"
    echo "   con: $(ls "$d" 2>/dev/null | tr '\n' ' ')"
    echo "   đuôi: $(find "$d" -maxdepth 4 -type f 2>/dev/null | sed -n 's/.*\.\([A-Za-z0-9]*\)$/\1/p' | sort | uniq -c | tr -s ' ' | tr '\n' ',')"
    echo "   góc: $(find "$d" -maxdepth 4 -name '*.db' 2>/dev/null | sed 's#.*/##; s/\.db$//' | sort -u | tr '\n' ' ')"
    echo "   ndm/milkyway: $(find "$d" -maxdepth 4 -type d \( -name '*.ndm' -o -name milkyway -o -name 'saed32*' \) 2>/dev/null | sed "s#^$d/##" | head -8 | tr '\n' ' ')"
done

echo; echo "### 5a. Pad IO: các MACRO trong LEF (tên | loại | kích thước µm | chân)"
for l in $(fnd -maxdepth 10 -type f \( -iname "saed32io*.lef" -o -ipath "*io_std*" -iname "*.lef" \) | head -4); do
    echo "-- $l"; lef_macros "$l" | head -60
done
f "5b. Pad IO: .lib dạng chữ (đọc được pg_pin, điện áp)" -maxdepth 10 -type f \( -iname "saed32io*.lib" -o -iname "saed32io*.lib.gz" \)
L=$(fnd -maxdepth 10 -type f \( -iname "saed32io*.lib" -o -iname "saed32io*.lib.gz" \) | head -1)
[ -n "$L" ] && { echo "   trong $L:"; zcat -f "$L" | grep -hE "^\s*(voltage_map|nom_voltage|nom_temperature|time_unit)" | sort -u | head -12
                 echo "   pg_pin: $(zcat -f "$L" | grep -o 'pg_pin *( *[A-Za-z0-9_]*' | sed 's/.*(//; s/ //g' | sort | uniq -c | tr -s ' ' | tr '\n' ',')"; }
f "5c. Pad IO: NDM / Milkyway / GDS" -maxdepth 10 \( -iname "*io*.ndm" -o -type d -iname "saed32_io*" -o -iname "saed32io*.gds*" \)

f "6a. Tech file (.tf)"                   -maxdepth 10 -type f -iname "saed32nm*.tf"
f "6b. TLU+ (Cmax/Cmin/nominal) + map"    -maxdepth 10 -type f \( -iname "*.tluplus" -o -iname "*tf_itf_tluplus*.map" \)
f "6c. ITF / nxtgrd (StarRC)"             -maxdepth 10 -type f \( -iname "saed32*.itf" -o -iname "*.nxtgrd" \)
f "6d. Luật antenna"                      -maxdepth 10 -type f -ipath "*saed32*" -iname "*ant*"
f "6e. Map GDS (stream out)"              -maxdepth 10 -type f -ipath "*saed32*" \( -iname "*gds*.map" -o -iname "*stream*.map" -o -iname "*layer*.map" \)
f "6f. Deck DRC/LVS IC Validator"         -maxdepth 10 -ipath "*saed32*" \( -iname "*.rs" -o -iname "*drc*.ev*" -o -iname "*lvs*.ev*" -o -type d -iname "icv*runset*" \)

f "7a. SRAM: LEF"                         -maxdepth 10 -type f -ipath "*saed32*" -iname "*sram*.lef"
f "7b. SRAM: model Verilog (để mô phỏng)" -maxdepth 10 -type f -ipath "*sram*" \( -iname "*.v" -o -iname "*.sv" \)
f "7c. Cell chuẩn: model Verilog"         -maxdepth 10 -type f -iname "saed32nm*.v"
} > "$OUT" 2>&1
echo "xong: $OUT ($(wc -l < "$OUT") dòng) - gửi file này lại"
