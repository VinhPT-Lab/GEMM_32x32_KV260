#!/usr/bin/env python3
"""Gom metric của mọi thí nghiệm thành bảng so sánh.

Đọc runs/<exp>/metrics/*.txt (do Genus/Innovus ghi) và runs/<exp>/rpt/power_<stage>.rpt.
Ghi:
  results/metrics_all.csv   mọi giai đoạn của mọi thí nghiệm
  results/summary.csv       giai đoạn cuối (signoff, nếu chưa có thì giai đoạn muộn nhất)
  results/summary.md        bảng đọc nhanh, kèm % thay đổi so với base
Năng lượng: pJ/MAC = P_total[mW] x T_clk[ns] / MACS_PER_CYCLE  (mW x ns = pJ).
Cách dùng: python3 tools/collect_metrics.py <thư mục gói>
"""
import csv
import os
import re
import sys

ROOT = os.path.abspath(sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.path.dirname(__file__), ".."))
MACS_PER_CYCLE = 32
STAGE_ORDER = ["syn", "place", "cts", "route", "finish", "signoff"]
EXP_ORDER = ["base", "cg", "mbff", "mvt", "cts", "act", "dens", "decapir", "combo"]
NUM = r"([-+]?\d*\.?\d+(?:[eE][-+]?\d+)?)"


def read_kv(path):
    d = {}
    with open(path, encoding="utf-8", errors="replace") as f:
        for line in f:
            if "=" in line:
                k, v = line.rstrip("\n").split("=", 1)
                d[k.strip()] = v.strip()
    return d


def parse_power(path):
    """Báo cáo report_power của Innovus: tổng và nhóm clock/sequential, đổi về mW."""
    out = {}
    if not path or not os.path.exists(path):
        return out
    txt = open(path, encoding="utf-8", errors="replace").read()
    scale = 1.0
    m = re.search(r"Power Units\s*=\s*1\s*([munp]?W)", txt)
    if m:
        scale = {"W": 1e3, "mW": 1.0, "uW": 1e-3, "nW": 1e-6, "pW": 1e-9}[m.group(1)]
    for key, pat in [("p_internal", r"Total Internal Power:\s*" + NUM),
                     ("p_switching", r"Total Switching Power:\s*" + NUM),
                     ("p_leakage", r"Total Leakage Power:\s*" + NUM),
                     ("p_total", r"Total Power:\s*" + NUM)]:
        m = re.search(pat, txt)
        if m:
            out[key] = float(m.group(1)) * scale
    clk = 0.0
    found = False
    for grp in [r"Clock \(Combinational\)", r"Clock \(Sequential\)"]:
        m = re.search(grp + r"\s+" + NUM + r"\s+" + NUM + r"\s+" + NUM + r"\s+" + NUM, txt)
        if m:
            clk += float(m.group(4)) * scale
            found = True
    if found:
        out["p_clock"] = clk
    m = re.search(r"^\s*Sequential\s+" + NUM + r"\s+" + NUM + r"\s+" + NUM + r"\s+" + NUM, txt, re.M)
    if m:
        out["p_sequential"] = float(m.group(4)) * scale
    return out


def parse_genus(rptdir, design="ProcessingElementRow"):
    out = {}
    p = os.path.join(rptdir, "syn_area.rpt")
    if os.path.exists(p):
        for line in open(p, encoding="utf-8", errors="replace"):
            if line.strip().startswith(design):
                nums = re.findall(NUM, line[len(line) - len(line.lstrip()) + len(design):])
                if len(nums) >= 2:
                    out["syn_cells"], out["syn_cell_area"] = nums[0], nums[1]
                break
    p = os.path.join(rptdir, "syn_timing.rpt")
    if os.path.exists(p):
        m = re.search(r"Slack:?=?\s*" + NUM, open(p, encoding="utf-8", errors="replace").read())
        if m:
            out["syn_slack_ps_or_ns"] = m.group(1)
    p = os.path.join(rptdir, "syn_clock_gating.rpt")
    if os.path.exists(p):
        m = re.search(r"Gated Flip-flops\s*\|?\s*(\d+)", open(p, encoding="utf-8", errors="replace").read())
        if m:
            out["syn_gated_flops"] = m.group(1)
    return out


def fnum(x):
    try:
        return float(x)
    except (TypeError, ValueError):
        return None


rows = []
runs = os.path.join(ROOT, "runs")
# runs/<pdk>/<exp>/metrics
run_dirs = []
for pdk in sorted(os.listdir(runs)) if os.path.isdir(runs) else []:
    for exp in sorted(os.listdir(os.path.join(runs, pdk))) if os.path.isdir(os.path.join(runs, pdk)) else []:
        run_dirs.append((pdk, exp, os.path.join(runs, pdk, exp)))
for pdk, exp, rdir in run_dirs:
    mdir = os.path.join(rdir, "metrics")
    if not os.path.isdir(mdir):
        continue
    stages = {}
    for fn in os.listdir(mdir):
        if fn.endswith(".txt"):
            d = read_kv(os.path.join(mdir, fn))
            st = d.get("stage", fn[:-4])
            base_st = st.replace("_checks", "")
            stages.setdefault(base_st, {}).update(d)
    genus = parse_genus(os.path.join(rdir, "rpt"))
    for st, d in stages.items():
        d["stage"] = st
        d["pdk"] = pdk
        d["exp"] = exp
        d.update(parse_power(d.get("power_report")))
        if st == "syn":
            d.update(genus)
        T = fnum(d.get("clk_period_ns"))
        P = d.get("p_total")
        if T and P is not None and d.get("activity_loaded") == "1":
            d["pJ_per_MAC"] = P * T / MACS_PER_CYCLE
        rows.append(d)

if not rows:
    print("Chưa có metric nào trong runs/")
    sys.exit(0)

os.makedirs(os.path.join(ROOT, "results"), exist_ok=True)
keys = []
for r in rows:
    for k in r:
        if k not in keys:
            keys.append(k)


def sort_key(r):
    e = r.get("exp", "")
    s = r.get("stage", "")
    return (r.get("pdk", ""), EXP_ORDER.index(e) if e in EXP_ORDER else 99, e,
            STAGE_ORDER.index(s) if s in STAGE_ORDER else 99)


rows.sort(key=sort_key)
with open(os.path.join(ROOT, "results", "metrics_all.csv"), "w", newline="") as f:
    w = csv.DictWriter(f, fieldnames=keys)
    w.writeheader()
    for r in rows:
        w.writerow(r)

# bản cuối của mỗi thí nghiệm
final = {}
for r in rows:
    s = r.get("stage")
    if s not in STAGE_ORDER or s == "syn":
        continue
    e = (r.get("pdk"), r.get("exp"))
    if e not in final or STAGE_ORDER.index(s) > STAGE_ORDER.index(final[e]["stage"]):
        final[e] = r

COLS = [("stage", "giai đoạn"), ("clk_period_ns", "T (ns)"),
        ("wns_setup_tt", "setup TT"), ("wns_setup_ss", "setup SS"), ("wns_hold_ff", "hold FF"),
        ("area_func", "DT chức năng (um2)"), ("area_core", "DT core (um2)"),
        ("n_reg", "flop"), ("n_icg", "ICG"), ("n_clkbuf", "buf clock"), ("n_decap", "decap"),
        ("wirelength", "dây (um)"),
        ("p_total", "P tổng (mW)"), ("p_clock", "P clock (mW)"), ("p_leakage", "P rò (mW)"),
        ("pJ_per_MAC", "pJ/MAC"), ("drc_markers", "DRC"), ("antenna_markers", "antenna")]
DELTA = ["area_func", "area_core", "p_total", "p_clock", "p_leakage", "pJ_per_MAC", "wirelength"]

exps = sorted(final, key=lambda k: (k[0], EXP_ORDER.index(k[1]) if k[1] in EXP_ORDER else 99))
with open(os.path.join(ROOT, "results", "summary.csv"), "w", newline="") as f:
    w = csv.writer(f)
    w.writerow(["pdk", "exp"] + [c for c, _ in COLS] + ["d_" + c + "_pct" for c in DELTA])
    for e in exps:
        r = final[e]
        base = final.get((e[0], "base"))
        deltas = []
        for c in DELTA:
            a, b = fnum(r.get(c)), fnum(base.get(c)) if base else None
            deltas.append("" if a is None or not b else "%.1f" % (100.0 * (a - b) / b))
        w.writerow(list(e) + [r.get(c, "") for c, _ in COLS] + deltas)


def show(v):
    x = fnum(v)
    if x is None:
        return str(v) if v not in (None, "") else "-"
    return ("%.4g" % x) if abs(x) < 1e5 else ("%.0f" % x)


lines = ["# Kết quả các thí nghiệm PE row", "",
         "Số ở giai đoạn muộn nhất đã chạy của mỗi thí nghiệm. % trong ngoặc là so với base (âm = giảm).", ""]
lines.append("| pdk | exp | " + " | ".join(h for _, h in COLS) + " |")
lines.append("|---" * (len(COLS) + 2) + "|")
for e in exps:
    r = final[e]
    base = final.get((e[0], "base"))
    cells = []
    for c, _ in COLS:
        s = show(r.get(c))
        if c in DELTA and base and e[1] != "base":
            a, b = fnum(r.get(c)), fnum(base.get(c))
            if a is not None and b:
                s += " (%+.1f%%)" % (100.0 * (a - b) / b)
        cells.append(s)
    lines.append("| %s | %s | %s |" % (e[0], e[1], " | ".join(cells)))
lines += ["", "Ghi chú: pJ/MAC chỉ tính khi Innovus đã đọc được file activity (activity_loaded=1)."]
open(os.path.join(ROOT, "results", "summary.md"), "w", encoding="utf-8").write("\n".join(lines) + "\n")
print("\n".join(lines))
print("\nĐã ghi results/metrics_all.csv, results/summary.csv, results/summary.md")
