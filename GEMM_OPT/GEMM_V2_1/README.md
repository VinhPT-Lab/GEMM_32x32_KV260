# GEMM V2.1

Primary accelerator. Independent M and N tile dimensions are 32, 64, 96 or 128. Each start consumes 1 to 128 chunks of K=64. Ping-pong feature and weight storage feeds the weight-stationary DSP48E2 array. The accumulator retains INT32 partial sums and the serializer emits INT32 results.

The production IP has the historical VLNV user.org:user:GEMM_V2:1.1. The board synthesis log identifies GEMM_top under ipshared/d719. All 14 RTL sources match rtl/ after line ending normalization, including tile.sv, memory.sv and reader.sv. The tile register at 0x0C selects M and N. The optional board/kv260_gemm.v adapter is a simulation source. Never package tb/fixed_v2 for production.

Read the [architecture](docs/ARCHITECTURE_V2_1.md), [register map](docs/SOFTWARE_INTERFACE.md), [verification](docs/VERIFICATION_REPORT.md) and [cycle reports](docs/PERFORMANCE_COMPARISON.md). Existing simulation and implementation evidence is offline. Board operation remains unverified.

## Simulation

Install Python 3 and NumPy. Set XILINX_VIVADO and put Vivado simulation tools on PATH. Run python verify.py mac, then repeat with dsp, sky, board, perf and v2 as needed. Run python compare.py after collecting the inputs. The v2 mode uses the isolated historical fixture in tb/fixed_v2. Vector generation lives in tb/golden.py. The clock.xdc and synth.tcl pair is for out-of-context synthesis only. Leave MAC_MODEL and SKY130 undefined for the board.

## Board build

From this directory use Vivado 2022.2, xck26-sfvc784-2LV-c and KV260 SOM board files 1.4. Run **vivado -mode batch -source vivado/build.tcl** in a clean copy. The script imports the captured [block design](vivado/GEMM_DSP_BD.bd), registers the packaged [IP](ip/component.xml), generates the wrapper and requests a bitstream and XSA in build/. Board clocks and interfaces come from the BD and IP constraints. Inspect IP status, generated paths, clock constraints and address assignments before accepting a new image. This reconstruction entry point is untested. Rebuilt artifacts require new identity verification.

See [implementation evidence](results/) and [synthesis provenance](results/ip_synthesis.txt). Decompress methodology.rpt.gz with gzip. Check SHA256SUMS from inside each of ip/ and results/. The source-deployment.sha256 file records the original board directory layout and is archival. Use the manifests under KV260_DEPLOY for transfer.

## PD Innovus 45nm

Flow PD (GPDK045, ring pad) giống bản V2.2: xem [PD45_README.md](PD45_README.md).
Flow PD 32nm (SAED32, Synopsys DC + ICC2, lõi không pad, 224 SRAM thật): xem [pd32_icc2/README.md](pd32_icc2/README.md). Dựng máy để chạy: [pd32_icc2/README_SETUP.md](pd32_icc2/README_SETUP.md).
