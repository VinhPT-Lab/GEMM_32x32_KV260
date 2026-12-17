from pathlib import Path
import subprocess,os
os.chdir(Path(__file__).resolve().parents[2])
for v,d in [('opt','rtl'),('base','baseline/rtl')]:
 src=' '.join(d+'/'+n+'.v' for n in ('In_buffer','Out_buffer','Buffer_feeder','GEMM_core','Signed_adder','Right_shifter'))
 cmd=f'read_verilog -sv -lib {d}/Gemm_compute_core.v; read_verilog -sv {src}; synth_xilinx -family xcup -top GemmAccelerator -noiopad -noclkbuf -run :map_ffram; stat; select -list t:RAMB18E2; select -list t:RAMB36E2'
 with open(f'MEM_OPT_RESULTS/reports/memory_{v}.log','w') as f:
  subprocess.run(['yowasp-yosys','-p',cmd],check=True,stdout=f,stderr=subprocess.STDOUT)

