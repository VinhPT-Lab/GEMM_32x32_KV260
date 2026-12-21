# preflight_icc2.tcl - icc2_shell, vài phút: license, lệnh, NDM, TLU+ có dùng được không, trước khi chạy hàng giờ.
#   lỗi MUST -> không in PREFLIGHT_OK, run_icc2.sh dừng.   lỗi khác -> chỉ cảnh báo.
source [file join [file dirname [info script]] common.tcl]
set must {create_lib read_verilog link_block read_parasitic_tech create_mode create_corner create_scenario
          set_scenario_status initialize_floorplan create_keepout_margin create_placement create_pg_ring_pattern
          create_pg_mesh_pattern create_pg_macro_conn_pattern create_pg_std_cell_conn_pattern set_pg_strategy
          set_pg_strategy_via_rule compile_pg check_pg_connectivity place_opt clock_opt route_auto route_opt check_routes
          create_stdcell_fillers check_lvs write_verilog write_sdc save_block open_block open_lib get_timing_paths}
set nice {create_routing_rule set_routing_rule report_constraints write_sdf write_def write_parasitics write_gds
          route_detail update_timing report_pvt remove_stdcell_fillers_with_violation check_legality report_clock_qor}
proc have {c} { expr {[llength [info commands $c]] || ![catch {help $c}]} }
set bad 0
foreach c $must { if {![have $c]} { puts "PREFLIGHT_MISSING_MUST $c"; incr bad } }
foreach c $nice { if {![have $c]} { puts "PREFLIGHT_MISSING $c" } }

# NDM: mở được, có đủ cell flow cần
set L [file join $RUN preflight.nlib]
file delete -force $L
set refs [concat $::env(NDM_STD) $::env(NDM_SRAM)]
if {[catch {
    if {[env_or TECH_TF ""] ne ""} { create_lib $L -technology $::env(TECH_TF) -ref_libs $refs
    } else { create_lib $L -use_technology_lib [lindex $::env(NDM_STD) 0] -ref_libs $refs }
} e]} { puts "PREFLIGHT_FAIL create_lib: $e"; incr bad }
foreach r $refs { try_cmd [list open_lib $r] }
foreach {pat need} {SRAMLP1RW64x32 1 SRAMLP2RW128x16 1 SHFILL* 1 TIE* 1 NBUFFX8_RVT 0 DCAP* 0} {
    set n [sizeof_collection [get_lib_cells -quiet */$pat]]
    if {$n} { puts "PREFLIGHT cell $pat: $n" } elseif {$need} { puts "PREFLIGHT_FAIL không có cell $pat trong NDM"; incr bad } else { puts "PREFLIGHT_WARN không có cell $pat" }
}
if {[env_or ANT_CELL ""] ne "" && [env_or ANT_RULES ""] ne "" && ![sizeof_collection [get_lib_cells -quiet */$::env(ANT_CELL)]]} {
    puts "PREFLIGHT_WARN không có cell $::env(ANT_CELL): router sửa antenna bằng đổi lớp, không chèn diode"
}
# TLU+ đọc được với file map (lỗi ở đây thường là tên lớp trong map lệch .tf)
try_cmd {create_block preflight_blk}
foreach {k nm} {TLU_MAX Cmax TLU_MIN Cmin TLU_NOM Cnom} {
    if {[env_or $k ""] eq ""} { if {$k ne "TLU_NOM"} { puts "PREFLIGHT_FAIL $k trống"; incr bad }; continue }
    if {[catch {read_parasitic_tech -tlup $::env($k) -layermap $::env(TLU_MAP) -name $nm} e]} {
        puts "PREFLIGHT_FAIL $k: $e"; incr bad
    } else { puts "PREFLIGHT tlu $k ok" }
}
if {[env_or ANT_RULES ""] ne ""} {
    if {[catch {source $::env(ANT_RULES)} e]} { puts "PREFLIGHT_WARN ANT_RULES nạp lỗi: $e (route vẫn chạy, không kiểm antenna)" } else { puts "PREFLIGHT antenna rules ok" }
}
try_cmd {close_lib -all}
file delete -force $L
puts "PREFLIGHT missing_must=$bad"
if {$bad == 0} { puts "PREFLIGHT_OK" }
exit
