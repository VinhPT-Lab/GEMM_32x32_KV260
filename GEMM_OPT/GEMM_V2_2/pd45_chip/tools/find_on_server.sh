#!/bin/bash
# find_on_server.sh - CHỈ ĐỌC: tìm trên server những thứ flow pd45_chip còn thiếu, ghi ra find_report.txt
#   bash find_on_server.sh            (chạy vài phút; không sửa, không xoá, không chép gì)
OUT=${OUT:-find_report.txt}
ROOTS=${ROOTS:-"/data /opt /tools /cad /eda /usr/local /home"}   # thêm thư mục cài tool của trường nếu biết
f() { echo; echo "### $1"; shift; find $ROOTS "$@" 2>/dev/null | head -40; }
{
echo "host=$(hostname)  date=$(date)  roots=$ROOTS"

echo; echo "### 0. Tool và version"
for t in innovus genus voltus tempus quantus pegasus pvs xrun xcelium iverilog ngspice spectre python3 tclsh; do
    printf "%-10s %s\n" $t "$(command -v $t || echo '-')"
done
command -v innovus >/dev/null && innovus -version 2>/dev/null | head -2
command -v genus   >/dev/null && genus -version 2>/dev/null | head -2
command -v lmstat  >/dev/null && lmstat -a 2>/dev/null | grep -iE "Users of (Innovus|Genus|Voltus)" | head

echo; echo "### 1. Bộ GPDK045 đang dùng"
P=/data/loadtest-eda-design/INNOVUS/DESIGN/GPDK/LIBS/GPDK045
ls -la $P $P/* 2>/dev/null | head -40
f "1a. Bộ GPDK045 gốc (thư mục gpdk045*)" -maxdepth 6 -type d -iname "gpdk045*"
f "1b. QRC tech file / captable"          -iname "qrcTechFile*" -o -iname "*.capTbl" -o -iname "*captable*"
f "1c. Layer map GDS / stream map"        -ipath "*gpdk045*" \( -iname "*.map" -o -iname "*layermap*" \)
f "1d. GDS của cell chuẩn"                -ipath "*045*" -iname "*.gds*"
f "1e. Deck DRC/LVS (PVS/Pegasus/Assura)" -ipath "*045*" \( -iname "*.rul" -o -iname "*pvl*" -o -iname "*drc*rule*" -o -iname "*lvs*rule*" \)
f "1f. Thư viện cell chuẩn 45nm khác (multi-Vt, MBFF)" -iname "*gsclib045*" -o -iname "*045*hvt*" -o -iname "*045*lvt*"

f "2. Pad IO giolib045" -iname "*giolib045*"

f "3. SRAM / memory compiler" \( -iname "*sram*" -o -iname "*memcomp*" -o -iname "*memory_compiler*" -o -iname "*rf_1p*" -o -iname "*rf_2p*" \) \( -iname "*.lib" -o -iname "*.lef" -o -type d \)

echo; echo "### 4. Decap / filler / ICG / antenna trong gsclib045.lef"
L=$(ls $P/*.lef 2>/dev/null | head -1)
[ -n "$L" ] && grep "^MACRO" $L | grep -iE "DECAP|FILL|TLAT|ICG|ANT|TIE|CLKBUF|CLKINV" | head -40
[ -n "$L" ] && echo "tổng số MACRO: $(grep -c '^MACRO' $L)"
grep -h "^\s*\(time_unit\|capacitive_load_unit\|nom_voltage\|nom_temperature\)" $P/timing/*.lib 2>/dev/null | sort | uniq -c
} > "$OUT" 2>&1
echo "xong: $OUT ($(wc -l < "$OUT") dòng)"
