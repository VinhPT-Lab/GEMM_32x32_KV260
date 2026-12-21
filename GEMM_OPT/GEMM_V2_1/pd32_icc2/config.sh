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
if [ "$CHIP" = 1 ]; then
    [ -n "$EDK_IO" ] || EDK_IO=$(pick "$HOME" 'PDK_SYNOPSYS/*/*/SAED32_EDK/lib/io_std' '*/*/*/SAED32_EDK/lib/io_std')
    if [ -z "$EDK_IO" ]; then
        EDK_IO=$(find "$HOME" -maxdepth 9 -type f -name saed32_io_wb_all.lef -not -path "*/Trash/*" 2>/dev/null | head -1)
        EDK_IO=${EDK_IO:+$(dirname "$(dirname "$EDK_IO")")}
    fi
    # thư viện pad chỉ có góc lõi 0,95 V (ss) / 1,16 V (ff): lõi chạy theo (bản lõi riêng dùng 0,75 / 0,95 V)
    export V_SS=${V_SS:-0.95} V_FF=${V_FF:-1.16}
fi
export EDK_IO
export PAD_LEF=${PAD_LEF:-$(pick "$EDK_IO/lef" saed32_io_wb_all.lef)}
export PAD_DB=${PAD_DB:-$(for c in ss0p95v125c_2p25v ss0p95vn40c_2p25v ff1p16v125c_2p75v ff1p16vn40c_2p75v; do pick "$EDK_IO" "db_nldm/saed32io_wb_$c.db" "db_ccs/saed32io_wb_$c.db"; done | tr '\n' ' ')}
export LM_SHELL=${LM_SHELL:-icc2_lm_shell}   # tạo NDM pad (bước padlib)

# tổng hợp: dc (Design Compiler) hoặc fc (Fusion Compiler; dùng khi DC báo DCSH-1 "not enabled" như máy trường)
export SYN=${SYN:-dc}
# PnR: icc2_shell; không có license ICC2 thì PNR_SHELL=fc_shell (Fusion Compiler chạy được cùng script)
export PNR_SHELL=${PNR_SHELL:-icc2_shell}
export CLK_PERIOD=${CLK_PERIOD:-10.0}     # ns, giống bản 45nm và FPGA
export CORES=${CORES:-8}
export CORE_UTIL=${CORE_UTIL:-0.70}       # ICC2 tính cả macro: 0.70 -> lõi ~5,2 mm², cell chuẩn dày ~45% (tools/est_area.py); nghẽn thì hạ 0.65
export MAX_LAYER=${MAX_LAYER:-M8}         # lớp đi dây tín hiệu cao nhất (M9 để nguồn)
# góc tt: NDM SRAM của lab chỉ có góc ss/ff (đã đọc trong saed32_sram_lp.ndm), không có tt -> mặc định tắt.
# NDM của trường có tt (vd tt0p85v25c cả cell chuẩn lẫn SRAM) thì đặt V_TT=0.85 để có báo cáo tt
export V_TT=${V_TT:-none}
# góc ICC2: ss125 ssm40 (setup), ffm40 ff125 (hold), đều có trong NDM SRAM. Muốn chạy nhanh hơn: CORNERS="ss125 ffm40"
export CORNERS=${CORNERS:-"ss125 ssm40 ffm40 ff125"}
export OPT_POWER=${OPT_POWER:-1}           # 1: CCD + tối ưu công suất/diện tích ở place/cts/route; 0: tắt phần công suất
export ECO_ROUNDS=${ECO_ROUNDS:-3}        # vòng ECO tối đa sau route
export NDR_WEIGHT=${NDR_WEIGHT:-1}        # 1: dây weight đi lớp trên, rộng + giãn x2 (như bản 45nm); 0: tắt nếu nghẽn
