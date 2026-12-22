# config.sh - FILE DUY NHẤT cần sửa trên server. run_chip.sh tự source.
# Row (innovus/env_gpdk045.tcl) cũng lấy thư viện từ PDK_DIR này: hai mức dùng chung một bộ.
export PDK_DIR=${PDK_DIR:-/data/loadtest-eda-design/INNOVUS/DESIGN/GPDK/LIBS/GPDK045}
export STD_LEF=${STD_LEF:-$PDK_DIR/gsclib045.lef}
export LIB_SS=${LIB_SS:-$PDK_DIR/timing/slow.lib}
export LIB_TT=${LIB_TT:-$PDK_DIR/timing/typical.lib}
export LIB_FF=${LIB_FF:-$PDK_DIR/timing/fast.lib}
export TEMP_SS=125 TEMP_TT=25 TEMP_FF=-40          # giống env_gpdk045.tcl của row

# QRC (trích RC dây) từ bộ GPDK045 đầy đủ gpdk045_v_6_0 (Cadence, bản 6.0, 09/2019).
# GPDK_KIT = thư mục đã giải nén. Trống: Innovus dùng RC trong LEF như trước. Row và chip dùng chung.
export GPDK_KIT=${GPDK_KIT:-}
qrc_of() { [ -n "$GPDK_KIT" ] || return 0
           [ -s "$GPDK_KIT/qrc/$1/qrcTechFile" ] && echo "$GPDK_KIT/qrc/$1/qrcTechFile" || echo "WARNING: thiếu $GPDK_KIT/qrc/$1/qrcTechFile" >&2; }
export QRC_SS=${QRC_SS:-$(qrc_of rcworst)} QRC_TT=${QRC_TT:-$(qrc_of typical)} QRC_FF=${QRC_FF:-$(qrc_of rcbest)}

# Pad thật của Cadence nếu server có: find / -iname "*giolib045*.lef" 2>/dev/null
# Để trống: dùng pad abstract do abstract/gen.py sinh (60 x 150 um, GIẢ ĐỊNH)
export GIO_LEF=${GIO_LEF:-}
export GDS_MAP=${GDS_MAP:-}                        # bộ GPDK045 này không có GDS: để trống

export CLK_PERIOD=${CLK_PERIOD:-10.0}              # ns, chung cho row và chip
export CORES=${CORES:-8}
# Thang mật độ của row, thử từ cao xuống: mức đầu tiên sạch timing + DRC + antenna được chọn.
# Mặc định ưu tiên chạy sạch: 55% gần mức row này đã sạch với OpenROAD/Nangate45 (53%). Sạch rồi mới ép die nhỏ:
# ROW_UTILS="75 65 55" (mức đã đạt không chạy lại). Các mức có sẵn: 93 90 88 85 82 80 75 65 55 45
export ROW_UTILS=${ROW_UTILS:-"55 45"}
export SRAM_UM2_PER_BIT=${SRAM_UM2_PER_BIT:-}  # trống: mật độ OpenRAM FreePDK45 từng macro (3,15 / 3,72 um2/bit); 1.20 = mức SRAM thương mại
export INNOVUS_OPTS=${INNOVUS_OPTS:-"-stylus -no_gui"}
