# ggml-fpga cho GEMM V2.1

**Đã triển khai và kiểm tra phần host. Chưa chạy được DMA thật.** Branch feat/fpga-backend, HEAD 26c4f74c721af944961d61e71f27a9ad41021027. Không commit, push, mở issue/PR, chỉnh kernel CPU, RTL hoặc baseline.

> Linux transport update: see [Linux transport V2.1](KV260_DMA_V21/README.md). This report describes the earlier milestone. The built-in Linux transport now cross-builds for AArch64. Kernel and hardware runs remain pending.

## 1. Source và git diff

Đường dẫn tính từ llama.cpp-fpga. Git diff --stat trên file tracked là 3 file, +12 dòng, không xóa. Có thêm 8 file mới chưa stage. git diff --check đạt.

| File | Vai trò |
|---|---|
| ggml/CMakeLists.txt, ggml/src/CMakeLists.txt | GGML_FPGA mặc định OFF, khai báo header và target |
| ggml/src/ggml-backend-reg.cpp | Đăng ký tĩnh và load module động trước BLAS |
| ggml/include/ggml-fpga.h | Export ggml_backend_fpga_reg |
| ggml/src/ggml-fpga/CMakeLists.txt | Target theo helper upstream, tùy chọn adapter Linux ngoài repo |
| ggml-fpga.cpp, fpga-internal.h trong backend | Registry API 3, ACCEL, probe, policy, compute đồng bộ, khóa chung và profiling |
| fpga-pack.cpp, fpga-cache.cpp | Dequant GGUF, INT8, layout V2.1, ghép output, cache giới hạn byte |
| fpga-linux.cpp, README.md | Giao dịch DMA, staging, phục hồi, hợp đồng driver, hướng dẫn sử dụng |

Ngoài repo, fpga-tests/ chứa host.cpp, cpu.cpp, board.cpp, phases.cpp, probe.py, test_metrics.py, benchmark.py, build-board.sh. fpga-build/ là thư mục build và log cục bộ, không đưa vào PR. Không sao chép code riêng của fork cũ. Trước PR cần kiểm tra lại issue/PR trùng bằng GitHub, review thủ công, thảo luận thiết kế, công khai AI assistance và chạy CI upstream. Tìm kiếm web có giới hạn, không có gh CLI trong phiên này.

## 2. Điều kiện thực thi

- Phải build GGML_FPGA=ON, đặt GGML_FPGA_ENABLE=1 và GGML_FPGA_APPROX_INT8=1 trước khi nạp backend, có driver hợp lệ và probe thành công. Không có adapter thì registry có 0 thiết bị.
- MUL_MAT 2D contiguous, W[K,N], X[K,M], Y[N,M]. M≥32, N>0, K=1..8192 và hợp lệ cho block type. CPU/CPU_Mapped, X/Y F32, precision mặc định, không scale bổ sung. Từ chối CPU repack không tương thích, decode M=1 và batch nhỏ. Không có ngưỡng hiệu suất padding hay tên model. GGML scheduler xét supports_op và supports_buft. Graph lỗi trả status, caller phải bỏ output và KV lỗi.
- Scale toàn K cho từng hàng X và kênh W, maxabs/127, hàng zero dùng 1, làm tròn nửa ra xa 0, clamp ±127, kiểm tra NaN/Inf. Không bung F32 toàn model. Tile tối đa 128, làm tròn M/N lên 32 và K lên 64. Layout compact tương ứng golden.py V2.1. INT32 LE nhân hai scale, chỉ ghi phần hợp lệ của Y.
- GEMM base dự kiến 0xA0000000 do adapter xác nhận. Kiểm tra idle, ghi và đọc lại (Nt<<8)|Mt ở 0x0C và Q=Kt/64 ở 0x00. Arm S2MM 4MtNt byte, START ở 0x04, poll chung ba kênh và STATUS 0x08. Cấp DMA0/1 độc lập 64Mt và 64Nt byte mỗi chunk. Không gộp packet. Kiểm tra alignment 32 byte, dải 32 bit, capacity, sync và độ dài nhận. Deadline mặc định 5 s/job. Lỗi gọi reset_all, cách ly nếu không hồi phục. CLEAR không abort.
- Cache host mặc định 256 MiB, GGML_FPGA_CACHE_MIB=0 tắt. Admission tuần tự đến khi đầy rồi bypass. Linux cấp phát panel theo trang gồm metadata, scale, INT8. Xét MemAvailable, cgroup v2 và giới hạn v1 ở root, giữ 512 MiB và 3 MiB scratch. Chỉ nhận leaf WEIGHTS, khóa tensor, buffer, data, offset, type, ne/nb, j, Nt, Kt, version. Chỉ giữ trong graph_compute vì chưa có generation/invalidation an toàn xuyên inference. Mọi panel vẫn dùng lại cho các tile M. Không có inventory để tính footprint model.

## 3. Build và verification

| Hạng mục | Kết quả | Bằng chứng và giới hạn |
|---|---|---|
| Windows CMake OFF | PASS một phần | ggml-base và ggml-cpu build, cpu.cpp chạy MUL_MAT F32 32×64×128 đúng mọi phần tử |
| Windows ON static | PASS target | ggml-fpga.a, ggml-cpu.a, ggml-base.a liên kết host.exe, probe không driver có 0 device |
| Windows ON dynamic | PASS target | ggml-fpga.dll và ggml-base.dll. probe.py nạp trực tiếp ggml_backend_init, ABI 3, không có device cả khi bật/tắt |
| Full target ggml Windows OFF và ON | FAIL | ggml-backend-dl.h:14 thiếu header filesystem trong libstdc++ khả dụng. Chưa kiểm thử loader tích hợp, scheduler với FPGA hay llama-cli |
| Linux/ARM64 | BLOCKED | WSL trả Access is denied. Chưa biên dịch nhánh Linux mmap/cgroup hoặc chạy KV260 |
| Host loopback | PASS | 31 case, không sai INT32 với INT64 và khớp F32 tái tạo từ hai scale. fpga-build/result.txt |
| Script và harness | PASS giới hạn | board.cpp và phases.cpp kiểm tra cú pháp với header hiện tại, bash -n, test_metrics.py đạt trên fixture |
| DMA, test-backend-ops trên FPGA, INA260 | BLOCKED | Thiếu adapter/board/sensor đã xác minh |
| Inference, perplexity, throughput và năng lượng ba model | NOT RUN | Không tải GGUF, không benchmark dài |

Host dùng CMake 4.4.0-rc1 giải nén cục bộ, GCC C 6.2, G++ 8.3 và POSIX headers libstdc++ 6.2 đi kèm Vitis. Cần compatibility header ngoài repo cho is_same_v/clamp, -fpermissive, tắt OpenMP, native, AVX/AVX2/FMA/F16C, repack và llamafile. Đây là kiểm tra host có workaround toolchain. Log trong fpga-build/{off8-build,on-build,rebuild,dl2-build,module}.log. Không thay source upstream để né lỗi compiler.

Host test kiểm tra từng byte feature/weight, staging, thứ tự submit độc lập, số packet, kích thước, signed LE, timeout, sai readback, DMA error, shape sai, NaN/Inf, zero, outlier và rounding. Có test cache hit, thay offset, trim, áp lực RAM giả lập, capacity 0/128/256/512/768/1024 và ép lỗi allocation Windows. 16 shape K64, các M32/64 K896 N128, 96×1152×96, 128×2048×128, M32 K4864/6912/8192 N128, 128×8192×128, 160×96×160, 129×65×129. K65 dùng F16 chỉ để test packing trực tiếp vì các loại quant có ràng buộc block. Policy không nhận F16. Loopback là C++ trên host, không phải co-simulation RTL.

## 4. Numerical

So sánh từ cùng GGUF row tổng hợp bằng ggml_quantize_chunk và GGML CPU thật, một seed 2709, M64 K1024 N128 mỗi type, không NaN/Inf. Ngưỡng NMSE 5e-4 của test_mul_mat giữ nguyên.

| Type | Max abs | Relative L2 | NMSE |
|---|---:|---:|---:|
| Q4_K | 0,249623 | 0,005571 | 3,10326e-5 |
| Q6_K | 0,238652 | 0,005443 | 2,96263e-5 |
| Q4_0 | 0,253082 | 0,006506 | 4,23337e-5 |
| Q5_K | 0,212188 | 0,005565 | 3,09687e-5 |
| Q8_0 | 0,261629 | 0,006409 | 4,10812e-5 |

Năm type được bật trong policy opt-in. Đây là tính gần đúng. Chưa xác nhận logits, perplexity, coverage Q/K/V/O, FFN hoặc sai số trên phân phối thật.

## 5. Bring-up và benchmark

BLOCKED tại probe_linux. REFERENCE_REPO chỉ có client gọi /dev/gemm_dma_buf, ioctl và mmap cũ. Cần driver header/kernel source, ABI/version và cách nhận diện overlay, quyền lease liên tiến trình, địa chỉ bus và vùng mapping mỗi kênh, cache sync, completion/error và actual BTT, reset đồng bộ DMA/core/streams. Không sử dụng offset hay địa chỉ DMA đoán. Adapter ngoài repo implement fpga::probe_linux và linux_transport theo README.md, sở hữu mapping và khóa bằng RAII, cung cấp MMIO ordered và thao tác có timeout.

Từ workspace trên Ubuntu ARM64, chạy lệnh đầu để build với probe rỗng hoặc lệnh thứ hai khi có adapter thật.

~~~sh
bash fpga-tests/build-board.sh
GGML_FPGA_DRIVER=/absolute/path/adapter.cpp bash fpga-tests/build-board.sh
~~~

Script dùng build-fpga với shared libraries và registration tĩnh. Khi có adapter sẽ chạy fpga-board kiểm tra placement CPU/FPGA và NMSE, sau đó test-backend-ops. Thiếu device trả 77. Xem llama.cpp-fpga/ggml/src/ggml-fpga/README.md cho CLI, cờ opt-in, build static/module và CPU baseline.

Ví dụ sau khi xác nhận phần cứng, đặt các biến trỏ tới GGUF cục bộ Qwen2.5-0.5B-Instruct, Gemma 3 1B và Llama 3.2 1B. Prompt cần ít nhất 512 token cho từng tokenizer. Dùng Python 3.9+.

~~~sh
python3 fpga-tests/benchmark.py --bin llama.cpp-fpga/build-fpga/bin \
  --model "$QWEN" --model "$GEMMA" --model "$LLAMA" \
  --prompt prompt.txt --corpus corpus.txt --out measurements-01 \
  --threads 4 --decode 32 --repeats 2 --cache 256 --bench
~~~

- Thêm --cpu-only để chỉ chạy CPU. Thêm --power /sys/class/hwmon/hwmonX/power1_input sau khi xác nhận INA260 và rail đo toàn board. Sensor sai sẽ bị từ chối. Không có sensor hoặc thiếu coverage thì năng lượng null. Công suất là mẫu, năng lượng tích phân hình thang, không trừ idle.
- M=32/64/96/128/256/512. Mỗi mode chạy process mới, lần đầu cold-context rồi warm-context cùng model, xóa KV trước mỗi lần. Không xóa page cache hệ thống, chưa có warm packed cache xuyên graph. TTFT đo từ prompt đã tokenize đến greedy token đầu, latency đến token cuối, không gồm load/tokenize. Decode đo số bước sau token đầu. Lần profiling có callback và copy logits nên dùng lượt tắt profiling để báo tốc độ.
- config.json ghi commit, hash source, cấu hình và môi trường. runs.csv/json, samples và profile lưu TTFT, throughput, RSS/HWM, MemAvailable, CPU tổng và từng core, tần số, thermal zones, công suất và năng lượng từng pha. CPU busy là mức hệ thống. Thermal zone cần đối chiếu đúng sensor CPU. Logits so ở cuối prefill đầu tiên. llama-bench JSONL và llama-perplexity là lượt riêng.
- Profile tính theo context, gồm tất cả repeats. Tổng logical MAC chỉ tính node MUL_MAT quan sát qua callback. Useful là MAC đã offload không gồm padding. Physical tính từ tile, GOPS = 2×useful/backend_ns. Bandwidth từng stream = byte/job_ns, là tốc độ hiệu dụng trên cửa sổ chung. Không cộng submit/poll vào job lần nữa. Không suy ra cycle RTL hoặc PE active. Báo cáo chi tiết chỉ có khi GGML_FPGA_PROFILE=1.
