set_param general.maxThreads 2
create_project -force GEMM_final_DSP_V2_1 project -part xck26-sfvc784-2LV-c
add_files [glob ../rtl/*.v ../rtl/*.sv]
add_files -fileset constrs_1 ../clock.xdc
set_property top GEMM_top [current_fileset]
update_compile_order -fileset sources_1
synth_design -mode out_of_context -top GEMM_top -part xck26-sfvc784-2LV-c
report_utilization -file ../reports/utilization.rpt
report_utilization -hierarchical -file ../reports/hierarchy.rpt
report_timing_summary -file ../reports/timing.rpt
write_checkpoint -force gemm.dcp

