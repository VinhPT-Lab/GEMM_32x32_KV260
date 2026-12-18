"""Abstract SRAM and pad views for the GEMM32 chip on GPDK045, plus tech.tcl for the Tcl flows.

python3 abstract/gen.py OUT_DIR STD_LEF SS_LIB TT_LIB FF_LIB [GIO_LEF]
Env ROW_MACRO=<row out/macro.txt>: RAM shapes fill the floorplan around that row (see fit_shapes).

- Reads the standard-cell LEF (site, routing layers, filler/decap/ICG/tie cell names) and the
  three .lib headers (units, operating conditions), so the abstracts match the kit.
- SRAM size and timing are ASSUMPTIONS (no 45nm memory compiler on the server): area per bit
  SRAM_DENSITY, clock-to-Q and setup below. Change them here, nowhere else.
- Pads: if GIO_LEF (Cadence giolib045) is given its real pad sizes are used, else abstract pads
  with the same cell and pin names (PADDI: PAD->Y, PADDO: A->PAD) are written.
"""
import math, os, re, sys

# OpenRAM 1.2.48, FreePDK45, 1rw1r, incl. supply ring (18/12/2026): 64x256 254.0x240.0 um, 64x512 415.9x247.9 um.
# Env SRAM_UM2_PER_BIT overrides both (1.20 = commercial-like lower bound).
SRAM_DENSITY = {'GEMM_RAM_64X512': 3.15, 'GEMM_RAM_64X256': 3.72, 'GEMM_RAM_64X256W': 3.72}
if os.environ.get('SRAM_UM2_PER_BIT'):
    SRAM_DENSITY = dict.fromkeys(SRAM_DENSITY, float(os.environ['SRAM_UM2_PER_BIT']))
# fixed side (um) before the row is built; fit_shapes() replaces them once it is (ROW_MACRO).
# 64X512: 4 feature RAMs stacked left of the array; 64X256: CFG(acc_rams) accumulator RAMs side by side under it (V2.1: 16);
# 64X256W: 4 weight RAMs side by side above it (254 = measured OpenRAM macro)
SRAM_SHAPE = {'GEMM_RAM_64X512': ('h', 280.0), 'GEMM_RAM_64X256': ('w', 85.0), 'GEMM_RAM_64X256W': ('w', 254.0)}
SRAM_AW = {'GEMM_RAM_64X512': 9, 'GEMM_RAM_64X256': 8, 'GEMM_RAM_64X256W': 8}
SRAM_SS = dict(clk_q=1.20, setup=0.25, hold=0.05, period=2.5, tran=0.15, cap=0.005, leak_nw=20000.0)
PAD_W, PAD_H, CORNER = 60.0, 150.0, 150.0                               # abstract pad sizes, assumption
PAD_SS = dict(in_delay=0.60, out_delay=1.50, tran=0.20, cap=0.010)
SCALE = {'ss': 1.0, 'tt': 0.75, 'ff': 0.55}                             # timing scale per corner

def shape(area, side, v, sw, sh):
    """Macro (w, h) on the site grid. The fixed side is rounded down, so N macros never exceed the span."""
    if side == 'h':
        h = math.floor(v/sh + 1e-6)*sh; w = math.ceil(area/h/sw - 1e-6)*sw
    else:
        w = math.floor(v/sw + 1e-6)*sw
    return w, math.ceil(area/w/sh - 1e-6)*sh

def fit_shapes(row_txt, sw, sh, area):
    """Shapes that fill scripts/plan.tcl's floorplan around the built row, so no corner is left empty:
    weight RAMs cover the array top, the feature column reaches the weight RAM top, the accumulator
    row reaches the array right edge. Same formulas as plan.tcl, with the cell band under the array at
    its minimum (CFG(deskew_min)); a larger band only leaves a small gap at the top left."""
    kv = dict(l.strip().split('=', 1) for l in open(row_txt) if '=' in l)
    cfg = dict(re.findall(r'^set CFG\((\w+)\)\s+([0-9.]+)', open(os.path.join(os.path.dirname(os.path.abspath(__file__)),
               '..', 'scripts', 'chip_cfg.tcl'), encoding='utf-8').read(), re.M))
    W, H = float(kv['W']), float(kv['H'])
    G, GM, CH, D = (float(cfg[k]) for k in ('edge', 'halo', 'chan', 'deskew_min'))
    n = int(cfg['acc_rams'])
    Ha = 32*(round(H/sh) + 1)*sh - sh                                   # 32 rows at a pitch of rows+1 sites
    ww, wh = shape(area['GEMM_RAM_64X256W'], 'w', (W - 3*GM)/4, sw, sh)
    gap = math.ceil(GM/sh - 1e-6)*sh                                    # halo between stacked RAMs, on the grid
    fh = (D + Ha + GM + wh - sh - 3*gap)/4
    fw, _ = shape(area['GEMM_RAM_64X512'], 'h', fh, sw, sh)
    xa = math.ceil((G + fw + GM + CH)/sw - 1e-6)*sw                    # array left edge
    aw = (xa + W - G - (n - 1)*GM)/n
    return {'GEMM_RAM_64X512': ('h', fh), 'GEMM_RAM_64X256': ('w', aw), 'GEMM_RAM_64X256W': ('w', (W - 3*GM)/4)}

def tokens(path):
    with open(path, encoding='latin-1') as f:
        return re.sub(r'#.*', '', f.read()).replace(';', ' ; ').split()

def parse_lef(path):
    t = tokens(path); i = 0
    tech = {'layers': [], 'site': None, 'macros': {}}
    while i < len(t):
        w = t[i]
        if w == 'SITE' and t[i+2] != ';' and tech['site'] is None:
            name = t[i+1]; j = t.index('SIZE', i)
            if t.index('END', i) > j:
                tech['site'] = (name, float(t[j+1]), float(t[j+3]))
        if w == 'LAYER' and i+3 < len(t) and t[i+2] == 'TYPE' and t[i+3] == 'ROUTING':
            name = t[i+1]; end = t.index('END', i)
            while t[end+1] != name: end = t.index('END', end+1)
            body = t[i:end]; L = {'name': name}
            for k in ('DIRECTION', 'PITCH', 'WIDTH', 'OFFSET', 'SPACING'):
                if k in body:
                    v = body[body.index(k)+1]
                    L[k.lower()] = v if k == 'DIRECTION' else float(v)
            tech['layers'].append(L); i = end
        if w == 'MACRO':
            name = t[i+1]; end = i+2
            while not (t[end] == 'END' and t[end+1] == name): end += 1
            body = t[i:end]; m = {'class': '', 'size': (0.0, 0.0), 'pins': []}
            if 'CLASS' in body:
                c = body.index('CLASS'); m['class'] = ' '.join(body[c+1:body.index(';', c)])
            if 'SIZE' in body:
                s = body.index('SIZE'); m['size'] = (float(body[s+1]), float(body[s+3]))
            m['pins'] = [body[k+1] for k in range(len(body)-1) if body[k] == 'PIN']
            tech['macros'][name] = m; i = end
        i += 1
    return tech

def lib_header(path):
    """Units, nominal values and operating_conditions groups, copied verbatim."""
    with open(path, encoding='latin-1') as f:
        s = f.read(200000)
    keep = []
    for k in ('delay_model', 'time_unit', 'voltage_unit', 'current_unit', 'pulling_resistance_unit',
              'leakage_power_unit', 'nom_process', 'nom_temperature', 'nom_voltage',
              'default_operating_conditions'):
        m = re.search(r'^\s*%s\s*:\s*[^;]+;' % k, s, re.M)
        if m: keep.append(m.group(0).strip())
    m = re.search(r'^\s*capacitive_load_unit\s*\([^)]*\)\s*;', s, re.M)
    if m: keep.append(m.group(0).strip())
    for m in re.finditer(r'^\s*operating_conditions\s*\([^)]*\)\s*\{', s, re.M):
        depth, j = 1, m.end()
        while depth:
            depth += {'{': 1, '}': -1}.get(s[j], 0); j += 1
        keep.append(s[m.start():j].strip())
    unit = re.search(r'time_unit\s*:\s*"?1ns"?', s)
    cap = re.search(r'capacitive_load_unit\s*\(\s*1\s*,\s*pf\s*\)', s)
    if not unit or not cap:
        sys.exit('ERROR: %s does not use 1ns / 1pf units; scale SRAM_SS and PAD_SS first' % path)
    lk = re.search(r'leakage_power_unit\s*:\s*"?1(\w+)"?', s)
    return keep, {'pW': 1e-3, 'nW': 1.0, 'uW': 1e3, 'mW': 1e6}[lk.group(1) if lk else 'nW']

def table(name, v):
    return '%s(scalar) { values("%.4f"); }' % (name, v)

def arc(related, kind, d, tran=None):
    if kind in ('setup_rising', 'hold_rising'):
        body = table('rise_constraint', d) + ' ' + table('fall_constraint', d)
    else:
        body = table('cell_rise', d) + ' ' + table('cell_fall', d) + ' ' + \
               table('rise_transition', tran) + ' ' + table('fall_transition', tran)
    return 'timing() { related_pin : "%s"; timing_type : %s; %s }' % (related, kind, body)

def sram_lib(name, aw, area, k, leak_unit):
    p = {key: (v*k if key in ('clk_q', 'setup', 'hold', 'period', 'tran') else v) for key, v in SRAM_SS.items()}
    def bus(pin, width, direction, timings):
        return ('bus(%s) { bus_type : b%d; direction : %s; %s %s }'
                % (pin, width, direction, 'capacitance : %.4f;' % p['cap'] if direction == 'input' else '', ' '.join(timings)))
    ins = [arc('CLK', 'setup_rising', p['setup']), arc('CLK', 'hold_rising', p['hold'])]
    pins = ['pin(CLK) { direction : input; clock : true; capacitance : %.4f; min_period : %.4f; }' % (p['cap']*4, p['period'])]
    for s in ('WEN', 'REN'):
        pins.append('pin(%s) { direction : input; capacitance : %.4f; %s }' % (s, p['cap'], ' '.join(ins)))
    pins += [bus('WA', aw, 'input', ins), bus('RA', aw, 'input', ins), bus('D', 64, 'input', ins),
             bus('Q', 64, 'output', [arc('CLK', 'rising_edge', p['clk_q'], p['tran'])])]
    return ('cell(%s) { area : %.2f; dont_use : true; dont_touch : true; is_macro_cell : true; '
            'interface_timing : true; cell_leakage_power : %.2f;\n  %s\n}\n'
            % (name, area, p['leak_nw']*(area/40000.0)/leak_unit, '\n  '.join(pins)))

def pad_lib(k):
    p = {key: v*k for key, v in PAD_SS.items()}
    return ('cell(PADDI) { area : %.1f; pad_cell : true; dont_use : true; dont_touch : true;\n'
            '  pin(PAD) { direction : input; is_pad : true; capacitance : %.4f; }\n'
            '  pin(Y) { direction : output; function : "PAD"; %s }\n}\n'
            'cell(PADDO) { area : %.1f; pad_cell : true; dont_use : true; dont_touch : true;\n'
            '  pin(A) { direction : input; capacitance : %.4f; }\n'
            '  pin(PAD) { direction : output; is_pad : true; function : "A"; %s }\n}\n'
            % (PAD_W*PAD_H, p['cap'], arc('PAD', 'combinational', p['in_delay'], p['tran']),
               PAD_W*PAD_H, p['cap'], arc('A', 'combinational', p['out_delay'], p['tran'])))

def write_lib(path, libname, header, cells):
    with open(path, 'w') as f:
        f.write('/* abstract model written by gen.py: timing and area are assumptions */\n')
        f.write('library(%s) {\n  %s\n' % (libname, '\n  '.join(header)))
        for w in (8, 9, 64):
            f.write('  type(b%d) { base_type : array; data_type : bit; bit_width : %d; bit_from : %d; bit_to : 0; downto : true; }\n' % (w, w, w-1))
        f.write(cells + '}\n')

def rect(x1, y1, x2, y2):
    return 'RECT %.3f %.3f %.3f %.3f ;' % (x1, y1, x2, y2)

def lef_pin(name, direction, use, layer, r):
    return ('  PIN %s\n    DIRECTION %s ;\n    USE %s ;\n    PORT\n      LAYER %s ;\n        %s\n    END\n  END %s\n'
            % (name, direction, use, layer, r, name))

def sram_lef(name, aw, w, h, tech):
    lay = {L['name']: L for L in tech['layers']}
    m4 = tech['layers'][3]; pitch = m4['pitch']; pw = max(m4.get('width', 0.07), 0.07)
    names = ['CLK', 'WEN', 'REN'] + ['WA[%d]' % i for i in range(aw)] + ['RA[%d]' % i for i in range(aw)] + \
            ['D[%d]' % i for i in range(64)] + ['Q[%d]' % i for i in range(64)]
    step = 2*pitch
    if len(names)*step + 4 > w:
        sys.exit('ERROR: %s too narrow for %d pins' % (name, len(names)))
    x0 = round((w - len(names)*step)/2/pitch)*pitch + pitch/2
    out = ['MACRO %s\n  CLASS BLOCK ;\n  ORIGIN 0 0 ;\n  FOREIGN %s 0 0 ;\n  SIZE %.3f BY %.3f ;\n  SYMMETRY X Y R90 ;\n' % (name, name, w, h)]
    for i, n in enumerate(names):
        x = x0 + i*step
        out.append(lef_pin(n, 'OUTPUT' if n.startswith('Q') else 'INPUT', 'CLOCK' if n == 'CLK' else 'SIGNAL',
                           m4['name'], rect(x-pw/2, h-0.6, x+pw/2, h)))
    # PG: vertical stripes on the 4th routing layer every 20 um, below the pin band
    xs = []
    for net in ('VDD', 'VSS'):
        rs = []
        for k in range(int((w-6)//20)+1):
            x = 3 + k*20 + (0 if net == 'VDD' else 10)
            if x + 1.0 < w - 1: rs.append(rect(x, 1.0, x+1.0, h-3.0)); xs.append(x)
        out.append('  PIN %s\n    DIRECTION INOUT ;\n    USE %s ;\n    PORT\n      LAYER %s ;\n        %s\n    END\n  END %s\n'
                   % (net, 'POWER' if net == 'VDD' else 'GROUND', m4['name'], '\n        '.join(rs), net))
    obs = ['  OBS']
    for L in tech['layers'][:3]: obs.append('    LAYER %s ;\n      %s' % (L['name'], rect(0, 0, w, h)))
    # 4th layer: blocked except the PG stripes (chip straps drop vias on them) and the pin band
    cut, a = [rect(0, 0, w, 0.7)], 0.0
    for x in sorted(xs) + [w + 0.3]:
        if x - 0.3 - a > 0.1: cut.append(rect(a, 0, x - 0.3, h-2.0))
        a = x + 1.3
    obs.append('    LAYER %s ;\n      %s' % (m4['name'], '\n      '.join(cut)))
    out.append('\n'.join(obs) + '\n  END\nEND %s\n\n' % name)
    return ''.join(out)

def pad_lef(tech):
    top, sig = tech['layers'][-1]['name'], tech['layers'][2]['name']
    obs_layers = [L['name'] for L in tech['layers'][:-2]]
    def obs(w, h, cut):
        return '  OBS\n' + ''.join('    LAYER %s ;\n      %s\n' % (n, rect(0, 0, w, h-cut)) for n in obs_layers) + '  END\n'
    def macro(name, cls, w, h, pins, cut=2.0):
        return ('MACRO %s\n  CLASS %s ;\n  ORIGIN 0 0 ;\n  FOREIGN %s 0 0 ;\n  SIZE %.3f BY %.3f ;\n  SYMMETRY X Y R90 ;\n%s%sEND %s\n\n'
                % (name, cls, name, w, h, ''.join(pins), obs(w, h, cut), name))
    bond = rect(5, 5, PAD_W-5, 55)
    core = rect(PAD_W/2-0.2, PAD_H-1.0, PAD_W/2+0.2, PAD_H)
    s = macro('PADDI', 'PAD INPUT', PAD_W, PAD_H, [lef_pin('PAD', 'INPUT', 'SIGNAL', top, bond), lef_pin('Y', 'OUTPUT', 'SIGNAL', sig, core)])
    s += macro('PADDO', 'PAD OUTPUT', PAD_W, PAD_H, [lef_pin('A', 'INPUT', 'SIGNAL', sig, core), lef_pin('PAD', 'OUTPUT', 'SIGNAL', top, bond)])
    for name, net, use in (('PADVDD', 'VDD', 'POWER'), ('PADVSS', 'VSS', 'GROUND')):
        # core-side power pin on the two top layers, where the core ring is drawn
        pins = ''.join(lef_pin(net, 'INOUT', use, L['name'], rect(5, PAD_H-12, PAD_W-5, PAD_H)) for L in tech['layers'][-2:])
        s += macro(name, 'PAD POWER', PAD_W, PAD_H, [pins], cut=14.0)
    for name in ('PADVDDIOR', 'PADVSSIOR'):
        s += macro(name, 'PAD POWER', PAD_W, PAD_H, [])
    s += macro('padIORINGCORNER', 'ENDCAP BOTTOMLEFT', CORNER, CORNER, [])
    for wd in (10, 5, 1):
        s += macro('padIORINGFEED%d' % wd, 'PAD SPACER', wd, PAD_H, [])
    return s

def pick(macros, pat, cls=None):
    r = [n for n, m in macros.items() if re.match(pat, n) and (cls is None or m['class'].startswith(cls))]
    return sorted(r, key=lambda n: -macros[n]['size'][0])

def main():
    if len(sys.argv) < 6:
        sys.exit(__doc__)
    out, std_lef, libs = sys.argv[1], sys.argv[2], dict(zip(('ss', 'tt', 'ff'), sys.argv[3:6]))
    gio = sys.argv[6] if len(sys.argv) > 6 and sys.argv[6] else ''
    os.makedirs(out, exist_ok=True)
    tech = parse_lef(std_lef)
    if not tech['site'] or len(tech['layers']) < 6:
        sys.exit('ERROR: %s has no SITE or fewer than 6 routing layers' % std_lef)
    dirs = [L.get('direction', '?')[0] for L in tech['layers']]
    if any(dirs[i] == dirs[i+1] for i in range(len(dirs)-1)):
        sys.exit('ERROR: routing layer directions do not alternate: %s' % dirs)
    sw, sh = tech['site'][1], tech['site'][2]
    area = {n: 64*(1 << aw)*SRAM_DENSITY[n] for n, aw in SRAM_AW.items()}
    shapes = fit_shapes(os.environ['ROW_MACRO'], sw, sh, area) if os.environ.get('ROW_MACRO') else SRAM_SHAPE
    rams = {n: (aw,) + shape(area[n], *shapes[n], sw, sh) for n, aw in SRAM_AW.items()}
    print('RAM shapes (w x h um): ' + ', '.join('%s %.1f x %.1f' % (n, w, h) for n, (_, w, h) in rams.items()))
    with open(os.path.join(out, 'sram.lef'), 'w') as f:
        f.write('VERSION 5.8 ;\nBUSBITCHARS "[]" ;\nDIVIDERCHAR "/" ;\n\n')
        for name, (aw, w, h) in rams.items(): f.write(sram_lef(name, aw, w, h, tech))
        f.write('END LIBRARY\n')
    pads = parse_lef(gio)['macros'] if gio else None
    if pads is None:
        with open(os.path.join(out, 'pads.lef'), 'w') as f:
            f.write('VERSION 5.8 ;\nBUSBITCHARS "[]" ;\nDIVIDERCHAR "/" ;\n\n' + pad_lef(tech) + 'END LIBRARY\n')
        pads = parse_lef(os.path.join(out, 'pads.lef'))['macros']
    for n, pins in (('PADDI', {'PAD', 'Y'}), ('PADDO', {'A', 'PAD'})):
        if n not in pads or not pins <= set(pads[n]['pins']):
            sys.exit('ERROR: pad library has no %s with pins %s (RTL rtl/gemm_chip.v uses these names)' % (n, sorted(pins)))
    for corner, lib in libs.items():
        header, leak = lib_header(lib)
        cells = ''.join(sram_lib(n, aw, w*h, SCALE[corner], leak) for n, (aw, w, h) in rams.items())
        write_lib(os.path.join(out, 'sram_%s.lib' % corner), 'gemm_sram_%s' % corner, header, cells)
        write_lib(os.path.join(out, 'pads_%s.lib' % corner), 'gemm_pads_%s' % corner, header, pad_lib(SCALE[corner]))
    std = tech['macros']
    def need(kind, names):
        if not names: sys.exit('ERROR: no %s cell found in %s' % (kind, std_lef))
        return names
    corner = pick(pads, r'.*', 'ENDCAP') or pick(pads, r'(?i).*corner')
    with open(os.path.join(out, 'tech.tcl'), 'w') as f:
        w = lambda k, v: f.write('set %s {%s}\n' % (k, v))
        w('TECH(site)', tech['site'][0]); w('TECH(site_w)', tech['site'][1]); w('TECH(site_h)', tech['site'][2])
        w('TECH(layers)', ' '.join(L['name'] for L in tech['layers']))
        for L in tech['layers']:
            n = L['name']
            w('TECH(dir,%s)' % n, L.get('direction', '?')[0]); w('TECH(pitch,%s)' % n, L.get('pitch', 0.2))
            w('TECH(width,%s)' % n, L.get('width', 0.1)); w('TECH(offset,%s)' % n, L.get('offset', L.get('pitch', 0.2)/2))
        w('CELLS(filler)', ' '.join(need('filler', pick(std, r'(?i)^FILL\d*$'))))
        w('CELLS(decap)', ' '.join(pick(std, r'(?i)^DECAP')))
        w('CELLS(icg)', ' '.join(pick(std, r'(?i)^(TLATNTSCA|ICG|CKLNQ)')[-1:]))
        w('CELLS(antenna)', ' '.join(pick(std, r'(?i)^ANTENNA')[:1]))
        w('CELLS(tie)', ' '.join(need('tie', pick(std, r'(?i)^TIE(HI|LO)'))))
        w('CELLS(clkbuf)', ' '.join(pick(std, r'(?i)^CLKBUFX')))
        w('CELLS(clkinv)', ' '.join(pick(std, r'(?i)^CLKINVX')))
        for name, (aw, wd, h) in rams.items(): w('RAM(%s)' % name, '%.3f %.3f' % (wd, h))
        w('PAD(in)', 'PADDI'); w('PAD(out)', 'PADDO')
        w('PAD(w)', pads['PADDI']['size'][0]); w('PAD(h)', pads['PADDI']['size'][1])
        for k, pat in (('vdd', r'^PADVDD$'), ('vss', r'^PADVSS$'), ('vddio', r'^PADVDDIOR?$'), ('vssio', r'^PADVSSIOR?$')):
            w('PAD(%s)' % k, need('pad ' + k, pick(pads, pat))[0])
        w('PAD(corner)', need('pad corner', corner)[0]); w('PAD(corner_s)', pads[corner[0]]['size'][0])
        w('PAD(fill)', ' '.join(pick(pads, r'.*', 'PAD SPACER')))
        w('PAD(abstract)', 0 if gio else 1)
    print('gen.py: wrote %s (site %s, %d layers, pads %s)' % (out, tech['site'][0], len(tech['layers']), 'giolib045' if gio else 'abstract'))

if __name__ == '__main__':
    main()
