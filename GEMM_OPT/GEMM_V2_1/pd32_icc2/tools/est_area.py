# Ước lượng diện tích lõi 32nm (SAED32) trước khi chạy floorplan, và vẽ floorplan minh hoạ.
# Chạy: python -I tools/est_area.py [CORE_UTIL]   -> in bảng số, ghi docs/floorplan_32nm_est.svg
#       SRAM_SET=small: bộ 224 SRAM cũ, chỉ in số (hình trong docs là bộ mặc định)
# shortcut: số cell chuẩn là một lần tổng hợp FC, chưa tính cây clock và buffer; có QOR place thì thay bằng số đó.
import math, os, sys
sys.stdout.reconfigure(encoding="utf-8")   # console Windows mặc định cp1252, không in được tiếng Việt

UTIL = float(sys.argv[1]) if len(sys.argv) > 1 else 0.70   # CORE_UTIL của icc2_pnr.tcl (ICC2 tính cả macro)
HALO = 3.0                                                  # SRAM_KEEPOUT
SET = os.environ.get("SRAM_SET") or "big"
# (vai trò, macro, số cổng, rộng, cao, số con, màu); kích thước từ lib/sram_lp/lef/saed32sram.lef của EDK
M = {"big":   [("Accumulator", "SRAMLP2RW128x32", 2, 131.406, 154.678, 64, "#c0504d"),
               ("Feature", "SRAMLP1RW256x128", 1, 372.879, 309.253, 4, "#4f81bd"),
               ("Weight", "SRAMLP1RW64x128", 1, 197.522, 140.744, 8, "#9bbb59")],
     "small": [("Accumulator", "SRAMLP2RW128x16", 2, 87.63, 146.025, 128, "#c0504d"),
               ("Feature", "SRAMLP1RW64x32", 1, 66.611, 143.041, 64, "#4f81bd"),
               ("Weight", "SRAMLP1RW64x32", 1, 66.611, 143.041, 32, "#9bbb59")]}[SET]
N = sum(m[5] for m in M)

std = 1.315                     # mm² cell chuẩn: FC 21/12/2026 báo 3,868 mm² cả lõi (bộ small, trước tối ưu) trừ 2,553 mm² SRAM
mac_area = sum(n * w * h for _, _, _, w, h, n, _ in M) / 1e6
halo_area = sum(n * (w + 2*HALO) * (h + 2*HALO) for _, _, _, w, h, n, _ in M) / 1e6
core = (std + mac_area) / UTIL
S = math.sqrt(core) * 1000      # cạnh lõi, µm
die = ((S + 24) / 1000) ** 2
dens = 100 * std / (core - halo_area)

rows = [("cell chuẩn (FC, trước tối ưu)", std)]
rows += [("%s %d x %s" % (r, n, c), n*w*h/1e6) for r, c, _, w, h, n, _ in M]
rows += [("SRAM tổng (%d macro)" % N, mac_area), ("SRAM kèm khoảng trống %g µm" % HALO, halo_area),
         ("lõi @ CORE_UTIL %.2f" % UTIL, core), ("die (+12 µm mỗi cạnh)", die)]
for k, v in rows: print("%-36s %7.3f mm2" % (k, v))
print("cạnh lõi %.0f µm, mật độ cell chuẩn trong vùng còn lại %.0f%%" % (S, dens))
if SET != "big": sys.exit()

# floorplan minh hoạ: accumulator 2 hàng trên + 2 hàng dưới, phần còn lại thành cột hai bên, logic ở giữa
sc = 640 / S
def R(x, y, w, h, c, op=1): return '<rect x="%.1f" y="%.1f" width="%.1f" height="%.1f" fill="%s" fill-opacity="%s" stroke="#333" stroke-width="0.4"/>' % (x*sc+30, y*sc+50, w*sc, h*sc, c, op)
el = [R(0, 0, S, S, "#f4f4f4")]; put = {}
def place(m, x, y):
    assert -1e-6 <= x and x + m[3] + 2*HALO <= S + 1e-6 and -1e-6 <= y and y + m[4] + 2*HALO <= S + 1e-6, "macro tràn lõi"
    el.append(R(x+HALO, y+HALO, m[3], m[4], m[6])); put[m[0]] = put.get(m[0], 0) + 1
A = M[0]; aw, ah = A[3]+2*HALO, A[4]+2*HALO; per_row = int(S // aw); left = A[5]
for y in (0, ah, S-2*ah, S-ah):
    for i in range(min(per_row, left)): place(A, i*aw, y)
    left -= min(per_row, left)
y0, col_h = 2*ah, S - 4*ah
x0, x1 = 0.0, S                 # mép trong của cột trái / cột phải
for k, (m, n) in enumerate([(M[1], M[1][5]), (M[2], M[2][5]), (A, left)]):
    w, h = m[3]+2*HALO, m[4]+2*HALO
    while n > 0:
        c = min(n, int(col_h // h)); x = x0 if k % 2 == 0 and m is not A else x1 - w
        for j in range(c): place(m, x, y0 + j*h)
        if x == x0: x0 += w
        else: x1 -= w
        n -= c
assert put == {m[0]: m[5] for m in M} and x0 < x1, "đếm macro sai: %s" % put
el.append(R(x0+20, y0+20, x1-x0-40, col_h-40, "#f2dcdb", 0.35))
cx, cy = (x0+x1)/2*sc+30, S/2*sc+50
T = lambda x, y, s, sz=13, a="middle", b="normal": '<text x="%.1f" y="%.1f" font-family="Arial" font-size="%d" text-anchor="%s" font-weight="%s">%s</text>' % (x, y, sz, a, b, s)
el += [T(cx, cy-14, "Logic: mảng PE 32x32, tile, stream", 14, b="bold"),
       T(cx, cy+6, "~%.2f mm² cell chuẩn, mật độ ~%.0f%%" % (std, dens)),
       T(30, 22, "GEMM32 V2.1, SAED32 (32nm): floorplan MINH HOẠ, tool sẽ tự đặt SRAM", 15, "start", "bold"),
       T(30, 40, "Lõi %.0f x %.0f µm (CORE_UTIL %.2f) · die ~%.2f mm² · %d SRAM, khoảng trống %g µm" % (S, S, UTIL, die, N, HALO), 12, "start")]
ly = 50 + S*sc + 24
for k, (r, c, p, w, h, n, col) in enumerate(M):
    el.append('<rect x="30" y="%.1f" width="12" height="12" fill="%s"/>' % (ly + k*18 - 10, col))
    el.append(T(48, ly + k*18, ("%s: %d x %s (%d cổng, %.1f x %.1f µm)" % (r, n, c, p, w, h)).replace(".", ","), 12, "start"))
H = int(ly + 3*18)
svg = '<svg xmlns="http://www.w3.org/2000/svg" width="700" height="%d" viewBox="0 0 700 %d"><rect width="700" height="%d" fill="white"/>%s</svg>' % (H, H, H, "".join(el))
out = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "docs", "floorplan_32nm_est.svg")
os.makedirs(os.path.dirname(out), exist_ok=True); open(out, "w", encoding="utf-8").write(svg)
print("ghi", os.path.normpath(out))
