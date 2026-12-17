import array
from pathlib import Path
import tempfile
from benchmark import summarize, sensor, derive, errors, save, sample, record_pair

with tempfile.TemporaryDirectory() as directory:
    p=Path(directory)
    power=p/'power1_input'
    power.write_text('2500000')
    (p/'name').write_text('ina226')
    try:
        sensor(power)
        raise AssertionError('wrong sensor accepted')
    except ValueError:
        pass
    (p/'name').write_text('ina260')
    assert sensor(power)==power.resolve()
    frames=[dict(ns=t*10**9,power_uW=t*1000000,cpu=[t*100,t*20],cpu0=[t*50,t*25],
                 VmRSS=t*1000,MemAvailable=10000-t*100) for t in range(5)]
    stats=summarize(frames,500000000,3500000000,3)
    assert stats['energy_J']==6 and stats['J_per_token']==2 and stats['avg_W']==2
    assert stats['cpu_busy_pct']==80 and stats['cpu0_busy_pct']==50
    assert summarize(frames,1,999,3)['energy_J'] is None
    frames[2]['power_uW']=None
    assert summarize(frames,1,3500000000,3)['avg_W'] is None
    save(p/'phase',[stats])
    for i in (1,2):
        (p/str(i)).write_bytes(array.array('f',[i,0]).tobytes())
    assert errors(p/'1',p/'2')['nmse']==1
    report=derive(dict(useful=512,physical=1024,hits=2,misses=2,feature=32,weight=64,output=128,
                       job=32,total=128,shapes_mkn=[[160,65,129,1]]),1024)
    assert report['effective_GOPS']==8 and report['offloaded_ratio']==0.5 and len(report['tiles'])==4
    assert report['weight_effective_GB_s']==2 and report['tiles'][0]['chunks']==2
    legacy=derive(dict(report,mode='mem_opt',checked=200,clipped=1),1024)
    assert legacy['tiles']==[] and legacy['verified_clip_rate']==.005
    for variant in ('mem_opt','v21'):
        runs=[]
        for use in (False,True):
            rate=4 if use else 2
            env=dict(GGML_FPGA_MODE=variant if use else 'off')
            record_pair(runs,[dict(model='model',m=64,run=0,profile=False,fpga=use,
                                    prefill_tokens_s=rate,decode_tokens_s=rate,request_tokens_s=rate,
                                    ttft_s=1/rate,latency_s=2/rate)],env,variant,use)
        assert runs[0]['mode']=='off' and runs[1]['mode']==variant
        assert runs[1]['prefill_speedup']==runs[1]['latency_s_speedup']==2
        save(p/variant,runs)
print('PASS metrics fixtures')
