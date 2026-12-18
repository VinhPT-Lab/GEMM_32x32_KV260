# =============================================================================
# env_gpdk045.tcl - bản env cho GPDK045 (45 nm). Dùng: PDK=gpdk045 ./run_exp.sh base
# Mọi script Genus/Innovus đều source file này. Chỉ điền đường dẫn và tên cell;
# không chép nội dung file thư viện ra ngoài server.
# Ô nào để trống ("" hoặc {}) thì bước tương ứng tự bỏ qua và in WARNING_SKIP.
# =============================================================================

# ---- Thiết kế (không cần sửa) ----------------------------------------------
set DESIGN    ProcessingElementRow
set CLK_PORT  i_clk
set RST_PORT  i_rst_n            ;# V2.1: PE có reset bất đồng bộ (false path trong SDC)
set MACS_PER_CYCLE 32            ;# 32 PE, mỗi PE 1 MAC mỗi chu kỳ
set HDL_DEFINES [list MAC_MODEL=1]   ;# PE bằng Verilog thường thay cho DSP48E2

# ---- Ràng buộc: CHÉP TỪ FLOW OPENLANE CỦA row_v1 (gemm_common.tcl + mặc định OL 1.0.2) ----
# Chu kỳ 10 ns như CLOCK_PERIOD của row_v1. Lấy từ biến môi trường CLK_PERIOD nếu có.
# Chạy base một lần; muốn so năng lượng thì GIỮ NGUYÊN chu kỳ cho mọi thí nghiệm.
set CLK_PERIOD [expr {[info exists ::env(CLK_PERIOD)] ? $::env(CLK_PERIOD) : 10.0}]
set IO_DELAY_PCT 0.20            ;# OL: IO_PCT 0.2
set CLK_UNCERTAINTY_SETUP 0.25   ;# OL: SYNTH_CLOCK_UNCERTAINTY 0.25 ns
set CLK_UNCERTAINTY_HOLD  0.25
set CLK_UNCERTAINTY_HOLD_CTS 0.10 ;# sau CTS, giống bộ _am_hu trong báo cáo 2/12
set CLK_TRANSITION 0.15          ;# OL: SYNTH_CLOCK_TRANSITION 0.15 ns
set TIMING_DERATE 0.05           ;# OL: SYNTH_TIMING_DERATE 0.05 (early 0.95 / late 1.05)
set MAX_FANOUT 10                ;# OL: SYNTH_MAX_FANOUT 10
set OUTPUT_LOAD 0.033442         ;# pF, OL: SYNTH_CAP_LOAD 33.442 fF
set DRIVE_CELL INVX2             ;# OL: SYNTH_DRIVING_CELL inv_2 -> INVX2 của tsmc18
set DRIVE_PIN  Y                 ;# không có cell này thì SDC tự dùng INPUT_TRANSITION
set INPUT_TRANSITION 0.05        ;# ns

# ---- Máy -------------------------------------------------------------------
set CORES [expr {[info exists ::env(CORES)] ? $::env(CORES) : 4}]   ;# pd45_chip/config.sh đặt CORES

# ---- Thư viện cell chuẩn ---------------------------------------------------
# GPDK045 trên server (chỉ ĐỌC). Bộ này chỉ có LEF + 3 lib; QRC lấy từ bộ gpdk045_v_6_0 nếu có
#, không có GDS/CDL/deck DRC-LVS -> dừng ở mức route + timing + công suất.
set PDK [expr {[info exists ::env(PDK_DIR)] ? $::env(PDK_DIR) : "/data/loadtest-eda-design/INNOVUS/DESIGN/GPDK/LIBS/GPDK045"}]  ;# pd45_chip/config.sh đặt PDK_DIR
set LIB_SS [list $PDK/timing/slow.lib]
set LIB_TT [list $PDK/timing/typical.lib]       ;# có typical: công suất báo ở TT
set LIB_FF [list $PDK/timing/fast.lib]
set TEMP_SS 125
set TEMP_TT 25
set TEMP_FF -40

# Thư viện Vt khác (HVT/LVT) - chỉ dùng cho thí nghiệm "mvt". Không có thì để trống.
set LIB_SS_MVT [list ]
set LIB_TT_MVT [list ]
set LIB_FF_MVT [list ]

# LEF
set TECH_LEF  ""                          ;# gsclib045.lef đã gồm phần tech (kiểm lại bằng lệnh trong README)
set CELL_LEFS [list $PDK/gsclib045.lef]

# RC: ưu tiên QRC tech; không có thì dùng captable
# QRC lấy từ pd45_chip/config.sh (GPDK_KIT); trống thì Innovus dùng RC trong LEF
proc env_file {k} { if {[info exists ::env($k)] && [file exists $::env($k)]} { return $::env($k) }; return "" }
set QRC_MIN [env_file QRC_FF]
set QRC_TYP [env_file QRC_TT]
set QRC_MAX [env_file QRC_SS]
set CAPTABLE_MIN ""
set CAPTABLE_TYP ""
set CAPTABLE_MAX ""

# ---- Tên net/chân nguồn ----------------------------------------------------
set PWR_NET VDD
set GND_NET VSS
set PWR_PIN VDD        ;# tên chân nguồn trên cell
set GND_PIN VSS

# ---- Tên cell đặc biệt (xem trong .lib) -------------------------------------
set FILLER_CELLS [list ]    ;# ĐIỀN sau khi xem tên MACRO FILL* trong gsclib045.lef
set DECAP_CELLS  [list ]    ;# ĐIỀN nếu có DECAP*
set ANTENNA_CELL ""         ;# cell diode antenna (tên MACRO trong stdcells.lef), vd ANTENNA
set TIE_CELLS    [list TIEHI TIELO]
set ICG_CELL     ""         ;# ĐIỀN nếu có TLATNTSCA* (cell clock gating tích hợp)
set CTS_BUF_CELLS [list CLKBUFX2 CLKBUFX3 CLKBUFX4 CLKBUFX8 CLKBUFX12 CLKBUFX16 CLKBUFX20]
set CTS_INV_CELLS [list CLKINVX1 CLKINVX2 CLKINVX3 CLKINVX4 CLKINVX8 CLKINVX12 CLKINVX16 CLKINVX20]
set WELLTAP_CELL ""         ;# nếu thư viện cần well tap
set WELLTAP_PITCH 0         ;# um
set ENDCAP_CELL ""          ;# nếu thư viện cần endcap
set DONT_USE [list ]        ;# cell không cho dùng, vd các cell rất yếu hoặc rất to

# ---- Floorplan và lưới nguồn: CHÉP TỪ row_v1 -------------------------------
# row_v1 là macro dài và dẹt (cao 133,28 um, rộng khoảng 3 510 um): giữ đúng tỉ lệ đó.
set ASPECT 0.038            ;# cao/rộng core
set UTIL_BASE 0.55          ;# mật độ core (gen_openlane_files.py: util 0.55)
set PLACE_DENSITY 0.60      ;# OL: PL_TARGET_DENSITY 0.60
set CORE_MARGIN 3.0         ;# um, không có ring nên chỉ cần lề nhỏ
set PIN_LAYER_H Metal3      ;# OL: FP_IO_HLAYER met3 (cạnh trái)
set PIN_LAYER_V Metal2      ;# OL: FP_IO_VLAYER met2 (cạnh trên/dưới)
# OL: FP_PDN_CORE_RING 0 -> không có ring (macro nằm trong mảng)
set RING_LAYER_H ""
set RING_LAYER_V ""
set RING_WIDTH   1.0
set RING_SPACING 0.5
set RING_OFFSET  0.5
# OL: sọc met4 dọc, FP_PDN_VWIDTH 1.6 / VSPACING 1.7 / VPITCH 153.6 / VOFFSET 16.32
set STRIPE_LAYER Metal4
set STRIPE_WIDTH 1.6
set STRIPE_SPACING 1.7
set STRIPE_PITCH 153.6
set STRIPE_OFFSET 16.32
set ROUTE_TOP_LAYER Metal4  ;# OL: RT_MAX_LAYER met4 (lớp trên để dành cho mảng)
set ROUTE_BOTTOM_LAYER ""

# ---- CTS và sửa timing: CHÉP TỪ mặc định OL 1.0.2 -------------------------
set CTS_TARGET_SKEW 0.20    ;# ns, OL: CTS_TARGET_SKEW 200 ps
set SETUP_MARGIN 0.05       ;# ns, OL: PL_RESIZER_SETUP_SLACK_MARGIN
set HOLD_MARGIN  0.10       ;# ns, OL: PL_RESIZER_HOLD_SLACK_MARGIN

# ---- Finishing ----------------------------------------------------------------
set FILL_LAYERS [list ]     ;# lớp chèn metal fill; trống = để add_metal_fill dùng mặc định
set WIDEN_FACTOR 1.2        ;# làm to dây 1,2 lần (giống lab 10)
set WIDEN_MIN_SLACK 0.010   ;# ns, chỉ làm to net còn dư >= 10 ps

# ---- Xuất GDS (không bắt buộc) ----------------------------------------------
set GDS_MAP   ""            ;# layer map cho write_stream
set STD_GDS   [list ]       ;# GDS cell chuẩn để merge

# ---- File activity (do sim/run_sim.sh tạo) -------------------------------------
# Dùng để BÁO công suất ở MỌI thí nghiệm (cùng một file, so mới công bằng).
# Thí nghiệm "act" dùng thêm file này để TỐI ƯU công suất.
set ACT_VCD   "$ROOT/sim/out/pe_row.vcd"
set ACT_SAIF  "$ROOT/sim/out/pe_row.saif"   ;# có nếu mô phỏng bằng xrun
set ACT_SCOPE "tb/dut"

# ---- pd45_chip: tên cell lấy tự động từ LEF (abstract/gen.py) khi các ô trên còn trống ----
if {[info exists ::env(TECH_TCL)] && [file exists $::env(TECH_TCL)]} {
    source $::env(TECH_TCL)
    if {[llength $FILLER_CELLS] == 0} { set FILLER_CELLS $CELLS(filler) }
    if {[llength $DECAP_CELLS] == 0}  { set DECAP_CELLS  $CELLS(decap) }
    if {$ANTENNA_CELL eq ""}          { set ANTENNA_CELL $CELLS(antenna) }
    if {$ICG_CELL eq ""}              { set ICG_CELL     $CELLS(icg) }
    # cell clock đúng tên có trong LEF (danh sách gõ tay ở trên có thể lệch thư viện)
    if {[llength $CELLS(clkbuf)]}     { set CTS_BUF_CELLS $CELLS(clkbuf) }
    if {[llength $CELLS(clkinv)]}     { set CTS_INV_CELLS $CELLS(clkinv) }
}
