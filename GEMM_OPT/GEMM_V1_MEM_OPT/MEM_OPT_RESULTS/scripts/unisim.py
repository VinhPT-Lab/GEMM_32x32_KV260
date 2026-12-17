from pathlib import Path
import hashlib,urllib.request,subprocess,os
os.chdir(Path(__file__).resolve().parents[2])
d=Path('build/DSP48E2.v')
if not d.exists():
 urllib.request.urlretrieve('https://raw.githubusercontent.com/Xilinx/XilinxUnisimLibrary/master/verilog/src/unisims/DSP48E2.v',d)
assert hashlib.sha256(d.read_bytes()).hexdigest()=='d2ab5e8f0bbb6c99183d559fcab3bcdb6f49c1c2961e5896c27b054b32d10c04'
for v in ('opt','base'):
 files=[*sorted(Path('rtl' if v=='opt' else 'baseline/rtl').glob('*.v')),*sorted(Path('axi_ip').glob('*.v')),d,'MEM_OPT_RESULTS/scripts/unisim.v','build/bench.sv']
 exe='build/dsp.vvp'
 subprocess.run(['iverilog','-g2012','-o',exe,'-s','glbl','-s','tb_GEMM_top_axi_two_job_64x64_verify_copy_matrix',*files],check=True)
 for k,n,sh in [(32,32,0),(64,64,4)]:
  with open(f'MEM_OPT_RESULTS/logs/{v}_32_{k}_{n}_unisim.log','w') as out:
   subprocess.run(['vvp',exe,'+m=32',f'+k={k}',f'+n={n}',f'+sh={sh}'],stdout=out,stderr=subprocess.STDOUT,check=True,timeout=600)
  print(v,k,flush=True)
