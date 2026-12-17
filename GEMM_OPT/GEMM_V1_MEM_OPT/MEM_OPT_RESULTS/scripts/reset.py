"""Inject a second reset after accepting one beat on both inputs. Then run two full jobs."""
from pathlib import Path
import os,subprocess
from concurrent.futures import ThreadPoolExecutor
os.chdir(Path(__file__).resolve().parents[2])
s=Path('build/bench.sv').read_text()
s=s.replace('    run_one_job(0);',"""
    current_job=0;
    write_and_check_config(0);
    @(negedge clk);
    main_stream_active=1;
    feature_axis_tvalid=1; weight_axis_tvalid=1;
    feature_axis_tdata={32{8'h5a}}; weight_axis_tdata={32{8'ha5}};
    do @(posedge clk); while (!(feature_axis_tready && weight_axis_tready));
    @(negedge clk);
    feature_axis_tvalid=0; weight_axis_tvalid=0;
    main_stream_active=0;
    rst_n=0;
    repeat (4) @(negedge clk);
    if (dut.r_job_busy!==0 || result_axis_tvalid!==0 ||
        dut.u_gemm_accelerator.u_input_buffer.r_weight_write_count!==0 ||
        dut.u_gemm_accelerator.u_input_buffer.r_feature_write_count!==0)
        $fatal(1,"incomplete reset");
    $display("RESET_DURING_LOAD_OK");
    rst_n=1;
    repeat (8) @(posedge clk);
    run_one_job(0);""")
s=s.replace('endmodule',"""
always @(negedge rst_n) begin first_in=-1; hits=0; end
reg [9:0] reads=0;
always @(posedge clk) if(rst_n) begin
 if (`IN.w_feature_read_addr==0) reads[0]=1;
 if (`IN.w_feature_read_addr==511) reads[1]=1;
 if (`IN.r_weight_read_addr==0) reads[2]=1;
 if (`IN.r_weight_read_addr==511) reads[3]=1;
 if (`OUT.w_output_mem_read_addr==0) reads[4]=1;
 if (`OUT.w_output_mem_read_addr==511) reads[5]=1;
 if (`FEED.input_feature_addr==0) reads[6]=1;
 if (`FEED.input_feature_addr==127) reads[7]=1;
 if (`FEED.input_weight_addr==0) reads[8]=1;
 if (`FEED.input_weight_addr==127) reads[9]=1;
 if (result_axis_tvalid && result_axis_tready && result_axis_tlast) begin
  $display("READS %b",reads);
  if(reads!==10'h3ff) $fatal(1,"missing endpoint");
  reads=0;
 end
end
endmodule""")
Path('build/reset.sv').write_text(s)
def run(v):
 files=[*sorted(Path('rtl' if v=='opt' else 'baseline/rtl').glob('*.v')),*sorted(Path('axi_ip').glob('*.v')),'MEM_OPT_RESULTS/scripts/mult_sim.v','build/reset.sv']
 exe='build/reset'+v+'.vvp'
 subprocess.run(['iverilog','-g2012','-o',exe,'-s','tb_GEMM_top_axi_two_job_64x64_verify_copy_matrix',*files],check=True)
 with open(f'MEM_OPT_RESULTS/logs/{v}_128_128_128_reset.log','w') as out:
  subprocess.run(['vvp',exe,'+m=128','+k=128','+n=128','+sh=7','+clean'],stdout=out,stderr=subprocess.STDOUT,timeout=360,check=True)
with ThreadPoolExecutor(2) as pool: list(pool.map(run,['base','opt']))

