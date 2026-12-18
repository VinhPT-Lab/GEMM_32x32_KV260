# decap_plan_template.tcl - mẫu cho thí nghiệm decapir (giai đoạn 2)
# Chép thành runs/decapir/rpt/decap_plan.tcl sau khi đã có bản đồ IR của base
# (scripts/voltus/ir.tcl). Ý tưởng: chỉ đặt decap ở vùng sụt áp cao, chỗ còn lại để
# 07_finish.tcl lấp bằng filler thường.
#
# Mỗi vùng: {x1 y1 x2 y2} (um) lấy từ bản đồ IR. Đổi lệnh cho khớp version server
# (đối chiếu lab Voltus/Innovus của khoá học).
set hotspots {
    {0 0 10 10}
}
foreach box $hotspots {
    try_cmd {add_fillers -base_cells $DECAP_CELLS -area $box -prefix DECAP_IR}
}
