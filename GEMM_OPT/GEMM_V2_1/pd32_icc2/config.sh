# config.sh - FILE DUY NHẤT cần sửa trên server. run_icc2.sh tự source.
# SAED_REF = thư mục gốc của bộ SAED32. Nhận hai kiểu:
#   bộ lab ICC2 "ref":          CLIBs/*.ndm   DBs/*.db   tech/*.tf *.tluplus *.map
#   repo yanfuti (Gitee) "library": ndm/*.ndm  tech/icc2/*.tf  tech/tluplus/*  (không có .db)
# Trống: tự tìm thư mục chứa saed32_rvt.ndm trong $HOME (tìm lâu thì đặt hẳn đường dẫn vào đây).
if [ -z "$SAED_REF" ]; then
    SAED_REF=$(find "$HOME" -maxdepth 8 -type d -name saed32_rvt.ndm -not -path "*/Trash/*" 2>/dev/null | head -1)   # bỏ bản trong thùng rác
    SAED_REF=$(dirname "$(dirname "$SAED_REF")")
fi
export SAED_REF
# file đầu tiên khớp mẫu trong thư mục (mẫu không dấu cách); không có thì trống, check_env báo FAIL
# luôn trả 0: run_icc2.sh chạy set -e, không thấy file tuỳ chọn thì chỉ để trống, không được thoát im lặng
pick() { local d=$1; shift; local p f; for p in "$@"; do for f in $d/$p; do [ -e "$f" ] && { echo "$f"; return 0; }; done; done; return 0; }
NDM_DIR=$(pick "$SAED_REF" CLIBs ndm); DB_DIR=$(pick "$SAED_REF" DBs db dbs)
# thư mục lib/$1 của EDK: thử ~/PDK_SYNOPSYS trước, không có thì tìm file LEF $2 trong $HOME
edk_lib() {
    local d; d=$(pick "$HOME" "PDK_SYNOPSYS/*/*/SAED32_EDK/lib/$1" "*/*/*/SAED32_EDK/lib/$1")
    [ -n "$d" ] || d=$(find "$HOME" -maxdepth 9 -type f -path "*/$1/lef/$2" -not -path "*/Trash/*" 2>/dev/null | head -1 | sed 's#/lef/[^/]*$##')
    echo "$d"
}

# --- bộ SRAM. big: 76 con to (1RW256x128, 1RW64x128, 2RW128x32), SRAM gọn hơn 27%. NDM của lab không chắc có 3 loại này,
#     nên bước sramlib tự tạo runs_lib/saed32_sram_big.ndm từ LEF + .db trong EDK lib/sram (một lần, dùng chung).
#     Không lấy lib/sram_lp: .db của nó thiếu chân ngủ SD/DS/LS mà LEF có, icc2_lm_shell báo NDM-031 rồi dừng.
#     small: 224 con nhỏ (1RW64x32, 2RW128x16) có sẵn trong NDM của lab. Đổi bộ thì chạy lại từ synth.
export SRAM_SET=${SRAM_SET:-big}
if [ "$SRAM_SET" = big ]; then
    export EDK_SRAM=${EDK_SRAM:-$(edk_lib sram saed32sram.lef)}
    export SRAM_LEF=${SRAM_LEF:-$(pick "$EDK_SRAM" lef/saed32sram.lef)}
    # lib/sram chỉ có góc 0,95 V (ss) / 1,16 V (ff): cell chuẩn chạy theo cùng điện áp
    export V_SS=${V_SS:-0.95} V_FF=${V_FF:-1.16}
    export SRAM_DB=${SRAM_DB:-$(for c in ss0p95v125c ss0p95vn40c ff1p16v125c ff1p16vn40c; do pick "$EDK_SRAM" "db_nldm/saed32sram_$c.db"; done | tr '\n' ' ')}
    export DB_SRAM=${DB_SRAM:-$(pick "$EDK_SRAM" db_nldm/saed32sram_ss0p95v125c.db)}
    DB_SS=${DB_SS:-$(for v in rvt hvt lvt; do pick "$DB_DIR" "saed32${v}_ss0p95v125c.db"; done | tr '\n' ' ')}
    export NDM_SRAM=${NDM_SRAM:-$ROOT/runs_lib/saed32_sram_big.ndm}
fi

# --- NDM cho ICC2 (có timing sẵn, ICC2 không cần .db)
export NDM_STD=${NDM_STD:-"$NDM_DIR/saed32_rvt.ndm $NDM_DIR/saed32_hvt.ndm $NDM_DIR/saed32_lvt.ndm"}
export NDM_SRAM=${NDM_SRAM:-$NDM_DIR/saed32_sram_lp.ndm}
# --- .db cho DC (repo yanfuti không có: đặt tay, ví dụ DB_SS=.../saed32rvt_ss0p75v125c.db)
export DB_SS=${DB_SS:-$(for v in rvt hvt lvt; do pick "$DB_DIR" "saed32${v}_ss0p75v125c.db" "*${v}*ss0p75v125c*.db" "*${v}*ss0p95v125c*.db"; done | tr '\n' ' ')}
# SRAMLP* nằm trong thư viện sramlp (NDM lab có ss0p75v125c, ss0p95v125c, ff0p95vn40c, ff1p16vn40c...): lấy góc 0,75 V cho khớp cell chuẩn
export DB_SRAM=${DB_SRAM:-$(pick "$DB_DIR" '*sramlp*ss0p75v125c*.db' '*sram*ss0p75v125c*.db' '*sramlp*ss0p95v125c*.db' 'saed32sram_ss0p95v125c.db' '*sram*ss0p95v125c*.db' '*sram*ss*.db')}
# --- công nghệ và RC
export TECH_TF=${TECH_TF:-$(pick "$SAED_REF/tech" 'icc2/*.tf' 'saed32nm_1p9m*.tf' '*.tf')}    # trống: lấy tech nhúng trong NDM_STD
export TLU_MAX=${TLU_MAX:-$(pick "$SAED_REF/tech" 'tluplus/*Cmax*.tluplus' '*Cmax*.tluplus')}
export TLU_MIN=${TLU_MIN:-$(pick "$SAED_REF/tech" 'tluplus/*Cmin*.tluplus' '*Cmin*.tluplus')}
export TLU_MAP=${TLU_MAP:-$(pick "$SAED_REF/tech" 'tluplus/*tf_itf_tluplus.map' '*tf_itf_tluplus.map' '*tluplus*.map')}
export TLU_NOM=${TLU_NOM:-$(pick "$SAED_REF/tech" 'tluplus/*nominal*.tluplus' '*nominal*.tluplus')}   # góc tt; trống thì tt dùng Cmax
# luật antenna của SAED32 (file Tcl ICC2); trống thì không kiểm antenna (WARNING)
export ANT_RULES=${ANT_RULES:-$(pick "$SAED_REF/tech" 'icc2/*ant*.tcl' '*ant*1p9m*.tcl' '*antenna*.tcl' 'milkyway/*ant*.tcl')}
export ANT_CELL=${ANT_CELL:-ANTENNA_RVT}  # diode chống antenna
# --- GDS (tuỳ chọn): trống thì không xuất GDS
export GDS_STD=${GDS_STD:-}
export GDS_SRAM=${GDS_SRAM:-}
export GDS_MAP=${GDS_MAP:-}

# --- bản full chip có vòng pad (CHIP=1 ./run_icc2.sh): kết quả riêng trong runs_chip/, bản lõi trong runs/ giữ nguyên
# pad wire-bond lấy từ EDK (thư mục lib/io_std có lef/ và db_nldm/). Trống: thử ~/PDK_SYNOPSYS rồi tìm trong $HOME
export CHIP=${CHIP:-0}
export SMOKE=${SMOKE:-0}
export GATE_STOP=${GATE_STOP:-$((1-SMOKE))} # 1: gate FAIL thì dừng (block vẫn lưu); 0: chỉ báo rồi chạy tiếp
if [ "$CHIP" = 1 ]; then
    [ "$SMOKE" = 1 ] && export PAD_OFFSET=${PAD_OFFSET:-450}
    EDK_IO=${EDK_IO:-$(edk_lib io_std saed32_io_wb_all.lef)}
    # thư viện pad chỉ có góc lõi 0,95 V (ss) / 1,16 V (ff): lõi chạy theo (bộ SRAM big cũng vậy; bộ small không pad dùng 0,75 / 0,95 V)
    export V_SS=${V_SS:-0.95} V_FF=${V_FF:-1.16}
fi
export EDK_IO
export PAD_LEF=${PAD_LEF:-$(pick "$EDK_IO/lef" saed32_io_wb_all.lef)}
export PAD_DB=${PAD_DB:-$(for c in ss0p95v125c_2p25v ss0p95vn40c_2p25v ff1p16v125c_2p75v ff1p16vn40c_2p75v; do pick "$EDK_IO" "db_nldm/saed32io_wb_$c.db" "db_ccs/saed32io_wb_$c.db"; done | tr '\n' ' ')}
export LM_SHELL=${LM_SHELL:-icc2_lm_shell}   # tạo NDM (bước sramlib, padlib)

# tổng hợp: dc (Design Compiler) hoặc fc (Fusion Compiler; dùng khi DC báo DCSH-1 "not enabled" như máy trường)
export SYN=${SYN:-dc}
# PnR: icc2_shell; không có license ICC2 thì PNR_SHELL=fc_shell (Fusion Compiler chạy được cùng script)
export PNR_SHELL=${PNR_SHELL:-icc2_shell}
export CLK_PERIOD=${CLK_PERIOD:-10.0}     # ns, giống bản 45nm và FPGA
export CORES=${CORES:-8}
export CORE_UTIL=${CORE_UTIL:-0.70}       # ICC2 tính cả macro: 0.70 -> lõi ~4,7 mm² (tools/est_area.py); nghẽn thì hạ 0.65
export MAX_LAYER=${MAX_LAYER:-M8}         # lớp đi dây tín hiệu cao nhất (M9 để nguồn)
# góc tt: NDM SRAM chỉ có góc ss/ff, không có tt -> mặc định tắt.
# NDM của trường có tt (vd tt0p85v25c cả cell chuẩn lẫn SRAM) thì đặt V_TT=0.85 để có báo cáo tt
export V_TT=${V_TT:-none}
# góc ICC2: ss125 ssm40 (setup), ffm40 ff125 (hold), đều có trong NDM SRAM. Muốn chạy nhanh hơn: CORNERS="ss125 ffm40"
export CORNERS=${CORNERS:-"ss125 ssm40 ffm40 ff125"}
export OPT_POWER=${OPT_POWER:-1}           # 1: CCD + tối ưu công suất/diện tích ở place/cts/route; 0: tắt phần công suất
export ECO_ROUNDS=${ECO_ROUNDS:-3}        # vòng ECO tối đa sau route
export NDR_WEIGHT=${NDR_WEIGHT:-1}        # 1: dây weight đi lớp trên, rộng + giãn x2 (như bản 45nm); 0: tắt nếu nghẽn

# ======== knob tối ưu theo bước (giải thích + giá trị nên thử: README "Knob theo bước"). Sweep: tools/sweep.sh
# 01 synth
export CLK_UNC=${CLK_UNC:-0.25}            # biên setup (ns) khi tổng hợp/place; CTS xong vẫn giữ
export CLK_UNC_HOLD=${CLK_UNC_HOLD:-0.25}  # biên hold trước CTS (sau CTS dùng CTS_HOLD_UNC)
export IO_DELAY_FRAC=${IO_DELAY_FRAC:-0.30} # input/output delay = phần của chu kỳ
export SYN_TO=${SYN_TO:-logic_opto}        # logic_opto (nhanh, chưa buffer) | initial_opto (có buffer, WNS tin được)
export VT_DONT_USE=${VT_DONT_USE:-}        # vd "*/*_LVT": cấm LVT (rò ít hơn, chậm hơn). Trống: dùng cả rvt/hvt/lvt
# 02 floorplan: CORE_UTIL ở trên
export SRAM_KEEPOUT=${SRAM_KEEPOUT:-3}     # um quanh mỗi SRAM (ring nguồn M5/M6 cần ~2,4)
export SRAM_ORIENT=${SRAM_ORIENT:-"R0 R180 MX MY"} # giữ hướng poly của SRAM
export PG_PIN_RECIPE=${PG_PIN_RECIPE:-}    # cách nối chân nguồn SRAM; trống: thử lần lượt m54 m56 m54_via m56_via m56_w025 m56_force, giữ cách tốt nhất
export PG_CHANNEL=${PG_CHANNEL:-1}         # 1: dải M4 dọc trong khe giữa các SRAM (như lab) để rail trong khe có nguồn; 0: tắt
# 03 place
export PLACE_EFFORT=${PLACE_EFFORT:-high}  # medium | high
export PLACE_MAX_UTIL=${PLACE_MAX_UTIL:-0.85} # mật độ tối đa vùng nghẽn khi place
export MAX_NET_LEN=${MAX_NET_LEN:-400}     # um, dây dài hơn bị chèn buffer
# 04 cts
export CTS_SKEW=${CTS_SKEW:-0.15}          # ns lệch clock mục tiêu
export CTS_MAX_FANOUT=${CTS_MAX_FANOUT:-24}
export CTS_MAXTRAN=${CTS_MAXTRAN:-}        # ns slew tối đa trên cây clock; trống: theo thư viện
export CTS_HOLD_UNC=${CTS_HOLD_UNC:-0.10}  # biên hold sau CTS
# 05 route
export ROUTE_ITERS=${ROUTE_ITERS:-40}      # vòng detail route tối đa
export REDUNDANT_VIA=${REDUNDANT_VIA:-medium} # low | medium | high: via đôi (bền hơn, có thể thêm DRC)
export QOR_MAX_PATHS=${QOR_MAX_PATHS:-10000}  # số path vi phạm tối đa đếm vào TNS/NVP

# ======== cổng chặn (gate): không đạt thì lưu block rồi dừng ở bước đó. Số không đọc được (-1) không chặn, trừ signoff
export GATE_SYN_WNS_MIN=${GATE_SYN_WNS_MIN:-}   # trống: không chặn (SYN_TO=logic_opto chưa có buffer)
export GATE_FP_UTIL_MAX=${GATE_FP_UTIL_MAX:-0.80}
export GATE_PWR_FLOAT_MAX=${GATE_PWR_FLOAT_MAX:-0} # SRAM/pad chưa nối nguồn (đếm theo net)
export GATE_PWR_DRC_MAX=${GATE_PWR_DRC_MAX:-0} # DRC lưới nguồn tăng thêm so với trước khi vẽ
export GATE_PLACE_WNS_MIN=${GATE_PLACE_WNS_MIN:--0.5} # ns, setup ss sau place
export GATE_CONG_MAX=${GATE_CONG_MAX:-1.0}      # % ô global route tràn sau place
export GATE_CTS_WNS_MIN=${GATE_CTS_WNS_MIN:--0.3}
export GATE_WNS_MIN=${GATE_WNS_MIN:-0}          # setup ở route/finish/signoff
export GATE_WHS_MIN=${GATE_WHS_MIN:-0}          # hold ở route/finish/signoff
export GATE_DRC_MAX=${GATE_DRC_MAX:-0}          # DRC dây tín hiệu ở route/finish/signoff
