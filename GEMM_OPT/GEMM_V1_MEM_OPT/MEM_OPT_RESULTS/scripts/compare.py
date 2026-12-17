"""Compare AXI traces and build two performance tables. Run after verify, edges, unisim."""
import hashlib,os,re,csv
from pathlib import Path
os.chdir(Path(__file__).resolve().parents[2])
out=Path('MEM_OPT_RESULTS')
logs=out/'logs'
def sha(data): return hashlib.sha256(data).hexdigest()
def read(name):
 s=(logs/(name+'.log')).read_text()
 assert 'OVERALL PASS' in s and s.count('Mismatch count = 0\n')==2 and 'FATAL:' not in s and 'FAIL job=' not in s, name
 return s
def windows(s):
 first=re.findall(r'RESULT_VALID_FIRST job=\d+ cycle=(\d+)',s)
 spans=re.findall(r'WINDOW (\d+) (\d+) (\d+) HITS (\d+)',s)
 assert len(first)==len(spans)==2
 for (a,b,d,h),c in zip(spans,first):
  a,b,c,d=map(int,(a,b,c,d))
  assert a<=b<c<=d
  yield (b-a+1,c-b-1,d-c+1,d-a+1,h)
def trace(s):return [l for l in s.splitlines() if l.startswith('TRACE ')]
rows=[]
results=[]
def pair(key):
 a,b=[read(v+'_'+key) for v in ['base','opt']]
 ta,tb=trace(a),trace(b)
 assert ta==tb and len(ta)>0 and list(windows(a))==list(windows(b)),key
 if 'unisim' in key: assert ta==trace(read('base_'+key.replace('unisim','stress')))
 results.append([key,len(ta),sha(('\n'.join(ta)).encode()),'identical'])
 return b
for m,k,n in [(32,32,32),(32,64,64),(32,512,32),(64,64,64),(64,256,64),(96,128,96),(128,64,128),(128,128,128)]:
 s=pair(f'{m}_{k}_{n}_stress')
 for j,(i,c,o,t,h) in enumerate(windows(s),1):
  if m==k==n==128: assert h=='1111111111'
  rows.append(f'|{m}×{k}×{n}|{j}|{i}|{c}|{o}|{t}|0|{2*m*k*n*0.1/t:.3f}|')
pair('128_128_128_change')
pair('32_32_32_change')
pair('2_32_32_edge')
pair('2_512_32_edge')
reset=pair('128_128_128_reset')
assert 'RESET_DURING_LOAD_OK' in reset and reset.count('READS 1111111111')==2
for m in (2,3,31,127): pair(f'{m}_64_64_edge')
for v in ('base','opt'):
 s=(logs/f'{v}_1_64_64_edge.log').read_text()
 assert 'output mismatch' in s and 'FATAL:' in s
def q(x):return min(127,max(-128,(x+64)//128))
# Prefix sums over the same logical signed input for both schedulers.
ks=(896,1152,2048,4864,6912,8192)
def tiles(k,cap):return [(p,min(p+cap,k)) for p in range(0,k,cap)]
ends={b for k in ks for cap in [992,512] for _,b in tiles(k,cap)}
prefix={0:[0]*1024}
acc=[0]*1024
for p in range(max(ks)):
 w=[(p*5+j*11+(j%7)*4)%31-15 for j in range(32)]
 for r in range(32):
  f=(r*17+p*7+(r%5)*3)%29-14
  for j,x in enumerate(w): acc[r*32+j]+=f*x
 if p+1 in ends:prefix[p+1]=acc.copy()
long=[]
for k in ks:
 for v,cap in [('base',992),('opt',512)]:
  jobs=tiles(k,cap)
  cycles=0
  merged=[0]*1024
  for a,b in jobs:
   s=read(f'{v}_32_{b-a}_32_clean')
   u=list(windows(s))
   assert u[0]==u[1] and u[0][0]==b-a and u[0][2]==32
   cycles+=u[0][3]
   for i in range(1024):merged[i]+=q(prefix[b][i]-prefix[a][i])
  diff=[abs(min(127,max(-128,y))-q(x)) for y,x in zip(merged,prefix[k])]
  long.append(f'|{k}|{v}|{len(jobs)}|{cycles}|{cycles/100:.2f}|{k//32}|{k//32}|{len(jobs)}|{sum(diff)/1024:.3f}|{max(diff)}|')
text="""# Hiệu năng mô phỏng AXI

## A. Cùng hardware job

Mỗi dòng áp dụng cho cả hai bản. Một chu kỳ bằng 10 ns theo testbench. Input từ lần nhận đầu đến lần nhận cuối trên hai stream, tính cả gap. Compute là khoảng chờ từ sau input cuối đến trước TVALID đầu, gồm nạp feeder và pipeline. Output từ TVALID đầu đến TLAST được nhận, tính cả stall. Tổng không gồm cấu hình, phần mềm và DMA ngoài IP. GOPS tính hai phép toán cho mỗi MAC tại 100 MHz giả định.

|M×K×N|Job|Input|Compute|Output|Tổng|Sai phần tử|GOPS|
|---|---:|---:|---:|---:|---:|---:|---:|
"""+'\n'.join(rows)+"""

## B. Chia K với M = N = 32

Scheduler lấy tối đa 31 block K cho bản gốc (giới hạn trường 5 bit) hoặc 16 cho bản mới. Tổng chu kỳ là tổng cửa sổ của từng cỡ tile đã mô phỏng với hai input liên tục và output luôn ready. Đây là dự phóng phần cứng từ trace từng cỡ, chưa gồm khoảng nghỉ giữa job, lập trình thanh ghi, khởi động DMA hay cộng trên CPU. F, W và O là tổng KiB trên ba stream, không tính lưu lượng CPU. Mỗi job trả về 1 KiB.

|K|Bản|Jobs|Chu kỳ|µs|F|W|O|MAE|Max abs|
|---:|---|---:|---:|---:|---:|---:|---:|---:|---:|
"""+'\n'.join(long)+"""

Sai số tính riêng bằng mô hình Python trong compare.py. Dùng công thức A, B job 0 của testbench với chỉ số K toàn cục, không chèn mẫu biên. Áp dụng Q(x) = clip_INT8((x+64) >> 7) cho từng partial, cộng bằng số nguyên rộng rồi clip INT8. So sánh 1.024 phần tử với Q trên full K. Đây là thử nghiệm shift cố định, không đo mô hình ứng dụng hay tái tạo shift table của backend. Lượng tử hóa từng tile làm mất thông tin. Cộng partial INT8 không đảm bảo bằng full-K INT32.
"""
(out/'PERFORMANCE_COMPARISON.md').write_text(text,encoding='utf8')
print('Performance ready',flush=True)
for key in ['32_32_32_unisim','32_64_64_unisim']: pair(key)
with (logs/'equivalence.csv').open('w',newline='') as f:
 w=csv.writer(f); w.writerow(['case','cycles_compared','trace_sha256','status']); w.writerows(results)
with (logs/'verified.sha256').open('w') as f:
 for folder in ['rtl','axi_ip','vivado/block_design']:
  for p in sorted(Path(folder).glob('*.*')): print(sha(p.read_bytes()),p.as_posix(),file=f)
print(len(results),'trace pairs verified')
