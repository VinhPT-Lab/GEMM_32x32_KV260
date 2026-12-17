"""Read-only offline merge test on the board. Does not load PL, overlay or module."""
from pathlib import Path
import json
import subprocess
import sys
import tempfile
import hashlib,struct
WORDS = lambda *v: struct.pack('>'+str(len(v))+'I', *v)


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def string(s):
    return s.encode('ascii') + b'\0'


def padded(data):
    return data + bytes(-len(data) % 4)


def decode(data):
    magic, total, pos, names, reserve, version, last, _, nsize, size = struct.unpack('>10I', data[:40])
    assert magic == 0xd00dfeed and total == len(data) and version == 17 and last == 16
    assert 40 <= reserve <= pos-16 and pos+size <= names and names+nsize <= total
    while reserve+16 <= pos and data[reserve:reserve+16] != bytes(16):
        reserve += 16
    assert reserve+16 <= pos
    end = pos+size
    tree = {}
    stack = [tree]
    while pos < end:
        op, = struct.unpack_from('>I', data, pos)
        pos += 4
        if op == 1:
            stop = data.index(0, pos)
            name = data[pos:stop].decode()
            assert name not in stack[-1]
            stack[-1][name] = {}
            stack.append(stack[-1][name])
            pos = (stop+4) & ~3
        elif op == 2:
            stack.pop()
        elif op == 3:
            length, offset = struct.unpack_from('>II', data, pos)
            pos += 8
            assert offset < nsize and pos+length <= end
            key = data[names+offset:data.index(0,names+offset)].decode()
            assert key not in stack[-1]
            stack[-1][key] = data[pos:pos+length]
            pos = (pos+length+3) & ~3
        elif op == 4:
            continue
        elif op == 9:
            assert len(stack) == 1 and pos == end
            return tree['']
        else:
            raise ValueError(op)
    raise ValueError('missing FDT_END')




def run(*args):
    return subprocess.check_output([str(x) for x in args])

def check(mode, base_file=None):
    folder = Path(__file__).resolve().parent/{'v21':'V2_1','mem_opt':'MEM_OPT'}[mode]
    ident = json.loads((folder/'identity.json').read_text())
    assert ident['mode']==mode
    for line in (folder/'SHA256SUMS').read_text().splitlines():
        h, name = line.split('  ',1)
        assert digest(folder/name)==h, name
    app = folder/'app'
    stem = 'pl_overlay_'+mode
    dtbo = app/(stem+'.dtbo')
    blob = decode(dtbo.read_bytes())
    assert decode(run('dtc','-@','-I','dts','-O','dtb',app/(stem+'.dts')))==blob
    assert blob['fragment@0']['__overlay__']['firmware-name']==string(ident['firmware_name'])
    node = ('gemm-mem-opt' if mode=='mem_opt' else 'gemm-v21')+'@a0000000'
    expected = blob['fragment@1']['__overlay__'][node]
    assert expected['compatible']==string(ident['compatible'])
    print('PASS checksums and independent dtc round-trip')
    with tempfile.TemporaryDirectory() as tmp:
        base = Path(tmp)/'base.dtb'
        merged = Path(tmp)/'merged.dtb'
        if base_file:
            base.write_bytes(Path(base_file).read_bytes())
        else:
            run('dtc','-q','-I','fs','-O','dtb','-o',base,'/sys/firmware/devicetree/base')
        def prop(path,key):
            return run('fdtget','-t','s',base,path,key).decode().strip()
        for key in ['#address-cells','#size-cells']:
            assert run('fdtget','-t','u',base,'/',key).strip()==b'2'
        region=prop('/__symbols__','fpga_full')
        clock=prop('/__symbols__','zynqmp_clk')
        assert run('fdtget','-t','u',base,clock,'#clock-cells').strip()==b'1'
        # Reject active owners with direct physical addresses. Translated buses
        # and non-DT owners require a separate board resource audit.
        tree=decode(base.read_bytes())
        def visit(t,path,ac,sc):
            if t.get('status',string('okay')) not in (string('okay'),string('ok')):
                return
            if t.get('compatible',b'').startswith(b'vinhpt,kv260-gemm-'):
                raise ValueError('existing accelerator '+path)
            raw=t.get('reg',b'')
            if raw and ac in (1,2) and sc in (1,2):
                step=4*(ac+sc)
                for i in range(0,len(raw)-step+1,step):
                    addr=int.from_bytes(raw[i:i+4*ac],'big')
                    size=int.from_bytes(raw[i+4*ac:i+step],'big')
                    if addr < 0xa0040000 and addr+size > 0xa0000000:
                        raise ValueError('check overlapping resource '+path)
            for k,v in t.items():
                if isinstance(v,dict):
                    visit(v,path+'/'+k,int.from_bytes(t.get('#address-cells',WORDS(2)),'big'),
                          int.from_bytes(t.get('#size-cells',WORDS(1)),'big'))
        visit(tree,'',2,2)
        run('fdtoverlay','-i',base,'-o',merged,dtbo)
        result=decode(merged.read_bytes())
        for key in ('compatible','reg','reg-names','status','clock-names'):
            assert result[node][key]==expected[key]
        assert result[node]['clocks']==WORDS(int(run('fdtget','-t','u',base,clock,'phandle')),71)
        assert run('fdtget','-t','s',merged,region,'firmware-name').decode().strip()==ident['firmware_name']
    print('PASS offline merge only')
    if not ident['firmware_sha256']:
        raise SystemExit('BLOCKED: missing verified firmware')
    assert digest(app/ident['firmware_name'])==ident['firmware_sha256']
    print('PASS firmware file. Live identity and exclusive ownership still require board verification.')

if __name__=='__main__':
    if not __debug__ or len(sys.argv) not in (2,3) or sys.argv[1] not in ('v21','mem_opt'):
        raise SystemExit('Usage: python3 preflight.py v21|mem_opt [base.dtb]')
    check(*sys.argv[1:])
