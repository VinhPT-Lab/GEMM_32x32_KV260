# 06_route.tcl - route + tối ưu sau route (có tính crosstalk)
try_cmd {set_db route_design_with_timing_driven true}
try_cmd {set_db route_design_with_si_driven true}
# antenna: OL chèn diode khi route (GRT_ANT_ITERS) -> NanoRoute tự nhảy lớp và chèn diode
try_cmd {set_db route_design_antenna_diode_insertion true}
if {$ANTENNA_CELL ne ""} { try_cmd {set_db route_design_antenna_cell_name $ANTENNA_CELL} }
route_design

try_cmd {set_db extract_rc_engine post_route}
try_cmd {set_db delaycal_enable_si true}
opt_design -post_route -setup -hold
time_design -post_route -report_dir [file join $RUN rpt route_timing]
time_design -post_route -hold -report_dir [file join $RUN rpt route_timing_hold]
inv_metrics route
inv_checks route
