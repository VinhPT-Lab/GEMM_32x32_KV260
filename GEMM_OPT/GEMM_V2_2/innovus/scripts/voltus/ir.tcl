# =============================================================================
# ir.tcl - GIAI ĐOẠN 2 (thí nghiệm decapir): phân tích IR trên layout base
# Đây là KHUNG: lệnh rail analysis khác nhau nhiều giữa các version Voltus/Innovus.
# Đối chiếu với bài lab Voltus của khoá học rồi sửa phần đánh dấu TODO.
# Chạy:  EXP=base innovus -stylus -no_gui -files scripts/voltus/ir.tcl
# Ra:    runs/base/rpt/ir/  (bản đồ sụt áp)  và gợi ý cho runs/decapir/rpt/decap_plan.tcl
# =============================================================================
source [file join [file dirname [info script]] .. common.tcl]
source [file join [file dirname [info script]] .. innovus metrics.tcl]
read_db [file join $RUN db 08_signoff.db]
set IR [file join $RUN rpt ir]
file mkdir $IR

load_activity
# TODO(lab Voltus): công suất theo activity, dạng dynamic để thấy chỗ sụt áp khi nhiều cell cùng lật
try_cmd {set_db power_method dynamic_vectorbased}
try_cmd {report_power -view [main_view] -out_dir $IR/power}

# TODO(lab Voltus): cấu hình rail analysis (thư viện lưới nguồn .cl, nguồn đặt ở ring)
try_cmd {set_rail_analysis_config -method dynamic -accuracy xd -analysis_view [main_view] \
          -power_grid_library {} -temperature [expr {[main_view] eq "v_tt" ? $TEMP_TT : $TEMP_SS}]}
try_cmd {set_power_data -format current -scale 1 [glob -nocomplain $IR/power/*.ptiavg]}
try_cmd {report_rail -type net -output_dir $IR $PWR_NET}
try_cmd {report_rail -type net -output_dir $IR $GND_NET}

puts "IR DONE: xem $IR. Chọn các vùng sụt áp cao nhất rồi viết runs/decapir/rpt/decap_plan.tcl"
puts "(mẫu ở user/decap_plan_template.tcl), sau đó chạy ./run_exp.sh decapir"
exit
