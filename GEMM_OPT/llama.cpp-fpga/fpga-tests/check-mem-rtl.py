"""Read-only cross-check against the supplied V1 package and golden model."""
from pathlib import Path
import csv
import re
import runpy
import subprocess
import sys

base = Path(__file__).resolve().parents[2] / 'GEMM_V1_MEM_OPT'
bd = (base/'vivado/block_design/GEMM_DSP_BD.tcl').read_text(encoding='utf-8',errors='replace')
driver=base.parent/'KV260_DEPLOY/MEM_OPT/driver'
dt=(driver/'gemm-mem-opt.dtsi').read_text()
owner=(driver/'gemm_mem_opt.c').read_text()
control=(base/'axi_ip/Control_register_file.v').read_text(encoding='utf-8',errors='replace')
for i,(name,width) in enumerate([('shift',10),('row_count',9),('k_block_count',5),('n_block_count',5)]):
    assert re.search(rf'assign o_cfg_{name}\s*= slv_reg{i}\[{width-1}:0\]',control)
assert 'span[] = {SZ_4K, SZ_64K, SZ_64K, SZ_64K}' in owner
for index in range(4):
    address = 0xa0000000 + index * 65536
    size = 65536 if index else 4096
    assert f'<0x0 {address:#x} 0x0 {size:#x}>' in dt
    assert f'{address:#x}' in owner
    node = f'axi_dma_{index-1}/S_AXI_LITE' if index else 'GEMM_DSP_IP_0/S_AXI'
    assert re.search(rf'assign_bd_address -offset 0x{address:08X} -range 0x{size:08X} .*{node}/', bd)
assert bd.count('CONFIG.c_include_sg {0}') == 3
for name in ('FEATURE','WEIGHT'):
    assert f'LP_{name}_BUFFER_DEPTH = 128;' in (base/'rtl/Buffer_feeder.v').read_text(encoding='utf-8',errors='replace')
report = list(csv.DictReader((base/'MEM_OPT_RESULTS/logs/equivalence.csv').open()))
assert report and all(row['status']=='identical' for row in report)
print(f'BD, feeders and {len(report)} supplied equivalence records checked')
gold = runpy.run_path(str(base/'golden_model/compare_gemm_txt.py'))
vectors = []
for job, matrix in gold['read_copied_matrices'](gold['RESULT_FILE']).items():
    a,b = gold['build_input_matrices'](job)
    for i,row in enumerate(a):
        for j,col in enumerate(zip(*b)):
            dot = sum(x*y for x,y in zip(row,col))
            for shift in (0,1,2,5,8,13,31):
                value = gold['quantize_to_int8'](dot,shift)
                if not shift:
                    assert matrix[i][j] == value
                vectors.append(f'{dot} {shift} {value}\n')
subprocess.run([sys.argv[1],'--golden'],input=''.join(vectors),text=True,check=True)

