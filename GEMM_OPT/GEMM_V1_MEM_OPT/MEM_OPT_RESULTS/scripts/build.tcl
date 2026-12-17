# Run from a clean checkout with Vivado 2022.2, K26 and KV260 SOM 1.4 installed.
set here [file dirname [file normalize [info script]]]
set dst [file dirname $here]
set root [file dirname $dst]
set work [file join $root build vivado_[clock seconds]]
set rpt [file join $dst reports]
set part xck26-sfvc784-2LV-c
set board xilinx.com:kv260_som:part0:1.4
set_param general.maxThreads 8
if {![string match "2022.2*" [version -short]]} {error "BD requires Vivado 2022.2"}
if {![llength [get_board_parts -quiet $board]]} {error "Missing $board"}
if {![file exists [file join $dst logs verified.sha256]]} {error "Run compare.py first"}
set fd [open [file join $dst logs verified.sha256] r]
while {[gets $fd line] >= 0} {
    lassign $line digest rel
    if {[string tolower [exec python -c {import hashlib,sys; print(hashlib.sha256(open(sys.argv[1],'rb').read()).hexdigest())} [file join $root $rel]]] ne $digest} {error "Reverify $rel"}
}
close $fd
file mkdir $work $rpt
set ipdir [file join $work repo GEMM_DSP_IP]
create_project package_gemm [file join $work package] -part $part
set_property target_language Verilog [current_project]
add_files [concat [glob $root/rtl/*.v] [glob $root/axi_ip/*.v]]
# No XCI in source distribution. Reproduce the documented signed 8x8, latency 1.
create_ip -name mult_gen -vendor xilinx.com -library ip -version 12.0 -module_name mult_IP
set mul [get_ips mult_IP]
set_property -dict [list CONFIG.PortAType Signed CONFIG.PortBType Signed CONFIG.PortAWidth 8 CONFIG.PortBWidth 8 CONFIG.Multiplier_Construction Use_Mults CONFIG.PipeStages 1] $mul
report_property -file $rpt/mult_config.rpt $mul
if {[get_property CONFIG.PipeStages $mul] != 1} {error "Unexpected latency"}
generate_target all $mul
set_property top GEMM_top [current_fileset]
update_compile_order -fileset sources_1
ipx::package_project -root_dir $ipdir -vendor xilinx.com -library user -taxonomy /UserIP -import_files
set core [ipx::current_core]
set_property name GEMM_DSP_IP $core
set_property version 1.0 $core
foreach {bus kind} {feature_axis axis weight_axis axis result_axis axis S_AXI aximm} {
    set intf [ipx::get_bus_interfaces -quiet $bus -of_objects $core]
    if {![llength $intf]} {
        ipx::infer_bus_interface $bus xilinx.com:interface:${kind}_rtl:1.0 $core
    }
    if {![llength [ipx::get_bus_interfaces -quiet $bus -of_objects $core]]} {error "Missing $bus"}
}
foreach {port kind} {S_AXI_ACLK clock S_AXI_ARESETN reset} {
    if {![llength [ipx::get_bus_interfaces -quiet $port -of_objects $core]]} {
        ipx::infer_bus_interface $port xilinx.com:signal:${kind}_rtl:1.0 $core
    }
}
foreach bus {feature_axis weight_axis result_axis S_AXI} {
    ipx::associate_bus_interfaces -busif $bus -clock S_AXI_ACLK $core
}
set mm [ipx::get_memory_maps -quiet S_AXI -of_objects $core]
if {![llength $mm]} {set mm [ipx::add_memory_map S_AXI $core]}
set_property slave_memory_map_ref S_AXI [ipx::get_bus_interfaces S_AXI -of_objects $core]
set blk [ipx::get_address_blocks -quiet -of_objects $mm]
if {![llength $blk]} {set blk [ipx::add_address_block reg0 $mm]}
set_property name reg0 $blk
set_property range 4096 $blk
set_property width 32 $blk
foreach p {P_FEATURE_BUFFER_DEPTH P_WEIGHT_BUFFER_DEPTH P_OUTPUT_BUFFER_DEPTH} {
    if {[get_property value [ipx::get_user_parameters $p -of_objects $core]] != 512} {error "Bad $p"}
}
ipx::create_xgui_files $core
ipx::update_checksums $core
ipx::check_integrity $core
ipx::save_core $core
close_project
create_project GEMM_V1_MEM_OPT [file join $work system] -part $part
set_property board_part $board [current_project]
set_property target_language Verilog [current_project]
set_property ip_repo_paths [list [file dirname $ipdir]] [current_project]
update_ip_catalog
source [file join $root vivado block_design GEMM_DSP_BD.tcl]
set accel [get_bd_cells GEMM_DSP_IP_0]
foreach p {P_FEATURE_BUFFER_DEPTH P_WEIGHT_BUFFER_DEPTH P_OUTPUT_BUFFER_DEPTH} {
    if {[get_property CONFIG.$p $accel] != 512} {error "Stale depth $p"}
}
validate_bd_design
save_bd_design
set bd [get_files */GEMM_DSP_BD.bd]
generate_target all $bd
add_files -norecurse [make_wrapper -files $bd -top]
set_property top GEMM_DSP_BD_wrapper [current_fileset]
update_compile_order -fileset sources_1
report_ip_status -file $rpt/ip_status.rpt
if {[llength [get_ips -quiet -filter {IS_LOCKED == 1}]]} {error "Locked IP"}
create_ip_run $bd
set hook [file join $here threads.tcl]
foreach r [get_runs -filter {IS_SYNTHESIS == 1}] {
    set_property STEPS.SYNTH_DESIGN.TCL.PRE $hook $r
}
set_property STEPS.INIT_DESIGN.TCL.PRE $hook [get_runs impl_1]
proc check_run {run} {
    global dst
    wait_on_run $run
    set log [file join [get_property DIRECTORY [get_runs $run]] runme.log]
    file copy -force $log [file join $dst logs $run.log]
    set f [open $log r]
    set msg [read $f]
    close $f
    if {![string match "*Complete*" [get_property STATUS [get_runs $run]]] || ![regexp -line {^GEMM_THREADS=8\s*$} $msg]} {error "Check $run log"}
}
set ooc [get_runs -filter {IS_SYNTHESIS == 1 && NAME != synth_1}]
set gemm [get_runs -quiet *GEMM_DSP_IP_0*_synth_1]
if {[llength $gemm]!=1} {error "Expected one GEMM OOC run"}
launch_runs $ooc -jobs 1
foreach r $ooc {check_run $r}
open_run $gemm
report_utilization -hierarchical -file $rpt/utilization_ip_hier.rpt
report_utilization -file $rpt/utilization_ip_synth.rpt
report_ram_utilization -file $rpt/memory_ip.rpt
close_design
launch_runs synth_1 -jobs 1
check_run synth_1
launch_runs impl_1 -to_step route_design -jobs 1
check_run impl_1
open_run impl_1
report_utilization -file $rpt/utilization_implemented.rpt
report_utilization -hierarchical -file $rpt/utilization_hierarchical.rpt
report_timing_summary -delay_type min_max -report_unconstrained -check_timing_verbose -file $rpt/timing_summary.rpt
report_power -file $rpt/power.rpt
report_methodology -file $rpt/methodology.rpt
report_route_status -file $rpt/route_status.rpt
report_drc -file $rpt/drc.rpt
write_checkpoint -force $work/routed.dcp
if {[llength [get_drc_violations -quiet -filter {SEVERITY == Error || SEVERITY == "Critical Warning"}]]} {error "DRC failed"}
foreach delay {min max} {
    set path [get_timing_paths -delay_type $delay -max_paths 1]
    if {![llength $path] || [get_property SLACK $path]<0} {error "Timing failed ($delay)"}
}
if {[llength [get_nets -hier -quiet -filter {ROUTE_STATUS == UNROUTED || ROUTE_STATUS == PARTIAL}]]} {error "Incomplete routing"}
close_design
launch_runs impl_1 -to_step write_bitstream -jobs 1
wait_on_run impl_1
if {![string match "*write_bitstream Complete*" [get_property STATUS [get_runs impl_1]]]} {error "Bitstream failed"}
set run_dir [get_property DIRECTORY [get_runs impl_1]]
file copy -force $run_dir/runme.log $dst/logs/impl_bitstream.log
file copy -force $run_dir/GEMM_DSP_BD_wrapper.bit $dst/GEMM_V1_MEM_OPT.bit
open_run impl_1
write_hw_platform -fixed -include_bit -force -file $dst/GEMM_V1_MEM_OPT.xsa
