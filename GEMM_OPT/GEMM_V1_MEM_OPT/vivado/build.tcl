# Recreate the board project with the captured IP in an isolated directory.
if {![string match "2022.2*" [version -short]]} {error "Use Vivado 2022.2"}
set here [file dirname [file normalize [info script]]]
set root [file dirname $here]
set work [file join $root build board_[clock seconds]]
create_project kv260 $work -part xck26-sfvc784-2LV-c
set_property board_part xilinx.com:kv260_som:part0:1.4 [current_project]
set_property target_language Verilog [current_project]
set_property ip_repo_paths [list [file join $root ip]] [current_project]
update_ip_catalog
import_files -norecurse [file join $here GEMM_DSP_BD.bd]
set bd [get_files GEMM_DSP_BD.bd]
open_bd_design $bd
validate_bd_design
generate_target all $bd
add_files -norecurse [make_wrapper -files $bd -top]
set_property top GEMM_DSP_BD_wrapper [current_fileset]
update_compile_order -fileset sources_1
launch_runs impl_1 -to_step write_bitstream -jobs 4
wait_on_run impl_1
if {[get_property PROGRESS [get_runs impl_1]] ne "100%"} {error "Check implementation log"}
open_run impl_1
write_hw_platform -fixed -include_bit -file [file join $work kv260.xsa]
