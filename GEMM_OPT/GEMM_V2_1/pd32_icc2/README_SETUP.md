# Dựng máy để chạy flow 32nm (SAED32, Fusion Compiler)

File này giúp một máy mới chạy được `pd32_icc2` giống máy gốc của nhóm. Làm lần lượt từ bước 1 tới bước 6. Bước nào không ra đúng kết quả ghi bên dưới thì dừng lại và xem mục [Lỗi hay gặp](#lỗi-hay-gặp).

Máy gốc là một máy Linux trong lab. Máy lab khác thường có sẵn tool và thư viện ở cùng đường dẫn, nên chủ yếu là kiểm lại chứ không phải cài. Không có Fusion Compiler và license thì không chạy được flow này.

## Máy gốc có gì

| Thứ | Máy gốc | Lệnh xem trên máy bạn |
|---|---|---|
| Hệ điều hành | AlmaLinux 8.10 | `cat /etc/os-release` |
| CPU, RAM | 28 CPU, 15 GB RAM | `nproc` và `free -h` |
| Chỗ trống | `/tmp` còn 57 GB (cần ít nhất 20 GB) | `df -h /tmp ~` |
| Tổng hợp và PnR | Fusion Compiler W-2024.09 | `ls /home/synopsys/tools/fusioncompiler` |
| Tạo thư viện SRAM và pad | `icc2_lm_shell` của ICC2 V-2023.12-SP5-1 | `ls /home/synopsys/tools/icc2` |
| License | Fusion Compiler, do người quản lý máy cấp | bước 1 |
| Thư viện | SAED32: 4 bộ NDM, tech file, TLU+ | bước 2 |
| Bộ EDK (cho 3 loại SRAM to và pad) | `SAED32nm_EDK_08_2025`, bung ra khoảng 18 GB | bước 2 |

Fusion Compiler làm cả tổng hợp lẫn PnR, vì Design Compiler trên máy gốc báo `DCSH-1` (không bật được). Máy gốc không có `git`, code tải bằng `curl`.

## Bước 1. Mở được Fusion Compiler

Mở terminal và nạp môi trường tool theo hướng dẫn của người quản lý máy. Trên máy trạm giống máy gốc là hai lệnh dưới, gõ trong mỗi terminal mới. Bỏ qua bước này thì tool báo `Unable to get shell start-up license keys`:
```bash
csh
```
```csh
source /home/synopsys/tools/SNPS_run_tools_client.csh
```
Gõ `csh` lần nữa về sau sẽ mất các biến đã đặt, khi đó phải nạp lại từ đầu. Sau đó xem mình đang ở shell nào, cột cuối ghi `csh`, `tcsh` hoặc `bash`:
```bash
ps -p $$
```

Dán khối đúng với shell đó. Nếu là **csh** hoặc **tcsh**:
```csh
setenv PATH /home/synopsys/tools/fusioncompiler/W-2024.09/bin:/home/synopsys/tools/icc2/V-2023.12-SP5-1/bin:${PATH}
setenv SAED_REF /home/synopsys/DEMO/IMPLEMENTATION/ICC2_BLI_2022.03/ref
setenv SYN fc
setenv PNR_SHELL fc_shell
setenv CORES 16
```
Nếu là **bash**:
```bash
export PATH=/home/synopsys/tools/fusioncompiler/W-2024.09/bin:/home/synopsys/tools/icc2/V-2023.12-SP5-1/bin:$PATH
export SAED_REF=/home/synopsys/DEMO/IMPLEMENTATION/ICC2_BLI_2022.03/ref
export SYN=fc PNR_SHELL=fc_shell CORES=16
```
Máy cài phiên bản khác thì sửa lại tên thư mục cho đúng. `CORES` không được lớn hơn số CPU của máy.

Thử mở tool:
```bash
fc_shell
```
Thấy dấu nhắc `fc_shell>` là được. Gõ `exit` để thoát rồi mới làm tiếp.

Các biến này chỉ có tác dụng trong terminal đang mở. Mở terminal khác thì phải nạp môi trường và dán lại. Các lệnh từ đây trở xuống gõ giống nhau ở cả hai shell.

## Bước 2. Kiểm thư viện SAED32

```bash
ls $SAED_REF/CLIBs $SAED_REF/tech
```
Phải có đủ các file sau, thừa file khác không sao:
```text
CLIBs/  saed32_rvt.ndm  saed32_hvt.ndm  saed32_lvt.ndm  saed32_sram_lp.ndm
tech/   saed32nm_1p9m.tf
        saed32nm_1p9m_Cmax.lv.tluplus  saed32nm_1p9m_Cmin.lv.tluplus
        saed32nm_tf_itf_tluplus.map
        saed32nm_ant_1p9m.tcl
```
Riêng `saed32nm_ant_1p9m.tcl` thiếu thì vẫn chạy được, nhưng flow sẽ không kiểm lỗi antenna.

Máy không có thư mục đó, hoặc thư mục thiếu file, thì tìm chỗ khác. Lệnh này có thể mất vài phút:
```bash
sh -c 'find / -type d -name saed32_rvt.ndm 2>/dev/null'
```
`SAED_REF` là thư mục **chứa** `CLIBs/`. Ví dụ tìm ra `/data/saed32/CLIBs/saed32_rvt.ndm` thì `SAED_REF` là `/data/saed32`. Đặt lại biến này như ở bước 1 rồi chạy lại lệnh `ls` ở trên. Tìm không ra thì chép hai thư mục `CLIBs/` và `tech/` từ một máy lab đang chạy được, qua USB hoặc `scp`.

Máy gốc chạy bằng một bản chép riêng của bộ này, chưa so từng file với bản dùng chung ở `/home/synopsys/DEMO`. Muốn chắc hai máy dùng cùng một bộ, chạy lệnh dưới trên cả hai rồi so cột số đầu tiên. Khác số ở file NDM thì diện tích và timing giữa hai máy không so được với nhau.
```bash
(cd $SAED_REF; find CLIBs tech -type f | sort | xargs cksum)
```

Thiết kế dùng 76 SRAM loại to. Thư viện của lab chưa chắc có 3 loại này, nên lần chạy đầu script tự tạo thư viện SRAM từ bộ EDK. Kiểm máy có bộ đó chưa:
```bash
ls ~/PDK_SYNOPSYS/*/*/SAED32_EDK/lib/sram
```
Thấy `lef` và `db_nldm` là được. Bộ EDK để ở chỗ khác thì đặt thêm biến `EDK_SRAM` bằng đường dẫn tới thư mục `sram`. Máy không có bộ EDK thì đặt biến `SRAM_SET` bằng `small`: flow dùng 224 SRAM nhỏ có sẵn trong thư viện của lab, chip to hơn khoảng 21%. Hai người dùng hai bộ SRAM khác nhau thì không so kết quả với nhau được.

## Bước 3. Lấy code

Chạy trong `/tmp`, vì `/home` của máy lab gần đầy. Lệnh dưới tải nhánh `gemm-opt` (khoảng 80 MB) rồi chỉ giữ hai thư mục cần dùng, chưa tới 1 MB:
```bash
mkdir -p /tmp/gemm_$USER
curl -fsSL https://github.com/VinhPT-Lab/GEMM_32x32_KV260/archive/refs/heads/gemm-opt.tar.gz | tar xz -C /tmp/gemm_$USER --strip-components=3 --wildcards '*/GEMM_OPT/GEMM_V2_1/pd32_icc2/*' '*/GEMM_OPT/GEMM_V2_1/pd45_chip/*'
cd /tmp/gemm_$USER/pd32_icc2
```
Hai thư mục `pd32_icc2` và `pd45_chip` phải nằm cạnh nhau, vì RTL của lõi nằm trong `pd45_chip/rtl`.

Hai người dùng chung một tài khoản trên cùng một máy thì đổi `gemm_$USER` thành tên riêng, nếu không sẽ ghi đè kết quả của nhau.

Khi có bản code mới, chạy lại lệnh `curl`. Code và `config.sh` bị ghi đè, còn kết quả trong `runs/` vẫn giữ. Đang có lượt chạy dở thì chờ nó xong, vì bước sau của lượt đó sẽ dùng nhầm script mới.

## Bước 4. Kiểm môi trường

```bash
./run_icc2.sh check
```
Mất vài giây. Dòng cuối phải bắt đầu bằng `CHECK_ENV fail=0`. Các dòng `WARN` về license trống, `TLU_NOM`, `GDS_*` là bình thường, máy gốc cũng có.

```bash
./run_icc2.sh preflight
```
Lệnh này mở Fusion Compiler thật để thử license, tên lệnh, NDM và TLU+. Mất 1 đến 2 phút. Lần đầu lâu hơn, vì phải tạo thư viện SRAM trước (có dòng `SRAMLIB_OK`); đừng bấm Ctrl+C lúc đó. Dòng cuối phải là `PREFLIGHT_OK`.

## Bước 5. Chạy thử bản nhỏ

`smoke` chạy đúng script của bản lớn trên một thiết kế rất nhỏ, từ tổng hợp tới signoff. Nó tìm ra lệnh lỗi trước khi mất thời gian cho bản lớn.
```bash
nohup ./run_icc2.sh smoke >& smoke.log &
```
```bash
tail -F smoke.log
```
Bấm Ctrl+C để thôi xem, tool vẫn chạy tiếp. Khi chạy xong, log in ra một bảng, mỗi bước một dòng. Bảng này cũng được ghi vào `runs_smoke/smoke.txt`. Xem dòng cuối của bảng:

- `SMOKE_OK`: mọi bước đều chạy tới cuối, sang bước 6 được. Nếu trong bảng còn `FAIL`, hoặc cột `Error` hay `WARNING_TRY` khác 0, thì vẫn đi tiếp nhưng gửi `smoke.txt` cho nhóm.
- `SMOKE_FAIL`: có lệnh hỏng khiến flow phải dừng. Gửi `smoke.txt` cho nhóm, chưa chạy bước 6.

## Bước 6. Chạy bản thật

Chạy tới hết floorplan trước, vì phần nối nguồn cho SRAM là chỗ dễ hỏng nhất:
```bash
nohup ./run_icc2.sh all --to floorplan >& run.log &
```
```bash
tail -F run.log
```
Chạy xong thì cuối `run.log` có phần `==== tóm tắt`. Dừng giữa chừng thì dòng cuối bắt đầu bằng `!!`. Chờ chạy xong hẳn, thấy `GATE pwr: PASS` rồi mới chạy phần còn lại:
```bash
nohup ./run_icc2.sh all --from place --to signoff >& run2.log &
```
`run.log` chỉ có dòng chính. Log đầy đủ của tool nằm ở `runs/log/fc.log` (tổng hợp) và `runs/log/icc2.log` (PnR).

Xem có Fusion Compiler nào đang chạy trên máy không. Cột đầu là tên người chạy, chỉ in dòng tiêu đề nghĩa là không có ai:
```bash
ps -fC dgcom_exec
```
Dừng hẳn. Hai lệnh này dừng mọi phiên của tài khoản bạn trên máy đó, kể cả của người đang dùng chung tài khoản:
```bash
pkill -u $USER -f run_icc2.sh
pkill -u $USER dgcom_exec
```

## Đọc kết quả

| Muốn biết | Mở |
|---|---|
| Từng bước đạt hay không, số đo của mỗi bước | `runs/qor.csv`, hoặc gõ `./run_icc2.sh report` |
| Tóm tắt cuối (sau signoff) | `runs/summary.txt` |
| Báo cáo của một bước | `runs/reports/<bước>/` |
| Netlist, DEF, SPEF, SDF | `runs/out/` |

`GATE <bước>: FAIL` nghĩa là bước đó chạy xong nhưng chưa đạt ngưỡng. Kết quả vẫn được lưu, và script in sẵn lệnh để đi tiếp ở dòng bắt đầu bằng `>>`. Ý nghĩa từng bước, ngưỡng và các tham số chỉnh được nằm trong [README.md](README.md).

AlmaLinux mặc định dọn file trong `/tmp` không dùng quá 10 ngày. Chạy xong nên chép `runs/qor.csv`, `runs/summary.txt` và `runs/reports/` ra chỗ khác.

## Lỗi hay gặp

Hầu hết các dòng dưới đã gặp trên máy gốc. Ba dòng về SRAM là trường hợp script tự báo.

| Thấy | Nguyên nhân | Cách làm |
|---|---|---|
| `Unable to get shell start-up license keys` | Terminal này chưa có license | Quay lại terminal đã mở được `fc_shell`, hoặc nạp lại môi trường của lab. Vẫn lỗi thì hỏi người quản lý máy |
| `Design Compiler is not enabled. (DCSH-1)` | Flow đang gọi Design Compiler | Đặt lại `SYN` và `PNR_SHELL` như bước 1 |
| `fc_shell: Command not found`, hoặc `không có 'fc_shell' trong PATH` | Chưa đặt `PATH` trong terminal này | Dán lại khối lệnh ở bước 1 |
| `SRAM_LEF = '' không có`, hoặc `SRAM_DB cần 4 file` | Không thấy bộ EDK | Đặt `EDK_SRAM`, hoặc đặt `SRAM_SET` bằng `small` (bước 2) |
| `icc2_lm_shell không tạo được NDM sram` | Bước tạo thư viện SRAM hỏng | Gửi nhóm 40 dòng cuối của `runs/log/sramlib.log`. Muốn chạy tiếp ngay thì đặt `SRAM_SET` bằng `small` |
| `block gemm_io_pwr có 224 SRAM, SRAM_SET đang đặt cần 76` | Kết quả trong `runs/` là của bộ SRAM khác | Chạy lại từ synth, hoặc đặt `SRAM_SET` về đúng bộ đã chạy |
| `NDM_STD = '/saed32_rvt.ndm' không có` | `SAED_REF` trống hoặc trỏ sai, ví dụ trỏ vào bộ EDK | Trỏ vào thư mục chứa `CLIBs/` (bước 2) |
| `Ambiguous output redirect.` | Gõ kiểu bash `> run.log 2>&1` trong csh | Dùng `>& run.log` |
| `unknown command 'env' (CMD-005)` | Đang gõ lệnh Linux bên trong `fc_shell>` | Gõ `exit` trước |
| `tail: cannot open 'run.log'` | Đang đứng ở thư mục khác, hoặc lệnh chạy chưa bắt đầu | `cd /tmp/gemm_$USER/pd32_icc2` rồi gõ `jobs` |
| `File too large (27)` khi chép ra USB | USB định dạng FAT32, không chứa được file trên 4 GB | Cắt nhỏ: `split -b 3900M ten.zip ten.zip.part_`, sang máy kia ghép lại: `cat ten.zip.part_* > ten.zip` |
| `đĩa trống 3 GB (< 20 GB)` | Đang chạy trong `/home` | Làm lại bước 3 trong `/tmp` |
| `SYN WNS` rất âm (máy gốc ra −5827) | Sau tổng hợp chưa chèn buffer nên số này chưa có nghĩa | Bỏ qua, xem timing từ bước place |
| `GATE pwr: FAIL` | SRAM chưa nối đủ nguồn, còn dây nguồn treo, hoặc lưới nguồn sinh thêm DRC | Gửi nhóm `runs/reports/pwr/pg_probe.txt` và các dòng `PWR`, `GATE` trong `run.log` |

## Chạy chung

- Mỗi máy lab chỉ có 15 GB RAM, nên một máy chỉ chạy một phiên một lúc. Riêng tổng hợp đã dùng khoảng 4 GB. Trước khi chạy, xem có ai đang dùng không bằng `ps -fC dgcom_exec`.
- Mỗi người thử một tham số khác nhau và ghi tên mình vào kết quả. Ví dụ An thử mật độ lõi 0,65:
  ```bash
  env LABEL=an CORE_UTIL=0.65 nohup ./run_icc2.sh all --from floorplan >& run.log &
  ```
  Tên nằm ở cột `tag` của `runs/qor.csv`. Gửi nhau file này để so.
- Báo lỗi cho nhóm thì gửi kèm: `runs_smoke/smoke.txt` hoặc các dòng `GATE`, `ERROR_STOP`, và 40 dòng cuối của log đang lỗi.
- Sửa script thì tạo nhánh riêng rồi mở pull request vào `gemm-opt`.
- Không đưa lên GitHub hay chỗ công khai: thư viện SAED32 và EDK (của Synopsys, chỉ dùng cho học tập), thư mục `runs/`, log, file license, và báo cáo khảo sát máy của `tools/find_on_server.sh`. Log và báo cáo đó có tên máy và địa chỉ server license.

## Bản full chip có vòng pad (tuỳ chọn)

Chạy xong bản lõi rồi mới làm phần này. Pad lấy từ thư mục `SAED32_EDK/lib/io_std` của bộ EDK ở bước 2. Đặt bộ này trong `~/PDK_SYNOPSYS/32nm/` thì script tự tìm thấy. Để ở chỗ khác thì đặt biến `EDK_IO` bằng đường dẫn tới thư mục `io_std`.
```bash
env CHIP=1 ./run_icc2.sh check
env CHIP=1 ./run_icc2.sh smoke
```
Ra `SMOKE_OK` thì chạy bản thật. Kết quả nằm trong `runs_chip/`, tách riêng với bản lõi:
```bash
env CHIP=1 nohup ./run_icc2.sh >& run_chip.log &
```

## Đã chạy thật tới đâu

Tính tới 22/12/2026, trên Fusion Compiler W-2024.09:

| Bước | Kết quả trên máy gốc |
|---|---|
| check, sramlib, preflight | Đạt |
| smoke | Chạy đủ mọi bước trong khoảng 7 phút. Lần đầu signoff còn FAIL, script đã sửa, chưa chạy lại trọn |
| synth | Đạt, đủ 76 SRAM, 249.322 cell |
| floorplan | Đạt: 76/76 SRAM có nguồn, DRC lưới nguồn 0, dây nguồn treo 0, khoảng 5 phút |
| place bản lớn | Chạy xong trong khoảng 38 phút với 16 luồng, cần khoảng 7 GB RAM. Setup dương ở cả hai góc chậm; nghẽn dây 1,05%, vượt nhẹ ngưỡng 1,0% nên cổng báo FAIL |
| cts, route, signoff bản lớn, `CHIP=1` | Chưa chạy trên tool thật |

Chưa ai chạy hết bản lớn trên tool thật nên chưa có tổng thời gian để báo trước. Gặp lỗi từ `place` trở đi thì nhiều khả năng do script chứ không phải do máy bạn. Hãy gửi log cho nhóm.
