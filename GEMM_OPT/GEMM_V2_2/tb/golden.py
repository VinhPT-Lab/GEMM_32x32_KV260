import numpy as np
from pathlib import Path
rng=np.random.default_rng(2709)
def rand(m,n): return rng.integers(-128,128,(m,n),dtype=np.int8)
def write(f,a):
    for w in np.ascontiguousarray(a).view('u1').reshape(-1,32):
        print(w[::-1].tobytes().hex(),file=f)
def dot(a,b): return a.astype('i4')@b.astype('i4')
def generate(path,mode):
    sizes=(32,64,96,128)
    shapes=[(128,64,128),(32,64,32)]+[(m,64,n) for m in sizes for n in sizes if (m,n) not in [(128,128),(32,32)]]
    perf=[(m,896,128) for m in sizes]+[(32,64,32),(128,896,32)]
    # K of Qwen3-100M (512,1024,1536) and SmolLM2-135M (576,1536), then the 31-chunk limit.
    cases={'mac':shapes+[(32,128,32),(128,512,128),(128,1024,128),(64,576,96),
                         (128,1536,128),(32,1984,128)],
           'board':shapes[:2]+[(96,192,64),(32,128,128)],'dsp':shapes[:2],'sky':shapes[:2]+[(96,128,64)],'perf':perf}[mode]
    with path.open('w') as f:
        for j,(m,k,n) in enumerate(cases):
            a,b=rand(m,k),rand(k,n)
            if k>=1536:
                a[0]=-128;b[:,0]=-128;b[:,1]=127
            stress=0 if mode=='perf' else 2 if j==0 else 1
            print(m,k//64,n,stress,file=f)
            write(f,a.reshape(m,-1,32).transpose(1,0,2))
            write(f,b.reshape(-1,32,n//32,32).transpose(0,2,1,3))
            write(f,dot(a,b).astype('<i4').reshape(m,n//32,32).transpose(1,0,2))
    return len(cases)
