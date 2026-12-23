# Ve day that tu DEF: 1 anh ca chip + 3 anh can canh. Chi dung thu vien chuan Python 3, khong can cai gi.
# python3 tools/ve_day/ve_day.py thu/pad2.def runs/out/gemm_io.def thu/day   (tao san thu muc thu/day)
#   file 1: DEF ban co vong pad (dai nguon); file 2: DEF cua loi, lay day tu day khi file 1 khong co muc NETS
#   day_pad.txt nam canh file 1 (tu day_pad.tcl): day noi pad voi loi. Le quanh loi 340 um = PAD_OFFSET.
import sys, re, mmap, os, zlib, struct
from array import array
from multiprocessing import Pool
MAU = [(70,84,170),(76,120,255),(255,72,96),(48,214,150),(255,172,40),(176,104,255),(40,200,255),(255,112,200),(246,236,96),(255,255,255)]
NEN = (8,12,22); DONG = (196,128,72); NCPU = 8
PT = re.compile(rb'\(\s*(-?\d+|\*)\s+(-?\d+|\*)(?:\s+-?\d+)?\s*\)|\bVIA(\d)(\d)')
KW = re.compile(rb'(?:ROUTED|NEW|FIXED|COVER|RECT)\s+M(\d|RDL)\s*(\d+)?')

def doc(a):
    f, b, e, pg, ox, oy = a; out = array('i')
    with open(f, 'rb') as h:
        h.seek(b); t = h.read(e-b)
    lay = 0; w = 0; px = py = None
    for l in t.split(b'\n'):
        m = KW.search(l)
        if m:
            lay = 0 if m.group(1) == b'RDL' else int(m.group(1)); w = int(m.group(2) or 0); px = py = None
        elif l.lstrip()[:1] != b'(': continue
        p = PT.findall(l)
        if not p: continue
        if b'RECT M' in l and len(p) == 2:
            out.extend((lay, 0, int(p[0][0])-ox, int(p[0][1])-oy, int(p[1][0])-ox, int(p[1][1])-oy, 1)); continue
        for x, y, v1, v2 in p:
            if v1:   # via: phan day sau no nam o lop ben kia
                if pg == 0 and px is not None: out.extend((lay, -1, px, py, px, py, 0))
                v1 = int(v1); v2 = int(v2); lay = v2 if lay == v1 else v1; continue
            x = px if x == b'*' else int(x)-ox; y = py if y == b'*' else int(y)-oy
            if x is None or y is None: break
            if px is not None and (x != px or y != py): out.extend((lay, w, min(px,x), min(py,y), max(px,x), max(py,y), pg))
            px = x; py = y
    return out.tobytes()

def ve(a):
    f, u, x0, y1, s, W, r0, r1, can, core = a   # goc tren trai (x0,y1) um, s diem anh/um, hang r0..r1
    d = array('i'); d.frombytes(open(f, 'rb').read())
    buf = bytearray(bytes(NEN)*(W*(r1-r0))); k = 1.0/u; lop = [[] for _ in range(11)]
    for i in range(0, len(d), 7):
        L, w, a0, b0, a1, b1, pg = d[i:i+7]
        if w < 0 and can == 0: continue
        a0 *= k; a1 *= k; b0 *= k; b1 *= k
        if pg == 1:
            cx = (a0+a1)/2; cy = (b0+b1)/2
            if -1 < cx < core[0]+1 and -1 < cy < core[1]+1: continue   # luoi nguon trong loi se che het day
        h = w*k/2 if w > 0 else (0.045 if w < 0 else 0.028)
        if w >= 0 and w*k > 0 and pg == 1:
            if a1-a0 > b1-b0: b0 -= h; b1 += h
            else: a0 -= h; a1 += h
        elif pg == 0: a0 -= h; a1 += h; b0 -= h; b1 += h
        X0 = int((a0-x0)*s); X1 = max(X0+1, int((a1-x0)*s+.5)); Y0 = int((y1-b1)*s); Y1 = max(Y0+1, int((y1-b0)*s+.5))
        if can == 0 and pg == 0:
            if X1-X0 > Y1-Y0: Y1 = Y0+1
            else: X1 = X0+1
        X0 = max(X0, 0); X1 = min(X1, W); Y0 = max(Y0, r0); Y1 = min(Y1, r1)
        if X0 >= X1 or Y0 >= Y1: continue
        lop[10 if w < 0 else L].append((X0, X1, Y0-r0, Y1-r0, pg))
    for L in list(range(1, 10))+[0, 10]:
        al = 0.95 if L == 10 else (0.72 if can else (0.2 if L < 6 else 0.32))
        for X0, X1, Y0, Y1, pg in lop[L]:
            c = (225,232,245) if L == 10 else (DONG if pg == 1 else MAU[L]); q = (al, 0.45, 0.8)[pg]
            tb = TB(c, q)
            for y in range(Y0, Y1):
                o = (y*W+X0)*3; e = (y*W+X1)*3
                for j in (0, 1, 2): buf[o+j:e:3] = buf[o+j:e:3].translate(tb[j])
    return bytes(buf)

_T = {}
def TB(c, q):
    if (c, q) not in _T: _T[c, q] = [bytes(int(v+(c[j]-v)*q) for v in range(256)) for j in range(3)]
    return _T[c, q]

def png(ten, W, H, rows):
    ch = lambda n, d: struct.pack('>I', len(d))+n+d+struct.pack('>I', zlib.crc32(n+d))
    q = bytes(v & 0xF8 for v in range(256)); z = zlib.compressobj(6); o = []
    for y in range(H): o.append(z.compress(b'\0'+rows[y*W*3:(y+1)*W*3].translate(q)))
    o.append(z.flush())
    with open(ten, 'wb') as f: f.write(b'\x89PNG\r\n\x1a\n'+ch(b'IHDR', struct.pack('>IIBBBBB', W, H, 8, 2, 0, 0, 0))+ch(b'IDAT', b''.join(o))+ch(b'IEND', b''))
    print('KQ %s %dx%d %.1f MB' % (ten, W, H, os.path.getsize(ten)/1e6)); sys.stdout.flush()

def mo(f):   # -> don vi, goc loi, kich thuoc, vi tri hai muc day
    with open(f, 'rb') as h:
        m = mmap.mmap(h.fileno(), 0, access=mmap.ACCESS_READ)
        u = int(re.search(rb'UNITS DISTANCE MICRONS (\d+)', m[:20000]).group(1))
        i = m.find(b'DIEAREA'); die = [int(v) for v in re.findall(rb'-?\d+', m[i:m.find(b';', i)])]
        X, Y = die[0::2], die[1::2]; dx = (max(X)-min(X))/u; dy = (max(Y)-min(Y))/u; g = 340 if dx > 2500 else 0
        muc = {}
        for ten in (b'SPECIALNETS', b'NETS'):
            b = m.find(b'\n'+ten+b' '); e = m.find(b'\nEND '+ten, b)
            if b < 0 or e < 0: print('KQ LOI', f, 'khong co muc', ten); muc[ten] = []; continue
            n = 1 if ten[0:1] == b'S' else NCPU; c = [b+1]
            for j in range(1, n): c.append(m.find(b'\n', b+(e-b)*j//n)+1)
            c.append(e); muc[ten] = [(f, c[j], c[j+1], 1 if n == 1 else 0, min(X)+g*u, min(Y)+g*u) for j in range(n)]
        m.close()
    return u, dx, dy, muc

def main():
    pad, loi, ra = sys.argv[1:4]
    u, dx, dy, muc = mo(pad); core = (dx-680, dy-680)
    print('KQ die %.1f x %.1f um' % (dx, dy)); sys.stdout.flush()
    with Pool(NCPU) as p:
        day = p.map(doc, muc[b'NETS'], 1); n = sum(map(len, day))//28
        print('KQ %s co %d doan day tin hieu va via' % (pad, n)); sys.stdout.flush()
        if n < 1000000:
            u2, a, b, muc2 = mo(loi)
            if u2 != u or abs(a-core[0]) > 1 or abs(b-core[1]) > 1: print('KQ LOI hai file khong cung loi', u, u2, a, b, core); sys.exit(1)
            day += p.map(doc, muc2[b'NETS'], 1); print('KQ lay day trong loi tu %s: %d' % (loi, sum(map(len, day))//28)); sys.stdout.flush()
        day += p.map(doc, muc[b'SPECIALNETS'], 1); t = os.path.join(os.path.dirname(pad), 'day_pad.txt'); q = array('i')
        if os.path.exists(t):
            for l in open(t):
                v = l.split()
                if len(v) == 5 and re.match(r'M\d$', v[0]): q.extend([int(v[0][1]), 0]+[int(float(z)*u) for z in v[1:]]+[2])
        print('KQ day noi pad tu %s: %d' % (t, len(q)//7)); day.append(q.tobytes()); tam = os.path.join(ra, 'day.bin')
        with open(tam, 'wb') as h:
            for k in day: h.write(k)
        del day; sys.stdout.flush()
        for ten, x0, y0, x1, y1, W in (('day_ca_chip', -340, -340, dx-340, dy-340, 3400), ('can_pad', -60, 1000, 20, 1080, 2400), ('can_logic', 500, 1100, 560, 1160, 2400), ('can_sram', 920, 1400, 980, 1460, 2400)):
            s = W/(x1-x0); H = int((y1-y0)*s+.5); can = 0 if ten == 'day_ca_chip' else 1
            r = [H*j//NCPU for j in range(NCPU+1)]
            png(os.path.join(ra, ten+'.png'), W, H, b''.join(p.map(ve, [(tam, u, x0, y1, s, W, r[j], r[j+1], can, core) for j in range(NCPU)], 1)))
        os.remove(tam)
    print('KQ VE XONG')
if __name__ == '__main__': main()
