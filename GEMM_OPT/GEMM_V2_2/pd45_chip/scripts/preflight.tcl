# preflight.tcl - chạy trong Innovus (vài giây): flow có dùng lệnh nào mà bản này không có không?
#   lệnh MUST thiếu  -> không in PREFLIGHT_OK, run_chip.sh dừng trước khi tốn giờ chạy
#   lệnh khác thiếu  -> chỉ cảnh báo (flow có cách thay hoặc bỏ qua bằng try_cmd)
set must {read_mmmc read_physical read_netlist init_design create_floorplan add_rings add_stripes
          route_special connect_global_net place_opt_design ccopt_design opt_design route_design
          add_fillers time_design report_timing write_db read_db write_netlist get_db set_db}
set nice {edit_pin place_inst create_inst add_io_fillers create_place_halo create_place_blockage cut_rows
          add_tieoffs route_eco delete_fillers check_drc check_process_antenna check_connectivity
          write_lef_abstract write_timing_model write_sdf write_def eval_legacy set_multi_cpu_usage
          report_clock_trees report_skew_groups report_power report_area check_floorplan delete_markers
          create_route_rule set_route_attributes report_constraint}
proc have {c} {
    if {[llength [info commands $c]]} { return 1 }
    return [expr {![catch {help $c}]}]
}
set bad 0
foreach c $must { if {![have $c]} { puts "PREFLIGHT_MISSING_MUST $c"; incr bad } }
foreach c $nice { if {![have $c]} { puts "PREFLIGHT_MISSING $c" } }
# cách viết tham số của các lệnh hay đổi theo version: in ra để đối chiếu khi có WARNING_TRY
foreach c {edit_pin place_inst create_inst add_io_fillers write_lef_abstract write_timing_model cut_rows
           create_route_rule set_route_attributes report_constraint create_rc_corner} {
    puts "---- help $c"; catch {help $c}
}
# QRC: có GPDK_KIT thì 3 file phải có thật; trống thì RC trong LEF
foreach c {SS TT FF} {
    set q [expr {[info exists ::env(QRC_$c)] ? $::env(QRC_$c) : ""}]
    puts "PREFLIGHT qrc_$c=[expr {$q eq "" ? "none (RC trong LEF)" : ([file exists $q] ? $q : "MISSING $q")}]"
}
set v ?; catch {set v [get_db program_version]}
puts "PREFLIGHT version=$v missing_must=$bad"
if {$bad == 0} { puts "PREFLIGHT_OK" }
exit
