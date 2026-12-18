"""Buffer sizing for a Qwen/Llama-style model. Usage: python tools/buffer_calc.py [config.json ...]"""
import json,sys
from math import ceil
BUILTIN={
 'Qwen3-100M (adrianrob/qwen3-100m-evon-base)':dict(hidden_size=512,intermediate_size=1536,num_attention_heads=8,num_key_value_heads=4,head_dim=128,num_hidden_layers=21),
 'SmolLM2-135M-Instruct':dict(hidden_size=576,intermediate_size=1536,num_attention_heads=9,num_key_value_heads=3,num_hidden_layers=30)}
def ops(c):
    """(K,N) of every weight matmul in one layer."""
    h,f=c['hidden_size'],c['intermediate_size']
    hd=c.get('head_dim') or h//c['num_attention_heads']
    q,kv=hd*c['num_attention_heads'],hd*c['num_key_value_heads']
    return [(h,q),(h,kv),(h,kv),(q,h),(h,f),(h,f),(f,h)]
def acc_bits(chunks):
    """Signed bits holding chunks*64 products of -128*-128."""
    return (chunks*64*128*128).bit_length()+1
def bram36(width):
    """RAMB36 blocks at depth <=512: 72 bits each, smallest step is half a block."""
    return ceil(width/36)/2
def stream(m,k,n,lat):
    q=ceil(k/64)
    return q*2*(n//32)*(lat+m)+q+max(2*m,2*n)+1+m*n//8
def prefill(c,tokens,tm,tn,lat):
    up=lambda x:32*ceil(x/32)
    total=0
    for k,n in ops(c):
        for m0 in range(0,tokens,tm):
            for n0 in range(0,n,tn): total+=stream(up(min(tm,tokens-m0)),k,up(min(tn,n-n0)),lat)
    return total*c['num_hidden_layers']
assert acc_bits(128)==29 and acc_bits(31)==26 and acc_bits(32)==27
assert stream(128,896,128,128)==30991  # V2.1 XSim, 128x896x128
if __name__=='__main__':
    models={p:json.load(open(p,encoding='utf-8')) for p in sys.argv[1:]} or BUILTIN
    for name,c in models.items():
        kmax=max(k for k,_ in ops(c)); q=ceil(kmax/64); w=acc_bits(q)
        print(f'\n{name}\n  K max = {kmax} -> {q} chunks -> accumulator {w} bits')
        print('  (K,N):',sorted(set(ops(c))))
        print('  tile MxN | feature | weight | accum | total KiB | BRAM36 | prefill 128 tok, cycles | vs 128x128')
        ref=prefill(c,128,128,128,96)
        for tm,tn in ((128,128),(64,128),(128,64),(64,64),(32,32)):
            f,wt,a=tm*4*32/1024,tn*4*32/1024,tm*tn*w/8/1024
            cyc=prefill(c,128,tm,tn,96)
            print(f'  {tm:3}x{tn:<4} | {f:5.1f}   | {wt:5.1f}  | {a:5.1f} | {f+wt+a:6.1f}    | {2*bram36(256)+bram36(32*w):5}  | {cyc:10}              | {cyc/ref:.2f}x')
        print(f'  V2.1 (latency 128): {prefill(c,128,128,128,128)} cycles -> V2.2: {ref} cycles')
