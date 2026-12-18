"""row_ok.py RUN_DIR - exit 0 if a hardened row is usable by the chip, else print why and exit 1.
Usable = signoff setup/hold slack >= 0 in every view, 0 DRC, 0 antenna, LEF + 3 libs + macro.txt written."""
import os, sys

def kv(path):
    d = {}
    if os.path.exists(path):
        for l in open(path):
            if '=' in l:
                k, v = l.strip().split('=', 1); d[k] = v
    return d

def check(run):
    m, c = kv(os.path.join(run, 'metrics', 'signoff.txt')), kv(os.path.join(run, 'metrics', 'signoff_checks.txt'))
    why = []
    for k in ('wns_setup_ss', 'wns_setup_tt', 'wns_hold_tt', 'wns_hold_ff'):
        try:
            if float(m[k]) < 0: why.append('%s=%s' % (k, m[k]))
        except (KeyError, ValueError):
            why.append('%s missing' % k)
    for k in ('drc_markers', 'antenna_markers'):
        if c.get(k) != '0': why.append('%s=%s' % (k, c.get(k, 'missing')))
    out = os.path.join(run, 'out')
    for f in ['ProcessingElementRow.lef', 'macro.txt'] + ['ProcessingElementRow_%s.lib' % v for v in ('ss', 'tt', 'ff')]:
        if not os.path.exists(os.path.join(out, f)): why.append('no out/' + f)
    return why

if __name__ == '__main__':
    why = check(sys.argv[1])
    print('ROW OK' if not why else 'ROW FAIL: ' + ', '.join(why))
    sys.exit(1 if why else 0)
