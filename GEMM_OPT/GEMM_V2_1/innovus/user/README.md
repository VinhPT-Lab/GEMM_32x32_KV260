# Thư mục user/: lệnh riêng theo lab của bạn

Script trong `scripts/innovus/07_finish.tcl` có lệnh mặc định cho từng bước chip finishing.
Lệnh Innovus đổi tên giữa các version, nên nếu một bước báo `WARNING_TRY` trong log,
chép đúng lệnh trong lab 10 vào file tương ứng ở đây. Có file thì script dùng file đó
thay cho lệnh mặc định:

| File | Bước | Lệnh mặc định đang dùng |
|---|---|---|
| `lab10_via.tcl` | via nhiều lỗ | `route_design -via_opt` |
| `lab10_spread.tcl` | giãn dây | `route_design -wire_opt` |
| `lab10_widen.tcl` | làm to dây (NDR 1,2 lần, net dư >= 10 ps) | chưa có, bước bị bỏ qua |
| `lab10_fill.tcl` | metal fill | `add_metal_fill` |

Mỗi file là Tcl bình thường, chạy ở mức global, dùng được mọi biến trong `env.tcl`
(ví dụ `$WIDEN_FACTOR`, `$WIDEN_MIN_SLACK`, `$FILL_LAYERS`).

`decap_plan_template.tcl`: mẫu cho thí nghiệm `decapir` (giai đoạn 2).
