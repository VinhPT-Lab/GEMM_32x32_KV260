# Exercise short and non-aligned row counts using the same compiled AXI bench.
import os,subprocess
from pathlib import Path
from concurrent.futures import ThreadPoolExecutor
os.chdir(Path(__file__).resolve().parents[2])
src=Path("build/bench.sv").read_text().replace("job_feature_accept_count[job_id] > 4","job_feature_accept_count[job_id] > 0").replace("repeat(40000)","repeat(6500)")
Path("build/edge.sv").write_text(src)
for v in ("base","opt"):
 files=[*sorted(Path('rtl' if v=='opt' else 'baseline/rtl').glob('*.v')),*sorted(Path('axi_ip').glob('*.v')),'MEM_OPT_RESULTS/scripts/mult_sim.v','build/edge.sv']
 subprocess.run(['iverilog','-g2012','-o','build/edge'+v+'.vvp','-s','tb_GEMM_top_axi_two_job_64x64_verify_copy_matrix',*files],check=True)
def edge(t):
 v,m=t
 with open(f'MEM_OPT_RESULTS/logs/{v}_{m}_64_64_edge.log','w') as out:
  subprocess.run(['vvp','build/edge'+v+'.vvp',f'+m={m}','+k=64','+n=64','+sh=5'],stdout=out,stderr=subprocess.STDOUT,timeout=360)
with ThreadPoolExecutor(4) as p:
 list(p.map(edge,[(v,m) for m in (1,2,3,31,127) for v in ('opt','base')]))
