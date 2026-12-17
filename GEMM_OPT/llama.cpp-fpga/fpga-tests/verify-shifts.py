"""Replay a deterministic calibration fixture. This is not held-out evaluation."""
import csv
import json
import os
from pathlib import Path
import re
import subprocess
import sys

exe=Path(sys.argv[1]).resolve()
out=exe.parent
table=out/'dual-cal.tsv'
rows=[]
for policy in ('bound','exact','table'):
    env=dict(os.environ,GGML_FPGA_EXACT_SHIFT=str(int(policy=='exact')))
    env.pop('GGML_FPGA_SHIFT_TABLE',None)
    if policy=='table':
        env['GGML_FPGA_SHIFT_TABLE']=str(table)
    result=subprocess.run([str(exe)],env=env,capture_output=True,text=True,check=True)
    if policy=='exact':
        data=[s[11:] for s in result.stderr.splitlines() if s.startswith('FPGA_SHIFT ')]
        assert data
        table.write_text('\n'.join(data)+'\n',encoding='utf-8')
    assert 'MEM_OPT HOST PASS' in result.stdout
    stats=re.findall(r'K=(\d+) mismatch=(\d+) saturation=(\d+)/(\d+) L2=(\S+) NMSE=(\S+) max=(\S+)',result.stdout)
    for k,miss,sat,count,l2,nmse,peak in stats[:6]:
        rows.append(dict(policy=policy,k=int(k),m=33,n=35,type='Q8_0',mismatch=int(miss),saturation=int(sat),
                         samples=int(count),clip_rate=int(sat)/int(count),relative_l2=float(l2),
                         nmse=float(nmse),max_absolute=float(peak)))
assert len(rows)==18
for first,replay in zip(rows[6:12],rows[12:]):
    assert dict(first,policy='table')==replay
(out/'dual-numerical.json').write_text(json.dumps(rows,indent=2))
with (out/'dual-numerical.csv').open('w',newline='') as f:
    writer=csv.DictWriter(f,fieldnames=rows[0].keys())
    writer.writeheader()
    writer.writerows(rows)
print('PASS cached bounds, exact shifts and calibrated TSV replay')
