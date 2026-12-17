"""Run from V2.1 root with Vivado tools on PATH and NumPy installed."""
from pathlib import Path
import subprocess,os,sys,shutil
sys.path.insert(0,'tb')
from golden import generate
root=Path.cwd()
mode=sys.argv[1]
work=root/'build'/mode
work.mkdir(parents=True,exist_ok=True)
dest=root/'reports'
dest.mkdir(exist_ok=True)
count=generate(work/'vectors.txt',mode)
os.chdir(work)
def run(cmd):
    print(cmd,flush=True)
    with open('console.txt','a') as f:
        subprocess.run(cmd,shell=True,check=True,stdout=f,stderr=subprocess.STDOUT)
rtl=root/'rtl' if mode!='v2' else root/'tb/fixed_v2/rtl'
args={'board':'-d MAC_MODEL -d BOARD ../../board/kv260_gemm.v','dsp':'','sky':'-d SKY130 ../../tb/macro.sv','mac':'-d MAC_MODEL -d DIRECTED -i ../../tb','perf':'-d MAC_MODEL','v2':'-d MAC_MODEL -d BASELINE'}[mode]
test='../../tb/regression.sv'
if mode=='board':
    test='board_test.sv'
    src=(root/'tb/regression.sv').read_text().replace('GEMM_top dut','kv260_gemm dut')
    Path(test).write_text(src.replace('dut.', 'dut.accelerator.'))
run('xvlog -sv '+args+' '+' '.join('"'+str(p)+'"' for p in sorted(rtl.glob('*.*v')))+' '+test)
if mode=='dsp': run('xvlog "'+os.environ['XILINX_VIVADO']+'/data/verilog/src/glbl.v"')
run('xelab -mt 2 regression -s verify'+(' -L unisims_ver glbl' if mode=='dsp' else ''))
run('xsim verify -testplusarg "jobs='+str(count)+'" -runall')
log=Path('xsim.log').read_text()
if 'REGRESSION PASS' not in log or log.count('PASS job=')!=count: sys.exit(log[-600:])
if mode=='sky' and log.count('MACRO ')!=48: sys.exit('macro count')
for file in ['xsim.log','cycles.csv']:
    shutil.copyfile(file,dest/(mode+'_'+file))
print(mode,'PASS')
