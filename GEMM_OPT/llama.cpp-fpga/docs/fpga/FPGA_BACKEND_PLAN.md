# FPGA backend cho llama.cpp trên KV260

## 1. Mốc audit

`llama.cpp-fpga` · `feat/fpga-backend` · `26c4f74c721af944961d61e71f27a9ad41021027` (trùng `origin/master` cục bộ). Audit tĩnh, chưa kiểm tra remote, build, board hay model.

**Kết luận** — Dùng mẫu BLAS cho đăng ký và lập lịch ACCEL. Khả thi về API. Chưa đủ bằng chứng về driver, sai số tái lượng tử hóa và lợi ích tốc độ để đề xuất merge.

## 2. Kiến trúc

```
llama-context → GGML scheduler → ACCEL FPGA → pack → DMA V2.1 → INT32 → F32
                              ↘ CPU → decode, op/shape ngoài phạm vi
                    GGML CPU buffer dùng chung, DMA staging riêng
```

- Theo `ggml/src/ggml-blas/ggml-blas.cpp` và `ggml-backend-impl.h` (API 3). Export `ggml_backend_fpga_reg()`, dùng `GGML_BACKEND_API_VERSION`, `GGML_BACKEND_DL_IMPL`. Registry → device ACCEL → backend đồng bộ, graph_compute duyệt node theo thứ tự, bỏ qua metadata NONE/VIEW/RESHAPE/PERMUTE/TRANSPOSE.
- Probe an toàn trước khi công bố device. Thiếu board, quyền, ABI V2.1 hoặc buffer hợp lệ → 0 device. `src/llama-context.cpp:522` tự init mọi ACCEL trước CPU và ném lỗi nếu init trả null. Chia sẻ runtime có khóa, độc quyền phần cứng giữa các tiến trình qua driver.
- Trả `ggml_backend_cpu_buffer_type()` để tránh thêm loại buffer riêng (`src/llama-model.cpp:1365`). Ban đầu supports_buft chỉ nhận CPU buffer chuẩn, tránh đọc nhầm weight đã repack. Kiểm tra thực tế mmap và CPU extra buffers.

## 3. File đề xuất trong llama.cpp

```
ggml/
  CMakeLists.txt                  MODIFY  option GGML_FPGA OFF, khai báo header công khai
  include/ggml-fpga.h             NEW     C API đăng ký
  src/
    CMakeLists.txt                MODIFY  ggml_add_backend(FPGA)
    ggml-backend-reg.cpp          MODIFY  include + register dưới GGML_USE_FPGA,
                                          load_best("fpga", ...) cho backend động
    ggml-fpga/
      CMakeLists.txt              NEW     ggml_add_backend_library(ggml-fpga ...), Linux
      ggml-fpga.cpp               NEW     registry, device, policy, graph_compute
      fpga-internal.h             NEW     giao diện tile, cache, runtime
      fpga-pack.cpp               NEW     quant, pack, unpack, cache panel
      fpga-linux.cpp              NEW     probe, mapping, DMA, MMIO, recovery
      README.md                   NEW     ABI, giới hạn, cách kiểm thử
```

Ba file MODIFY là điểm nối cần sửa cho cấu hình trên. Giữ nguyên ggml-cpu, scheduler, llama và CMake gốc. Dùng test hiện có trước. Bổ sung `tests/test-backend-ops.cpp` nếu thiếu case thực sự chạy FPGA. Cập nhật `docs/ops.md` và CSV tương ứng khi công bố coverage theo hướng dẫn review.

## 4. Đối chiếu software cũ

Nguồn tìm thấy trong `REFERENCE_REPO/llama.cpp`, xem `docs/FPGA_*.md`, `ggml/src/ggml-cpu/{ggml-cpu.c,FPGA_GEMM/FPGA_GEMM.cpp}`. Snapshot có LICENSE MIT của ggml, thiếu lịch sử .git và chưa xác minh quyền đối với phần FPGA bổ sung. Không tìm thấy các cây software/, linux/ubuntu/ hoặc source driver tương ứng trong phần source đã khảo sát. Không xét archive và build.

| Quyết định | Thành phần | Áp dụng |
|---|---|---|
| KEEP | API ggml type traits, dữ liệu weight gốc | Dùng trực tiếp API upstream. Chưa duyệt sao chép mã riêng của fork |
| MODIFY | fpga_dequant_row_to_f32, quantize_feature_rows | Dùng lại thuật toán theo hàng, tính scale trên đủ K |
| MODIFY | mmap, ioctl GET_INFO_EX/GET_INFO, DMA poll, timeout | Đối chiếu UAPI trước khi port. Offset mmap cũ 0/4096/8192 chưa xác nhận |
| MODIFY | PackedRecord, DDR residency, selective offload | Cache giới hạn byte, policy theo tensor trong supports_op |
| NEW | MMIO GEMM, vòng DMA, tiling, pack hai đầu vào, unpack | Viết lại theo V2.1, tách driver khỏi ggml |
| REMOVE | Hook thread 0, fallback trong ggml-cpu, mock tự động | Scheduler phân công trước khi chạy |
| REMOVE | Shift table, saturation, dump cũ, K=896, giới hạn tile cũ | Loại khỏi thiết kế mới |

## 5. Quantization, packing và RAM

Quy ước ne[] của GGML là W=src0[K,N], X=src1[K,M], Y=dst[N,M]. M là số token trong lần gọi. Với mỗi hàng W dùng `ggml_get_type_traits(type)->to_float` giải mã đủ K kể cả scale/min từng block. X đã F32. Không dùng trực tiếp byte Q8_0 vì scale thay đổi giữa block.

1. Cho từng hàng X và từng hàng W, lấy s=max(abs(v))/127 trên toàn K, hàng zero dùng s=1. q=clamp(round(v/s),−127,127). Quy định cùng cách làm tròn cho golden và host. Kiểm tra giá trị không hữu hạn trước DMA.
2. Giữ sx[m], sw[n] cố định qua mọi chunk. Pad zero sau quant. Chia M,N thành các đoạn tối đa 128. Mt,Nt là độ dài từng đoạn sau làm tròn lên bội 32 (32/64/96/128). Mỗi cặp tile (i,j) chạy ceil(K/64) chunk. Y[n,m]=float(C32[m,n]) × sx[m] × sw[n]. Cắt padding. Tích lũy tối đa 8192×127² < INT32_MAX.
3. Theo `GEMM_final_DSP_V2_1/docs/SOFTWARE_INTERFACE.md`, c là chunk, b=0..1, g=0..Nt/32−1, h=0..3, r=0..Mt−1, t,l=0..31, u=0..7. Chỉ số tính từ 0.

| Stream | Beat | Nội dung lane |
|---|---|---|
| Feature | b×Mt+r | byte l = Xq[64c+32b+l,i+r] |
| Weight | b×Nt+32g+t | byte l = Wq[64c+32b+t,j+32g+l] |
| Result | 4(g×Mt+r)+h | INT32 LE lane u → Y[j+32g+8h+u,i+r] trước nhân scale |

**Cache** — Duyệt j ngoài, tái dùng panel W cho mọi i, vẫn gửi lại DMA mỗi job. Một panel chiếm 64×Nt×ceil(K/64) byte (≤1 MiB) + 4×Nt byte scale. Giữ Xq theo ngân sách scratch. Tránh bung cả model F32 hoặc giữ thêm ~1 GB INT8 cho 1B tham số.

Cache weight LRU host mặc định 256 MiB, giảm theo RAM còn lại sau model, KV, scratch và DMA. Chỉ cache weight bất biến có vòng đời xác định. Khóa gồm định danh buffer + generation, offset, type, ne/nb, j, Nt, Kpad và phiên bản pack V2.1. Hủy khi reload/ghi lại. Nếu thiếu tín hiệu invalidation, tắt cache xuyên lần gọi. Cache miss xử lý theo panel, tránh quét làm trôi toàn bộ LRU.

## 6. Giao dịch DMA V2.1

| Bước | Hành động |
|---|---|
| 1 | Khóa runtime, kiểm tra idle, sạch transfer cũ, địa chỉ DMA 32 bit và dung lượng. Base GEMM 0xA0000000. STATUS +0x08 có busy/done/error ở bit 0/1/2. CLEAR=2 tại +0x04 chỉ khi idle nếu cần |
| 2 | Ghi TILE_CONFIG +0x0C = (Nt << 8) + Mt, kiểm tra readback trước khi arm DMA2 S2MM 4×Mt×Nt B (TLAST beat Mt×Nt/8−1). Ghi đủ 32 bit K_CHUNKS tại +0x00 (1..128), bảo đảm thứ tự MMIO rồi ghi START=1 tại +0x04 |
| 3 | Sync input cho device. Submit DMA0 Feature và DMA1 Weight ngay, lần lượt 64×Mt và 64×Nt B/chunk, TLAST tại beat 2×Mt−1 và 2×Nt−1. Không chờ một kênh xong mới khởi động kênh kia |
| 4 | Vòng poll chung có deadline, kiểm tra lỗi cả ba DMA và core. Mỗi MM2S hoàn tất thì cấp chunk kế theo đúng thứ tự riêng. Chuẩn bị slot luân phiên khi slot kia bận, chỉ ghi đè sau completion. RTL đệm trước tối đa một chunk |
| 5 | Chờ đủ MM2S, DONE, hết BUSY, không ERROR và S2MM hoàn tất (TLAST beat Mt×Nt/8−1). Sync cho CPU, unpack trước job kế |
| Lỗi | Hủy kết quả, dừng/reset DMA, reset đồng bộ core và stream nếu còn dữ liệu treo. CLEAR không abort. Cách ly device nếu chưa phục hồi được |

Simple mode cần 2×chunks giao dịch gửi, một nhận. Không gộp packet. Overlap trên board chưa đo. Sau reset TILE_CONFIG=0x8080. Ghi lại mỗi job trước START vì thanh ghi giữ giá trị cũ. Xem `GEMM_final_DSP_V2_1/docs/SOFTWARE_INTERFACE.md`.

## 7. Offload và fallback

| Điều kiện ban đầu, cần đo lại | Quyết định |
|---|---|
| MUL_MAT 2D contiguous, W thuộc Q4_0/Q4_K/Q5_K/Q6_K/Q8_0 có to_float và K hợp lệ theo block, X/Y F32, precision mặc định, không scale ngoài | Xét shape |
| M≥32, N≥1, 1≤K≤8192, hiệu suất padding M×N×K / (Mpad×Npad×Kpad) ≥75% | Cho phép FPGA nếu đủ scratch và đã đạt kiểm thử sai số theo type |
| M=1, batch nhỏ, K quá lớn, strided, broadcast, MUL_MAT_ID, type/op khác | CPU trong cấu hình FPGA + CPU |

Mpad/Npad làm tròn lên 32, Kpad lên 64. Đây là ngưỡng thử nghiệm. Đo cả pack, truyền, cache miss và unpack trước khi mở rộng. Không lọc bằng tên model/tensor.

- Đặt toàn bộ điều kiện trong supports_op, không cần đọc data lúc lập graph. `ggml/src/ggml-backend.cpp:1354,1436` ưu tiên backend đầu tiên hỗ trợ buffer và op. offload_op có thể NULL như BLAS. Cờ op_offload không bảo đảm tắt đường chọn theo buffer. Kiểm tra thứ tự khi bật đồng thời BLAS và FPGA, xác nhận placement bằng trace.
- Lỗi sau dispatch → trả GGML_STATUS_FAILED, scheduler truyền lỗi lên (:2421), không tự chạy lại CPU. Muốn retry phải tạo lại ngữ cảnh CPU từ trạng thái hợp lệ, tránh dùng KV hoặc output dở dang.

## 8. Thứ tự triển khai và kiểm thử dự kiến

1. Trước code, rà issue/PR trùng, trao đổi thiết kế lớn với maintainer và chủ dự án theo AGENTS.md, CONTRIBUTING.md. Xác nhận provenance, driver và nhận diện overlay V2.1.
2. Dựng registry, probe và policy. Test CPU-only OFF, ON không board, static/DL, có/không BLAS, decode và graph hỗn hợp. Xác nhận không đăng ký device giả.
3. Test pack/unpack bằng ramp, impulse, zero, ±127, outlier ở chunk cuối, tail M/N/K, chunks 1/2/128 và từ chối 129. Đối chiếu byte và C32 chính xác với golden V2.1 và dot INT64 độc lập.
4. Test DMA trên board với backpressure, lệch tốc độ hai kênh, lỗi TLAST, timeout, reset, lặp job và cạnh tranh context. Kiểm tra coherency và stale cache.
5. Chạy test-backend-ops MUL_MAT với CPU và FPGA. Trong test_mul_mat, m tương ứng N và n tương ứng M của báo cáo. Kiểm tra số case thực chạy, so F32 với CPU từ GGUF gốc, NMSE mặc định 5e-4, sai số tuyệt đối và NaN. Loại type không đạt, không nới ngưỡng chung.
6. Sau correctness mới thử LRU và đo Qwen2.5-0.5B, Gemma 3 1B, Llama 3.2 1B. So logits, perplexity, prefill theo microbatch, decode CPU, RSS đỉnh, hit rate và thời gian end-to-end với cùng GGUF/prompt. Ghi cấu hình, log tái lập, human review và khai báo AI trước PR.

## 9. Blocker và giới hạn

| Trạng thái | Vấn đề |
|---|---|
| BLOCKED — port trực tiếp | Chưa xác minh tác giả/license phần FPGA riêng và driver kernel. Ưu tiên viết mới từ đặc tả |
| BLOCKED — chạy board | Cần UAPI thật, mapping/coherency, quyền độc quyền, reset và nhận diện overlay. Bốn thanh ghi không có ID phiên bản. Không dùng sự tồn tại /dev/gemm_dma_buf hay /dev/mem làm bằng chứng V2.1 |
| UNVERIFIED | Sai số INT8 toàn K, nhất là activation outlier. Dù C32 đúng tuyệt đối, kết quả vẫn có thể lệch CPU. Cần thống nhất với upstream về chế độ opt-in cho phép tính gần đúng |
| UNVERIFIED | Loại tensor thực tế, CPU repack, RAM khả dụng, điểm hòa vốn và độ phủ ba model. Chưa có số liệu tăng tốc hoặc xác nhận chấp thuận upstream |
