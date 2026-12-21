# Ước lượng diện tích bản 32nm (SAED32) khi chưa có DC/ICC2, và vẽ floorplan minh hoạ.
# Chạy: python -I tools/est_area.py [CORE_UTIL]   -> in bảng số, ghi docs/floorplan_32nm_est.svg
# shortcut: logic ước lượng từ số FPGA thật + diện tích cell SAED32, sai số ~±20%; có báo cáo DC thì thay bằng số thật.
import math, os, sys
sys.stdout.reconfigure(encoding="utf-8")   # console Windows mặc định cp1252, không in được tiếng Việt

UTIL = float(sys.argv[1]) if len(sys.argv) > 1 else 0.70   # CORE_UTIL của icc2_pnr.tcl (ICC2 tính cả macro)
HALO = 2.0                                                  # create_keepout_margin -outer {2 2 2 2}
# kích thước từ library/lef/saed32sram.lef (repo Gitee yanfuti)
M1 = dict(name="SRAMLP1RW64x32", w=66.611, h=143.041, n=96)    # feature 4x16 + weight 4x8
M2 = dict(name="SRAMLP2RW128x16", w=87.63, h=146.025, n=128)   # accumulator 16x8

# logic: số FPGA V2.1 (results/utilization_hierarchical.rpt, GEMM_top) + cell SAED32 RVT (saed32nm_rvt_1p9m.lef)
FF = 39042 + 16 * 1024          # FF fabric + thanh ghi tích 16 bit nằm trong DSP (MREG) sẽ thành FF
FF_UM2 = 7.0                    # DFFX1 6,608 / DFFARX1 7,116 µm²
MAC_UM2 = 64*2.033 + 48*4.829 + 8*3.304 + 21*4.829   # nhân 8x8 (AND2, FADD, HADD) + cộng 21 bit
LUT, LUT_UM2 = 14223, 6.0       # LUT còn lại (điều khiển, mux, stream) ~ 2-3 cổng mỗi LUT
OVER = 1.15                     # cây clock, sửa hold, DC tăng size ở góc ss 0,75 V

ff = FF * FF_UM2 / 1e6; mac = 1024 * MAC_UM2 / 1e6; lut = LUT * LUT_UM2 / 1e6
std = (ff + mac + lut) * OVER
mac_area = sum(m["n"] * m["w"] * m["h"] for m in (M1, M2)) / 1e6
halo_area = sum(m["n"] * (m["w"] + 2*HALO) * (m["h"] + 2*HALO) for m in (M1, M2)) / 1e6
core = (std + mac_area) / UTIL
side = math.sqrt(core) * 1000
die = ((side + 24) / 1000) ** 2

rows = [("FF (%d cái)" % FF, ff), ("1024 MAC (nhân 8x8 + cộng)", mac), ("logic khác (%d LUT)" % LUT, lut),
        ("cell chuẩn sau +15%", std), ("SRAM 96 x 1RW64x32", M1["n"]*M1["w"]*M1["h"]/1e6),
        ("SRAM 128 x 2RW128x16", M2["n"]*M2["w"]*M2["h"]/1e6), ("SRAM tổng", mac_area),
        ("SRAM kèm halo 2 µm", halo_area), ("lõi @ CORE_UTIL %.2f" % UTIL, core), ("die (+12 µm mỗi cạnh)", die)]
for k, v in rows: print("%-30s %7.3f mm2" % (k, v))
print("cạnh lõi %.0f µm, mật độ cell chuẩn trong vùng còn lại %.0f%%" % (side, 100*std/(core-halo_area)))

# floorplan minh hoạ: 2 hàng accumulator trên + 2 hàng dưới, phần còn lại thành cột hai bên, logic ở giữa
S = side; sc = 640 / S
def R(x, y, w, h, c, op=1): return '<rect x="%.1f" y="%.1f" width="%.1f" height="%.1f" fill="%s" fill-opacity="%s" stroke="#333" stroke-width="0.4"/>' % (x*sc+30, y*sc+50, w*sc, h*sc, c, op)
el = [R(0, 0, S, S, "#f4f4f4")]
C2, CF, CW = "#c0504d", "#4f81bd", "#9bbb59"
w2, h2 = M2["w"]+2*HALO, M2["h"]+2*HALO; w1, h1 = M1["w"]+2*HALO, M1["h"]+2*HALO
per_row = int(S // w2); n2 = M2["n"]
band = []
for r, y in enumerate([0, h2, S-2*h2, S-h2]):
    k = min(per_row, n2 - len(band))
    band += [(i*w2, y) for i in range(k)]
for x, y in band: el.append(R(x+HALO, y+HALO, M2["w"], M2["h"], C2))
left2 = n2 - len(band); y0 = 2*h2; col_h = S - 4*h2; slot = max(h1, h2); per_col = int(col_h // slot)
# phần còn lại xếp thành cột hai bên (ngoài cùng là accumulator dư), mỗi cột tối đa per_col macro
groups = [(C2, M2, left2), (CF, M1, 64), (CW, M1, 32)]
chunks = [(c, m, min(per_col, n - k)) for c, m, n in groups for k in range(0, n, per_col)]
cols = []; x0, x1 = 0.0, S
for i, (c, m, k) in enumerate(chunks):
    w = m["w"] + 2*HALO
    x = x0 if i % 2 == 0 else x1 - w
    cols += [(x, y0 + j*slot, c, m) for j in range(k)]
    if i % 2 == 0: x0 += w
    else: x1 -= w
for x, y, c, m in cols: el.append(R(x+HALO, y+HALO, m["w"], m["h"], c))
el.append(R(x0+20, 2*h2+20, x1-x0-40, col_h-40, "#f2dcdb", 0.35))
cx, cy = (x0+x1)/2*sc+30, S/2*sc+50
T = lambda x, y, s, sz=13, a="middle", b="normal": '<text x="%.1f" y="%.1f" font-family="Arial" font-size="%d" text-anchor="%s" font-weight="%s">%s</text>' % (x, y, sz, a, b, s)
el += [T(cx, cy-14, "Logic: mảng PE 32x32, tile, stream", 14, b="bold"),
       T(cx, cy+6, "~%.2f mm² cell chuẩn, mật độ ~%.0f%%" % (std, 100*std/(core-halo_area))),
       T(30, 22, "GEMM32 V2.1 — SAED32 (32nm), floorplan MINH HOẠ từ ước lượng, chưa chạy ICC2", 15, "start", "bold"),
       T(30, 40, "Lõi %.0f x %.0f µm (CORE_UTIL %.2f) · die ~%.2f mm² · 224 SRAM, halo 2 µm" % (S, S, UTIL, die), 12, "start")]
ly = 50 + S*sc + 24
for k, (c, s) in enumerate([(C2, "Accumulator: 128 x SRAMLP2RW128x16 (2 cổng, 87,6 x 146,0 µm)"), (CF, "Feature: 64 x SRAMLP1RW64x32 (1 cổng, 66,6 x 143,0 µm)"), (CW, "Weight: 32 x SRAMLP1RW64x32")]):
    el.append('<rect x="30" y="%.1f" width="12" height="12" fill="%s"/>' % (ly + k*18 - 10, c)); el.append(T(48, ly + k*18, s, 12, "start"))
H = int(ly + 3*18)
svg = '<svg xmlns="http://www.w3.org/2000/svg" width="700" height="%d" viewBox="0 0 700 %d"><rect width="700" height="%d" fill="white"/>%s</svg>' % (H, H, H, "".join(el))
assert len(band) + sum(1 for c in cols if c[3] is M2) == M2["n"] and sum(1 for c in cols if c[3] is M1) == M1["n"], "đếm macro sai"
assert x0 < x1 and all(y + slot <= S - 2*h2 + 1e-6 for x, y, c, m in cols), "macro tràn lõi"
out = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "docs", "floorplan_32nm_est.svg")
os.makedirs(os.path.dirname(out), exist_ok=True); open(out, "w", encoding="utf-8").write(svg)
print("ghi", os.path.normpath(out))
