# 04_place.tcl - đặt cell + tối ưu trước CTS
try_cmd {set_db place_global_timing_driven true}
try_cmd {set_db place_global_cong_effort auto}
try_cmd {set_db place_global_max_density $PLACE_DENSITY}   ;# OL: PL_TARGET_DENSITY
if {$AREA_LEVERS} {
    try_cmd {set_db place_global_cong_effort high}
    try_cmd {set_db opt_area_recovery true}
    try_cmd {set_db opt_post_route_area_reclaim hold_and_setup_aware}
}
place_opt_design
try_cmd {add_tieoffs}
time_design -pre_cts -report_dir [file join $RUN rpt place_timing]
inv_metrics place
