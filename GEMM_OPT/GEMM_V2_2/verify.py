"""python verify.py mac|perf|board|sky|dsp. Run from this folder, needs NumPy.

Uses Vivado XSim when it is on PATH, otherwise Icarus Verilog.
Icarus dsp mode needs UNISIM_DSP48E2 = path of the Xilinx DSP48E2.v model."""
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
rtl=root/'rtl'
args={'board':'-d MAC_MODEL -d BOARD ../../board/kv260_gemm.v','dsp':'','sky':'-d SKY130 ../../tb/macro.sv','mac':'-d MAC_MODEL -d DIRECTED -i ../../tb','perf':'-d MAC_MODEL'}[mode]
test='../../tb/regression.sv'
if mode=='board':
    test='board_test.sv'
    src=(root/'tb/regression.sv').read_text().replace('GEMM_top dut','kv260_gemm dut')
    Path(test).write_text(src.replace('dut.', 'dut.accelerator.'))
srcs=' '.join('"'+str(p)+'"' for p in sorted(rtl.glob('*.*v')))+' '+test
if not shutil.which('xvlog'):
    if mode=='dsp':
        args='-s glbl'
        srcs+=' "'+os.environ['UNISIM_DSP48E2']+'" ../../tb/glbl_icarus.v'
    run('iverilog -g2012 -s regression -o sim.vvp '+args.replace('-d ','-D').replace('-i ','-I ')+' '+srcs)
    run('vvp -n -l xsim.log sim.vvp +jobs='+str(count))
else:
  run('xvlog -sv '+args+' '+srcs)
  if mode=='dsp': run('xvlog "'+os.environ['XILINX_VIVADO']+'/data/verilog/src/glbl.v"')
  run('xelab -mt 2 regression -s verify'+(' -L unisims_ver glbl' if mode=='dsp' else ''))
  run('xsim verify -testplusarg "jobs='+str(count)+'" -runall')
log=Path('xsim.log').read_text()
if 'REGRESSION PASS' not in log or log.count('PASS job=')!=count: sys.exit(log[-600:])
if mode=='sky' and log.count('MACRO ')!=42: sys.exit('macro count')
for file in ['xsim.log','cycles.csv']:
    shutil.copyfile(file,dest/(mode+'_'+file))
print(mode,'PASS')
