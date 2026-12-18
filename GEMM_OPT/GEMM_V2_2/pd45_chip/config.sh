# config.sh - FILE DUY NHẤT cần sửa trên server. run_chip.sh tự source.
# Row (innovus/env_gpdk045.tcl) cũng lấy thư viện từ PDK_DIR này: hai mức dùng chung một bộ.
export PDK_DIR=${PDK_DIR:-/data/loadtest-eda-design/INNOVUS/DESIGN/GPDK/LIBS/GPDK045}
export STD_LEF=${STD_LEF:-$PDK_DIR/gsclib045.lef}
export LIB_SS=${LIB_SS:-$PDK_DIR/timing/slow.lib}
export LIB_TT=${LIB_TT:-$PDK_DIR/timing/typical.lib}
export LIB_FF=${LIB_FF:-$PDK_DIR/timing/fast.lib}
export TEMP_SS=125 TEMP_TT=25 TEMP_FF=-40          # giống env_gpdk045.tcl của row

# Pad thật của Cadence nếu server có: find / -iname "*giolib045*.lef" 2>/dev/null
# Để trống: dùng pad abstract do abstract/gen.py sinh (60 x 150 um, GIẢ ĐỊNH)
export GIO_LEF=${GIO_LEF:-}
export GDS_MAP=${GDS_MAP:-}                        # bộ GPDK045 này không có GDS: để trống

export CLK_PERIOD=${CLK_PERIOD:-10.0}              # ns, chung cho row và chip
export CORES=${CORES:-8}
# Thang mật độ của row, thử từ cao xuống: mức đầu tiên sạch timing + DRC + antenna được chọn
export ROW_UTILS=${ROW_UTILS:-"93 90 88 85 82 80 75"}
export SRAM_UM2_PER_BIT=${SRAM_UM2_PER_BIT:-3.72}  # um2/bit RAM abstract: 3.72 đo bằng OpenRAM FreePDK45; 1.20 = mức SRAM thương mại (lạc quan)
export INNOVUS_OPTS=${INNOVUS_OPTS:-"-stylus -no_gui"}
