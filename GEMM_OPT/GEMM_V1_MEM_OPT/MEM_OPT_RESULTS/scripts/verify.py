from pathlib import Path
import re,subprocess,os,sys
from concurrent.futures import ThreadPoolExecutor
os.chdir(Path(__file__).resolve().parents[2])
scripts=Path('MEM_OPT_RESULTS/scripts')
logs=scripts.parent/'logs'
base=Path('baseline/rtl')
Path('build').mkdir(exist_ok=True)
s=next(Path('tb').glob('*.sv')).read_text()
s=re.sub(r'^ +\.P_\w+_BUFFER_DEPTH\(P_BUFFER_DEPTH\),\n','',s,flags=re.M)
s=s.replace('task automatic run_one_job','task run_one_job')
s=s[:s.index('    join_none')]+'''    join
    wait (job_result_accept_count[job_id] == LP_EXPECTED_OUTPUT_BEATS);
'''+s[s.index('    if (!job_timeout_seen)'):]
s=s.replace('    print_result_matrix(job_id);','')
a=s.index('localparam integer M =')
b=s.index('localparam integer LP_STREAM_WORD_WIDTH')
s=s[:a]+'''integer M,K,N,P_SHIFT,LP_K_BLOCKS,LP_N_BLOCKS,LP_PADDED_K,LP_PADDED_N;
integer LP_EXPECTED_FEATURE_BEATS,LP_EXPECTED_WEIGHT_BEATS,LP_EXPECTED_OUTPUT_BEATS;
integer clean,seedA,seedB;
task shape(input integer m,k,n,sh);
begin
 M=m;K=k;N=n;P_SHIFT=sh;
 LP_K_BLOCKS=k/32;LP_N_BLOCKS=n/32;LP_PADDED_K=k;LP_PADDED_N=n;
 LP_EXPECTED_FEATURE_BEATS=m*LP_K_BLOCKS;
 LP_EXPECTED_WEIGHT_BEATS=k*LP_N_BLOCKS;
 LP_EXPECTED_OUTPUT_BEATS=m*LP_N_BLOCKS;
 $display("SHAPE %0d %0d %0d shift=%0d",m,k,n,sh);
end
endtask
'''+s[b:]
s=s.replace('[0:M-1]','[0:127]').replace('[0:LP_PADDED_K-1]','[0:991]').replace('[0:LP_PADDED_N-1]','[0:127]')
s=re.sub('gap_count = .*?;',lambda m:'gap_count = clean ? 0 : ($unsigned($random(seed'+('A' if '% 4' in m[0] else 'B')+')) % 4);',s)
s=s.replace("repeat (gap_count) @(posedge clk);\n        @(posedge clk);","if (!clean || word_addr==0) repeat (gap_count+1) @(posedge clk);")
s=s.replace('else if (force_result_ready_high)','else if (force_result_ready_high || clean)')
s=s.replace('    init_matrices();','''    seedA=346;seedB=791;clean=$test$plusargs("clean");
    if (!$value$plusargs("m=%d",M) || !$value$plusargs("k=%d",K) ||
        !$value$plusargs("n=%d",N) || !$value$plusargs("sh=%d",P_SHIFT)) $fatal;
    shape(M,K,N,P_SHIFT);
    init_matrices();''')
s=s.replace('    run_one_job(1);','''    if ($test$plusargs("change")) begin
        shape(32,64,64,4); init_matrices(); compute_golden();
    end
    run_one_job(1);''')
s=s.replace('    print_final_summary();','''    if ($test$plusargs("change")) begin
        if (job_pass[0] && job_pass[1] && !global_protocol_error_count) $display("OVERALL PASS");
        else $display("OVERALL FAIL");
    end else print_final_summary();''')
s=s.replace('endmodule',Path(scripts/'monitor.svh').read_text()+'\nendmodule')
Path('build/bench.sv').write_text(s)
cases=[(32,32,32,0),(32,64,64,4),(32,512,32,8),(64,64,64,0),(64,256,64,6),(96,128,96,5),(128,64,128,3),(128,128,128,7)]
for m,k,n,_ in cases:
 assert m<=128 and k%32==n%32==0 and 0<k//32<32 and 0<n//32<=4 and max(m*k,k*n,m*n)<=512*32
def compile_one(v):
 files=[*sorted((base if v=='base' else Path('rtl')).glob('*.v')),*sorted(Path('axi_ip').glob('*.v')),scripts/'mult_sim.v','build/bench.sv']
 subprocess.run(['iverilog','-g2012','-o','build/'+v+'.vvp','-s','tb_GEMM_top_axi_two_job_64x64_verify_copy_matrix',*files],check=True)
def run(args):
 v,(m,k,n,sh),mode=args
 name=f'{v}_{m}_{k}_{n}_{mode}'
 with (logs/(name+'.log')).open('w') as out:
  r=subprocess.run(['vvp','build/'+v+'.vvp',f'+m={m}',f'+k={k}',f'+n={n}',f'+sh={sh}','+'+mode],stdout=out,stderr=subprocess.STDOUT,timeout=360)
 print(name,r.returncode,flush=True)
jobs=[(v,c,'stress') for c in cases for v in ('base','opt')]
jobs+=[(v,cases[-1],'change') for v in ('base','opt')]
for v,lim in [('base',31),('opt',16)]:
 for blocks in sorted({lim}|{(k//32)%lim for k in (896,1152,2048,4864,6912,8192)}-{0}):
  jobs.append((v,(32,blocks*32,32,7),'clean'))
with ThreadPoolExecutor(8) as pool:
 list(pool.map(compile_one,['base','opt']))
 list(pool.map(run,jobs if len(sys.argv)==1 else jobs[:2]))
