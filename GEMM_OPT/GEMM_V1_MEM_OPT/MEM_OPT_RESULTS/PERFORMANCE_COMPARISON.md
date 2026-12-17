# Hiệu năng mô phỏng AXI

## A. Cùng hardware job

Mỗi dòng áp dụng cho cả hai bản. Một chu kỳ bằng 10 ns theo testbench. Input từ lần nhận đầu đến lần nhận cuối trên hai stream, tính cả gap. Compute là khoảng chờ từ sau input cuối đến trước TVALID đầu, gồm nạp feeder và pipeline. Output từ TVALID đầu đến TLAST được nhận, tính cả stall. Tổng không gồm cấu hình, phần mềm và DMA ngoài IP. GOPS tính hai phép toán cho mỗi MAC tại 100 MHz giả định.

|M×K×N|Job|Input|Compute|Output|Tổng|Sai phần tử|GOPS|
|---|---:|---:|---:|---:|---:|---:|---:|
|32×32×32|1|111|205|40|356|0|18.409|
|32×32×32|2|121|203|41|365|0|17.955|
|32×64×64|1|465|793|83|1341|0|19.548|
|32×64×64|2|452|792|83|1327|0|19.755|
|32×512×32|1|1819|3158|42|5019|0|20.892|
|32×512×32|2|1841|3158|42|5041|0|20.801|
|64×64×64|1|465|921|165|1551|0|33.803|
|64×64×64|2|452|921|163|1536|0|34.133|
|64×256×64|1|1819|3662|163|5644|0|37.157|
|64×256×64|2|1841|3664|164|5669|0|36.993|
|96×128×96|1|1361|3131|371|4863|0|48.515|
|96×128×96|2|1371|3132|369|4872|0|48.426|
|128×64×128|1|918|2345|657|3920|0|53.499|
|128×64×128|2|902|2345|658|3905|0|53.704|
|128×128×128|1|1819|4683|658|7160|0|58.580|
|128×128×128|2|1841|4683|657|7181|0|58.408|

## B. Chia K với M = N = 32

Scheduler lấy tối đa 31 block K cho bản gốc (giới hạn trường 5 bit) hoặc 16 cho bản mới. Tổng chu kỳ là tổng cửa sổ của từng cỡ tile đã mô phỏng với hai input liên tục và output luôn ready. Đây là dự phóng phần cứng từ trace từng cỡ, chưa gồm khoảng nghỉ giữa job, lập trình thanh ghi, khởi động DMA hay cộng trên CPU. F, W và O là tổng KiB trên ba stream, không tính lưu lượng CPU. Mỗi job trả về 1 KiB.

|K|Bản|Jobs|Chu kỳ|µs|F|W|O|MAE|Max abs|
|---:|---|---:|---:|---:|---:|---:|---:|---:|---:|
|896|base|1|6450|64.50|28|28|1|0.000|0|
|896|opt|2|6488|64.88|28|28|2|0.253|1|
|1152|base|2|8320|83.20|36|36|2|0.305|1|
|1152|opt|3|8358|83.58|36|36|3|0.314|1|
|2048|base|3|14770|147.70|64|64|3|0.401|1|
|2048|opt|4|14808|148.08|64|64|4|0.477|2|
|4864|base|5|34998|349.98|152|152|5|0.516|2|
|4864|opt|10|35188|351.88|152|152|10|0.844|3|
|6912|base|7|49730|497.30|216|216|7|0.604|2|
|6912|opt|14|49996|499.96|216|216|14|0.943|4|
|8192|base|9|58966|589.66|256|256|9|0.719|2|
|8192|opt|16|59232|592.32|256|256|16|0.973|4|

Sai số tính riêng bằng mô hình Python trong compare.py. Dùng công thức A, B job 0 của testbench với chỉ số K toàn cục, không chèn mẫu biên. Áp dụng Q(x) = clip_INT8((x+64) >> 7) cho từng partial, cộng bằng số nguyên rộng rồi clip INT8. So sánh 1.024 phần tử với Q trên full K. Đây là thử nghiệm shift cố định, không đo mô hình ứng dụng hay tái tạo shift table của backend. Lượng tử hóa từng tile làm mất thông tin. Cộng partial INT8 không đảm bảo bằng full-K INT32.
