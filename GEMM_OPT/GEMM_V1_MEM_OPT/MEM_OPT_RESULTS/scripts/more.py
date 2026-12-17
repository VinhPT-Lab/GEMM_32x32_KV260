from pathlib import Path
from concurrent.futures import ThreadPoolExecutor
import os,subprocess
os.chdir(Path(__file__).resolve().parents[2])
s=Path('build/edge.sv').read_text().replace('repeat(6500)','repeat(20000)').replace('shape(32,64,64,4)','shape(128,128,128,7)')
Path('build/more.sv').write_text(s)
def run(v):
 files=[*sorted(Path('rtl' if v=='opt' else 'baseline/rtl').glob('*.v')),*sorted(Path('axi_ip').glob('*.v')),'MEM_OPT_RESULTS/scripts/mult_sim.v','build/more.sv']
 exe='build/more'+v+'.vvp'
 subprocess.run(['iverilog','-g2012','-o',exe,'-s','tb_GEMM_top_axi_two_job_64x64_verify_copy_matrix',*files],check=True)
 for m,k,mode in [(2,32,'edge'),(2,512,'edge'),(32,32,'change')]:
  with open(f'MEM_OPT_RESULTS/logs/{v}_{m}_{k}_32_{mode}.log','w') as out:
   subprocess.run(['vvp',exe,f'+m={m}',f'+k={k}','+n=32','+sh=5','+'+mode],stdout=out,stderr=subprocess.STDOUT,timeout=360)
with ThreadPoolExecutor(2) as pool:list(pool.map(run,['base','opt']))
