# 08_signoff.tcl - kiểm cuối và xuất file
#   timing có crosstalk + OCV/CPPR ở mọi view, công suất theo activity, DRC/antenna,
#   netlist + SDF (cho GLS có SDF) + DEF (+ GDS nếu có layer map)
# row cứng: tới đây mới bật TT (chip cần lib TT của row để báo công suất)
if {$K(MACRO)} {
    set_views {v_ss v_tt} {v_ff v_tt}
    set TT_ON 1
}
try_cmd {set_db delaycal_enable_si true}
try_cmd {set_db timing_analysis_type ocv}
try_cmd {set_db timing_analysis_cppr both}
if {![try_cmd {time_design -sign_off -report_dir [file join $RUN rpt signoff_timing]}]} {
    time_design -post_route -report_dir [file join $RUN rpt signoff_timing]
}
try_cmd {time_design -post_route -hold -report_dir [file join $RUN rpt signoff_timing_hold]}

set R [file join $RUN rpt]
foreach v {v_ss v_tt} { try_cmd {report_timing -view $v -late  -max_paths 10 > $R/signoff_setup_$v.rpt} }
foreach v {v_ff v_tt} { try_cmd {report_timing -view $v -early -max_paths 10 > $R/signoff_hold_$v.rpt} }
try_cmd {report_area -out_file $R/signoff_area.rpt}
try_cmd {report_clock_trees -summary -out_file $R/signoff_cts.rpt}

set O [file join $RUN out]
write_netlist [file join $O pe_row_final.v]
try_cmd {write_netlist -include_pg_ports [file join $O pe_row_final_pg.v]}
try_cmd {write_sdf -view [main_view] [file join $O pe_row_[main_view].sdf]}
try_cmd {write_def [file join $O pe_row_final.def]}
if {$GDS_MAP ne ""} {
    try_cmd {write_stream [file join $O pe_row.gds] -map_file $GDS_MAP -merge $STD_GDS -unit 1000}
} else { skip "GDS_MAP trống: không xuất GDS" }

if {$K(MACRO)} {
    # đầu vào của chip: LEF abstract (chân nguồn = sọc Metal4) + mô hình timing 3 góc
    set lef [file join $O ProcessingElementRow.lef]
    first_ok \
        {write_lef_abstract -5.8 -top_layer $ROUTE_TOP_LAYER -stripe_pins -pg_pin_layers [list $STRIPE_LAYER] $lef} \
        {write_lef_abstract -5.8 -stripe_pins $lef} \
        {write_lef_abstract $lef}
    foreach v {v_ss v_tt v_ff} {
        set lib [file join $O ProcessingElementRow_[string range $v 2 end].lib]
        first_ok {write_timing_model -view $v $lib} {eval_legacy "do_extract_model -view $v $lib"}
    }
}
inv_metrics signoff
inv_checks signoff
