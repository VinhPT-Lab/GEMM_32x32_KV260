"""Rebuild the comparison from successful XSim runs, including AXI-Lite overhead."""
import csv
import re
from pathlib import Path

shapes = [(m,896,128) for m in (32,64,96,128)] + [(32,64,32),(128,896,32)]
def read(mode):
    log = Path('reports',mode+'_xsim.log').read_text()
    assert 'REGRESSION PASS' in log and log.count('PASS job=') == 6
    totals = re.findall(r'AXI K=(\d+) config=(\d+) launch_gap=0 stream=(\d+) total=(\d+)',log)
    with Path('reports',mode+'_cycles.csv').open() as f:
        rows = list(csv.DictReader(f))
    assert len(rows) == len(totals) == len(shapes)
    for j,(row,counts) in enumerate(zip(rows,totals)):
        d = {k:int(v) for k,v in row.items()}
        k,cfg,stream,total = map(int,counts)
        m,logical_k,n = shapes[j]
        if mode == 'v2':
            m=n=128
        assert k == logical_k == 64*d['chunks'] and j == d['job']
        assert total == cfg+stream and stream == d['cycles']
        assert d['feature']*32 == m*k and d['weight']*32 == n*k
        assert d['output_cycles']*8 == m*n
        assert d['compute'] == 2*(n//32)*(128+m)*(k//64)
        assert d['weight_read'] == n*k//32
        assert d['wait_cycles'] == max(2*m,2*n)+k//64
        assert stream == d['wait_cycles']+d['compute']+1+d['output_cycles']
        yield dict(d,total=total,cfg=cfg)

lines = ["""# V2 và V2.1 — AXI GEMM_top

XSim MAC_MODEL, cùng seed và ma trận logic, input liên tục và output luôn ready. V2 pad cả hai chiều lên 128 và kiểm tra cả phần pad. V2.1 cấu hình đúng M,N từng job. Dữ liệu từ reports/{v2,perf}_{cycles.csv,xsim.log}. Chạy python compare.py để đối chiếu lại.

Tổng từ trước cấu hình đến handshake cuối. V2 ghi Q và START (8 chu kỳ), V2.1 thêm TILE_CONFIG (4 chu kỳ theo AXI master của testbench). Stream tính từ sau START. W là chu kỳ đọc weight vào PE, nằm trong compute. Wait là chờ input ban đầu và launch mỗi chunk, không gồm một chu kỳ prefetch output. Overlap đếm chu kỳ compute có ít nhất một input handshake. Các cột này có giao nhau.

| M×K×N | RTL | Tổng | Stream | Compute | W | Wait | Overlap | Output | Byte F/W/Y | GOPS | PE % | Speedup | Sai |
|---|---|---:|---:|---:|---:|---:|---:|---:|---|---:|---:|---:|---:|"""]
for (m,k,n),a,b in zip(shapes,read('v2'),read('perf')):
    for label,d in [('V2',a),('V2.1',b)]:
        useful = m*k*n/d['total']
        lines.append(f"| {m}×{k}×{n} | {label} | {d['total']} | {d['cycles']} | {d['compute']} | {d['weight_read']} | {d['wait_cycles']} | {d['overlap']} | {d['output_cycles']} | {32*d['feature']}/{32*d['weight']}/{32*d['output_cycles']} | {useful*.192:.2f} | {100*useful/1024:.2f} | {a['total']/d['total']:.5f}× | 0 |")
lines.append("""
Useful MAC = M×K×N logic. GOPS = 2×MAC×0,096/tổng tại 96 MHz danh định. PE % = 100×MAC/(1024×tổng). Speedup = tổng V2/tổng RTL xét. Không tính padding vào tử số. Đây là chỉ số từ mô phỏng, chưa đo Fmax hoặc tốc độ PS/DMA thực.

M nhỏ giảm số hàng feed và commit, vẫn còn 128 chu kỳ cố định mỗi block. N nhỏ giảm cả số block. Với 128×896×128, stream và compute bằng V2. Ghi cấu hình thêm 4 chu kỳ (~0,013%). Có thể bỏ write nếu đã biết shadow giữ đúng 0x8080 và nắm quyền độc quyền.""")
Path('docs/PERFORMANCE_COMPARISON.md').write_text('\n'.join(lines)+'\n',encoding='utf-8')
