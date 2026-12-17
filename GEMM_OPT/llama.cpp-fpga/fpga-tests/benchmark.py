"""Linux board measurements. No implicit model downloads or synthetic sensor data."""
import argparse
import array
import csv
import hashlib
import json
import math
import os
from pathlib import Path
import platform
import re
import subprocess
import time

ROOT = Path(__file__).resolve().parent.parent
REPO = ROOT


def read(path):
    try:
        return Path(path).read_text().strip()
    except OSError:
        return ''


def number(path):
    value = read(path)
    return int(value) if value.lstrip('-').isdigit() else None


def ram(path, prefix):
    return {prefix + k: int(v)*1024 for k, v in
            re.findall(r'^(VmRSS|VmHWM|MemAvailable):\s+(\d+)', read(path), re.M)}


def sensor(path):
    if path is None:
        return None
    path = Path(path).resolve()
    name = read(path.parent/'name').lower()
    compatible = read(path.parent/'device/of_node/compatible').lower()
    if not re.fullmatch(r'power\d+_input', path.name) or ('ina260' not in (name, name.split('-')[0])
            and 'ti,ina260' not in compatible) or number(path) is None:
        raise ValueError('Need a verified INA260 hwmon powerN_input in microwatts')
    return path


def sample(pid, power):
    result = ram('/proc/meminfo', '') | ram(f'/proc/{pid}/status', '')
    result['ns'] = time.monotonic_ns()
    for line in read('/proc/stat').splitlines():
        fields = line.split()
        if fields and re.fullmatch('cpu[0-9]*', fields[0]):
            ticks = list(map(int, fields[1:9]))
            result[fields[0]] = [sum(ticks), ticks[3]+ticks[4]]
    for path in Path('/sys/devices/system/cpu').glob('cpu[0-9]*/cpufreq/scaling_cur_freq'):
        result[path.parents[1].name+'_khz'] = number(path)
    for path in Path('/sys/class/thermal').glob('thermal_zone*'):
        result[path.name+'_'+read(path/'type')+'_mC'] = number(path/'temp')
    if power:
        result['power_uW'] = number(power)
        result['ns'] = time.monotonic_ns()
    return result


def summarize(samples, start, end, tokens):
    inside = [s for s in samples if start <= s['ns'] <= end]
    info = {'seconds': (end-start)/1e9, 'samples': len(inside), 'tokens': tokens,
            'tokens_s': tokens*1e9/(end-start), 'energy_J': None, 'J_per_token': None,
            'avg_W': None, 'peak_sampled_W': None}
    if inside:
        for key in set().union(*(s.keys() for s in inside)):
            vals = [s[key] for s in inside if s.get(key) is not None]
            if not vals:
                continue
            if key.endswith(('_khz','_mC')):
                info['mean_'+key] = sum(vals)/len(vals)
            elif key in ('VmRSS','VmHWM','MemAvailable'):
                info[key] = min(vals) if key == 'MemAvailable' else max(vals)
            elif re.fullmatch('cpu[0-9]*', key):
                dt = vals[-1][0]-vals[0][0]
                if dt>0:
                    info[key+'_busy_pct'] = 100*(1-(vals[-1][1]-vals[0][1])/dt)
    if any(s.get('power_uW') is not None for s in inside):
        info['peak_sampled_W'] = max(s['power_uW'] for s in inside if s.get('power_uW') is not None)/1e6
    if len(inside)<2 or any(s.get('power_uW') is None for s in inside):
        return info
    area = 0.0
    covered = 0
    for a,b in zip(samples,samples[1:]):
        t,u = a['ns'],b['ns']
        left,right = max(t,start),min(u,end)
        if left>=right or a.get('power_uW') is None or b.get('power_uW') is None:
            continue
        mid = ((left-t)+(right-t))/(2*(u-t))
        area += (right-left)*(a['power_uW']*(1-mid)+b['power_uW']*mid)*1e-15
        covered += right-left
    if covered==end-start:
        info.update(energy_J=area,J_per_token=area/tokens,avg_W=area/info['seconds'],
                    peak_sampled_W=max(s['power_uW'] for s in inside)/1e6)
    return info


def derive(p, logical):
    p = dict(p)
    p['offloaded_logical_macs'] = p['useful']
    p['total_logical_macs'] = logical
    p['offloaded_ratio'] = p['useful']/logical if logical else None
    p['hit_rate'] = p['hits']/(p['hits']+p['misses']) if p['hits']+p['misses'] else None
    p['padding_macs'] = p['physical']-p['useful']
    p['padding_efficiency'] = p['useful']/p['physical'] if p['physical'] else None
    p['effective_GOPS'] = 2*p['useful']/p['total'] if p['total'] else None
    for key in ('feature','weight','output'):
        p[key+'_effective_GB_s'] = p[key]/p['job'] if p['job'] else None
    p['tiles'] = []
    if p.get('mode') == 'mem_opt':
        p['verified_clip_rate'] = p['clipped']/p['checked'] if p.get('checked') else None
        return p
    for m,k,n,count in p['shapes_mkn']:
        for mt in sorted(set(min(128,m-i+31)//32*32 for i in range(0,m,128))):
            for nt in sorted(set(min(128,n-j+31)//32*32 for j in range(0,n,128))):
                p['tiles'].append(dict(m=m,k=k,n=n,calls=count,mt=mt,nt=nt,kt=(k+63)//64*64,chunks=(k+63)//64))
    return p


def errors(a,b):
    def load(path):
        data = array.array('f')
        data.frombytes(path.read_bytes())
        return data
    x,y = load(a),load(b)
    if not x or len(x)!=len(y) or not all(math.isfinite(v) for v in (*x,*y)):
        raise ValueError('invalid logits')
    diff = [float(i)-j for i,j in zip(x,y)]
    den = sum(v*v for v in x)
    nmse = sum(d*d for d in diff)/den if den else None
    return dict(max_absolute=max(map(abs,diff)),nmse=nmse,relative_l2=math.sqrt(nmse) if den else None)


def save(path, rows):
    path.with_suffix('.json').write_text(json.dumps(rows,indent=2,allow_nan=False))
    with path.with_suffix('.csv').open('w',newline='') as file:
        writer = csv.DictWriter(file,fieldnames=sorted(set().union(*(r.keys() for r in rows))))
        writer.writeheader()
        for row in rows:
            writer.writerow({k:json.dumps(v) if isinstance(v,(list,dict)) else v for k,v in row.items()})


def measure(args, prefix, model, m, use, profile, env, power):
    binary = args.bin/'fpga-phases'
    logits = prefix.with_suffix('.f32')
    command = list(map(str,[binary,model,args.prompt,m,args.decode,args.threads,args.repeats,
                            int(use),int(profile),logits]))
    log = prefix.with_suffix('.log')
    samples = []
    with log.open('w') as file:
        proc = subprocess.Popen(command,env=env,stdout=file,stderr=subprocess.STDOUT)
        try:
            while proc.poll() is None:
                samples.append(sample(proc.pid,power))
                time.sleep(args.interval)
            samples.append(sample(proc.pid,power))
        finally:
            if proc.poll() is None:
                proc.kill()
                proc.wait()
    if proc.returncode:
        raise RuntimeError(f'phase run failed ({proc.returncode}), see {log}')
    save(prefix.with_name(prefix.name+'-samples'), samples)
    text = log.read_text(errors='replace')
    phases = re.findall(r'PHASE ([0-9 ]+)',text)
    if len(phases)!=args.repeats:
        raise RuntimeError('missing phase records')
    rows = []
    total = 0
    for line in phases:
        rep,a,b,c,d,e,pp,tg = map(int,line.split())
        total += pp+tg
        row = dict(command=command,run=rep,cache='cold-context' if rep==0 else 'warm-context',
                   m=m,model=str(model),fpga=use,profile=profile,ttft_s=(c-a)/1e9,
                   latency_s=(e-a)/1e9,prefill_macs=pp if profile else None,
                   decode_macs=tg if profile else None,start_ns=a,prefill_end_ns=b,
                   first_ns=c,decode_start_ns=d,end_ns=e)
        for phase,start,end,num in [('prefill',a,b,m),('decode',d,e,args.decode),('request',a,e,args.decode+1)]:
            row.update({phase+'_'+k:v for k,v in summarize(samples,start,end,num).items()})
        rows.append(row)
    records = [json.loads(s) for s in re.findall(r'FPGA_PROFILE (\{.*\})',text)]
    if profile and use:
        if len(records)!=1 or records[0].get('mode') != args.mode or not records[0]['jobs'] or not total:
            raise RuntimeError('No verified FPGA work or ambiguous profile')
        if records[0]['useful'] > total:
            raise RuntimeError('inconsistent MAC totals')
        save(prefix.with_name(prefix.name+'-profile'),[derive(records[0],total)])
    for row in rows:
        row['process_peak_rss_bytes']=max((s.get('VmHWM',0) for s in samples),default=0) or None
    return rows


def record_pair(rows, group, env, mode, use):
    for row in group:
        row.update(mode=env['GGML_FPGA_MODE'],
                   image_sha256=env.get('GGML_FPGA_IMAGE_SHA256') if use else None,
                   expected_abi=('0x47010102' if mode=='mem_opt' else '0x47210201') if use else None)
        if use:
            base=next(r for r in rows if not r['fpga'] and all(
                r[k]==row[k] for k in ('model','m','profile','run')))
            for phase in ('prefill','decode','request'):
                key=phase+'_tokens_s'
                row[phase+'_speedup']=row[key]/base[key]
            for key in ('ttft_s','latency_s'):
                row[key+'_speedup']=base[key]/row[key] if row[key] else None
    rows.extend(group)


def main():
    p=argparse.ArgumentParser()
    p.add_argument('--model',type=Path,action='append',required=True)
    p.add_argument('--prompt',type=Path,required=True)
    p.add_argument('--corpus',type=Path)
    p.add_argument('--bin',type=Path,required=True)
    p.add_argument('--out',type=Path,required=True)
    p.add_argument('--power',help='verified board rail hwmon powerN_input')
    p.add_argument('--threads',type=int,default=4)
    p.add_argument('--decode',type=int,default=32)
    p.add_argument('--repeats',type=int,default=2)
    p.add_argument('--cache',type=int,default=256)
    p.add_argument('--interval',type=float,default=.05)
    p.add_argument('--mode',choices=['mem_opt','v21'],default='v21')
    p.add_argument('--cpu-only',action='store_true')
    p.add_argument('--bench',action='store_true')
    args=p.parse_args()
    if args.interval<=0 or args.cache<0 or args.repeats<1:
        p.error('invalid interval, cache or repetitions')
    if args.mode=='mem_opt' and not args.cpu_only and os.getenv('GGML_FPGA_SHIFT_TABLE') and len(args.model)>1:
        p.error('Use a separate shift table and output directory per calibrated model')
    power=sensor(args.power)
    args.out.mkdir(parents=True,exist_ok=False)
    if (REPO/'.git').exists() or (REPO.parents[1]/'.git').exists():
        commit=subprocess.check_output(['git','-C',str(REPO),'rev-parse','HEAD'],text=True).strip()
        tree=subprocess.check_output(['git','-C',str(REPO),'status','--short','-uall'],text=True)
    else:
        meta=json.loads((ROOT/'source-state.json').read_text())
        commit,tree=meta['commit'],meta['working_tree']
    driver='gemm_mem_opt' if args.mode=='mem_opt' else 'gemm_v21_dual'
    config=dict(driver_module=driver if not args.cpu_only else None,
                driver_srcversion=read('/sys/module/'+driver+'/srcversion') or None,
                btt_bits=read('/sys/module/'+driver+'/parameters/btt_bits') or None,
                loader_record=read('/run/ggml-fpga.image') or None,
                binary_sha256={f.name:hashlib.sha256(f.read_bytes()).hexdigest()
                               for f in (args.bin/name for name in ('fpga-phases','llama-bench','llama-perplexity'))
                               if f.is_file()},
                decoder='greedy',args=vars(args),commit=commit,system=platform.platform(),clock='CLOCK_MONOTONIC',
                working_tree=tree,
                sources={str(path.relative_to(REPO)):hashlib.sha256(path.read_bytes()).hexdigest()
                         for path in [*(REPO/'ggml/src/ggml-fpga').glob('*'),REPO/'ggml/include/ggml-fpga.h',
                                      REPO/'ggml/src/ggml-backend-reg.cpp',REPO/'ggml/CMakeLists.txt',
                                      REPO/'ggml/src/CMakeLists.txt'] if path.is_file()},
                model_files=[(str(f.resolve()),f.stat().st_size,f.stat().st_mtime_ns) for f in args.model],
                prompt_sha256=hashlib.sha256(args.prompt.read_bytes()).hexdigest(),
                environment={k:v for k,v in os.environ.items() if k.startswith(('GGML_','OMP_'))},
                build=read(args.bin.parent/'CMakeCache.txt'))
    (args.out/'config.json').write_text(json.dumps(config,default=str,indent=2))
    results=[]
    for index, model in enumerate(args.model):
        for use in ([False] if args.cpu_only else [False,True]):
            env=dict(os.environ,GGML_FPGA_MODE=args.mode if use else "off",GGML_FPGA_ENABLE=str(int(use)),GGML_FPGA_APPROX_INT8=str(int(use)),
                     GGML_FPGA_CACHE_MIB=str(args.cache),GGML_FPGA_PROFILE='0')
            key=f'{index}-'+('fpga' if use else 'cpu')
            for m in (32,64,96,128,256,512):
                for profile in (False,True):
                    prefix=args.out/f'{key}-{m}-{int(profile)}'
                    env['GGML_FPGA_PROFILE']=str(int(profile))
                    group=measure(args,prefix,model,m,use,profile,env,power)
                    if profile and use:
                        group[0].update(errors(args.out/f'{index}-cpu-{m}-1.f32',prefix.with_suffix('.f32')))
                    record_pair(results,group,env,args.mode,use)
                    save(args.out/'runs',results)
            env['GGML_FPGA_PROFILE']='0'
            common=['-m',str(model),'-t',str(args.threads),'-ngl','0','-b','512','-ub','512']
            if args.bench:
                cmd=[str(args.bin/'llama-bench'),*common,'--repack','0','-p','32,64,96,128,256,512',
                     '-n',str(args.decode),'-r',str(args.repeats),'-o','jsonl']
                (args.out/f'{key}-bench-command.json').write_text(json.dumps(cmd))
                with (args.out/f'{key}-bench.jsonl').open('w') as file:
                    subprocess.run(cmd,env=env,stdout=file,check=True)
            if args.corpus:
                cmd=[str(args.bin/'llama-perplexity'),*common,'--no-repack','-c','512','-f',str(args.corpus)]
                env['GGML_FPGA_PROFILE']=str(int(use))
                log=subprocess.check_output(cmd,env=env,text=True,stderr=subprocess.STDOUT)
                (args.out/f'{key}-ppl.log').write_text(log)
                ppl=re.search(r'Final estimate: PPL = ([0-9.]+)',log)
                if not ppl or (use and not re.search(r'"jobs":[1-9]',log)):
                    raise RuntimeError('Missing perplexity or FPGA coverage')
                save(args.out/f'{key}-ppl',[dict(command=cmd,ppl=float(ppl.group(1)))])
if __name__=='__main__':
    main()
