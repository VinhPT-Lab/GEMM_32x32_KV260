# GEMM32 ping-pong V2.2 -> KV260 bitstream. Run:
#   vivado -mode batch -source vivado/build.tcl
# Work files go to GEMM_BUILD (default C:/gemm32_build): short path, outside OneDrive.
# Final files and reports go to results/.
if {![string match "2022.2*" [version -short]]} {error "Use Vivado 2022.2"}
set here [file dirname [file normalize [info script]]]
set root [file dirname $here]
set base [expr {[info exists ::env(GEMM_BUILD)] ? $::env(GEMM_BUILD) : "C:/gemm32_build"}]
set work [file join $base [clock seconds]]
set out  [file join $root results]
file mkdir $work $out
puts "STEP 1/6 project in $work"
create_project kv260 $work/p -part xck26-sfvc784-2LV-c
set_property board_part xilinx.com:kv260_som:part0:1.4 [current_project]
set_property target_language Verilog [current_project]

puts "STEP 2/6 register IP (copy, the packaged original stays untouched)"
file copy [file join $root ip] $work/ip
ipx::open_core $work/ip/component.xml
set_property core_revision 2 [ipx::current_core]
ipx::update_checksums [ipx::current_core]
ipx::save_core [ipx::current_core]
ipx::unload_core [ipx::current_core]
set_property ip_repo_paths [list $work/ip] [current_project]
update_ip_catalog

puts "STEP 3/6 block design (PS + 3 DMA + GEMM)"
import_files -norecurse [file join $here GEMM_DSP_BD.bd]
set bd [get_files GEMM_DSP_BD.bd]
open_bd_design $bd
if {[llength [get_ips -quiet -filter {IS_LOCKED == 1}]]} {upgrade_ip [get_ips -filter {IS_LOCKED == 1}]}
validate_bd_design
save_bd_design
generate_target all $bd
add_files -norecurse [make_wrapper -files $bd -top]
set_property top GEMM_DSP_BD_wrapper [current_fileset]
update_compile_order -fileset sources_1

puts "STEP 4/6 synthesis, place, route, bitstream"
launch_runs impl_1 -to_step write_bitstream -jobs 4
wait_on_run impl_1
if {[get_property PROGRESS [get_runs impl_1]] ne "100%"} {error "Implementation failed, see $work/p/kv260.runs/impl_1/runme.log"}

puts "STEP 5/6 reports"
open_run impl_1
report_utilization -file $out/utilization.rpt
report_utilization -hierarchical -file $out/utilization_hierarchical.rpt
report_timing_summary -file $out/timing_summary.rpt
report_power -file $out/power.rpt
report_drc -file $out/drc.rpt
report_route_status -file $out/route_status.rpt
set wns [get_property SLACK [get_timing_paths -setup -max_paths 1]]
set whs [get_property SLACK [get_timing_paths -hold -max_paths 1]]
if {$wns < 0 || $whs < 0} {error "Timing not met: WNS=$wns WHS=$whs. Bitstream not exported."}

puts "STEP 6/6 export"
file copy -force $work/p/kv260.runs/impl_1/GEMM_DSP_BD_wrapper.bit $out/GEMM_V2_2.bit
write_hw_platform -fixed -include_bit -force -file $out/GEMM_V2_2.xsa
cd $out
file copy -force [file join $here bitstream.bif] bitstream.bif
exec bootgen -image bitstream.bif -arch zynqmp -process_bitstream bin -w on
puts "BUILD OK WNS=$wns WHS=$whs -> $out/GEMM_V2_2.bit, .bit.bin, .xsa"
