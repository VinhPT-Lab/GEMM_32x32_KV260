from pathlib import Path
import difflib,hashlib,csv,sys,os
os.chdir(Path(__file__).resolve().parents[2])
original=Path(sys.argv[1])
logs=Path('MEM_OPT_RESULTS/logs')
changed=[]
patch=[]
with (logs/'source_sha256.csv').open('w',newline='') as f:
 w=csv.writer(f);w.writerow(['relative_path','original_sha256','copy_sha256','status'])
 for folder in ('rtl','axi_ip','vivado','tb','golden_model','docs'):
  for src in sorted((original/folder).rglob('*')):
   if not src.is_file():continue
   p=src.relative_to(original)
   a,b=src.read_bytes(),p.read_bytes()
   if folder=='rtl':assert (Path('baseline')/p).read_bytes()==a
   if a!=b:
    changed.append(p.name)
    patch.extend(difflib.diff_bytes(difflib.unified_diff,a.splitlines(True),b.splitlines(True),b'a/'+p.as_posix().encode(),b'b/'+p.as_posix().encode()))
   w.writerow([p.as_posix(),hashlib.sha256(a).hexdigest(),hashlib.sha256(b).hexdigest(),'same' if a==b else 'modified'])
assert sorted(changed)==sorted(['GEMM_top.v','GEMM_core.v','In_buffer.v','Out_buffer.v','Buffer_feeder.v'])
(logs/'rtl.patch').write_bytes(b''.join(patch))
print(changed)
