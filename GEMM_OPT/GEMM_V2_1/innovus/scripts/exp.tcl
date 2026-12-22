# =============================================================================
# exp.tcl - các thí nghiệm. Mỗi thí nghiệm bật ĐÚNG MỘT kỹ thuật so với base
# (trừ combo). Chọn bằng biến môi trường EXP.
#
#   base    CHÉP FLOW OPENLANE CỦA row_v1: cùng ràng buộc, mật độ, tỉ lệ khung,
#           lưới nguồn, lớp route, skew CTS, margin sửa timing; CTS thuần,
#           không clock gating, lấp chỗ trống như OL (xem bảng trong README)
#   cg      + clock gating tự động trong Genus
#   mbff    + flop nhiều bit (nếu thư viện có)
#   mvt     + nhiều ngưỡng Vt (cần LIB_*_MVT trong env.tcl)
#   cts     + CCOpt đầy đủ: useful skew, cây clock tiết kiệm công suất
#   act     + tối ưu công suất theo activity (Genus + Innovus đọc VCD/SAIF)
#   dens    + mật độ core 70 % (base 55 %)
#   decapir + decap chỉ đặt theo IR động (giai đoạn 2, cần scripts/voltus)
#   combo   cg + mbff + mvt + cts + act
# =============================================================================
set EXP [expr {[info exists ::env(EXP)] ? $::env(EXP) : "base"}]

proc try_area_levers {} { set ::AREA_LEVERS 1 }
set AREA_LEVERS 0
array set K {
    CG    0
    MBFF  0
    MVT   0
    CCOPT 0
    ACT   0
    DECAP fill
    MACRO 0
}
set K(UTIL) $UTIL_BASE

switch -- $EXP {
    base    { }
    cg      { set K(CG) 1 }
    mbff    { set K(MBFF) 1 }
    mvt     { set K(MVT) 1 }
    cts     { set K(CCOPT) 1 }
    act     { set K(ACT) 1 }
    dens    { set K(UTIL) 0.70 }
    decapir { set K(DECAP) ir }
    combo   { set K(CG) 1; set K(MBFF) 1; set K(MVT) 1; set K(CCOPT) 1; set K(ACT) 1 }
    macro45 - macro55 - macro65 - macro75 - macro80 - macro82 - macro85 - macro88 - macro90 - macro93 {
        # row cứng cho chip pd45_chip: như area nhưng chân/nguồn/khung theo hợp đồng của chip
        set K(CG) 1; set K(MACRO) 1
        set K(UTIL) [expr {[string range $EXP 5 end] / 100.0}]
        set PLACE_DENSITY [expr {min(0.95, $K(UTIL) + 0.05)}]
        try_area_levers
    }
    area75 - area80 - area85 - area90 {
        # ép diện tích: clock gating (-2,6% core) + mật độ cao; không bật act/cts vì không giảm diện tích ở 45 nm
        set K(CG) 1
        set K(UTIL) [expr {[string range $EXP 4 end] / 100.0}]
        set PLACE_DENSITY [expr {min(0.95, $K(UTIL) + 0.05)}]
        try_area_levers
    }
    default { puts "ERROR: EXP '$EXP' không có trong exp.tcl"; exit 1 }
}
puts "EXP=$EXP  [array get K]"
