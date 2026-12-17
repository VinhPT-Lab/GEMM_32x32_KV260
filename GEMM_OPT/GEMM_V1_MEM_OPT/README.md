# V1 MEM_OPT fallback

Use this fallback to preserve the V1 arithmetic, INT8 output and software Shift Table path. **KEEP CURRENT BITSTREAM** within the [supported workloads](MEM_OPT_RESULTS/SUPPORTED_WORKLOADS.md). The identity decision is RTL_FUNCTIONALLY_VERIFIED. Equivalence of routed checkpoints and live KV260 execution remain unverified.

## Which sources to use

The board build uses [actual Vivado IP sources](ip/sources_1/imports/src/) from ipshared/87e9, including the original Control_register_file.v and packaged multiplier configuration. The 18 hashes are in [ip_sources.json](results/audit/ip_sources.json). The rtl/ and axi_ip/ directories preserve the reference used for simulation with baseline/rtl. Keep the two file sets separate. Historical Tcl under MEM_OPT_RESULTS and vivado/constraints describes reference workflows.

[Audit](results/audit/AUDIT.md) and [control diff](results/audit/control.diff) document the V1 GEMV integration left in the actual control source. The wrapper passes four address bits. Only 0x00, 0x04, 0x08 and 0x0C select V1 registers. Do not access 0x10, which may alias zero. The GEMV output is disconnected. [Synthesis queries](results/audit/ip.stats) and [netlist excerpts](results/audit/n_block.txt) show the direct five low bits of register 3 feeding N-block count. Both branches preserve these bits.

Three 512-word buffers need 9-bit addresses and 10-bit counts to represent full capacity. The final prefetch wraps explicitly. Two feeders hold 128 words each. For B=K_padded/32 and C=N_padded/32 require 2 <= M <= 128, 1 <= C <= 4, 1 <= B <= 16, M*B <= 512, 32*B*C <= 512 and M*C <= 512. See the [resize notes](MEM_OPT_RESULTS/RTL_CHANGELOG.md).

## Evidence and simulation

[19 trace pairs](MEM_OPT_RESULTS/logs/equivalence.csv) cover 117,449 matching cycles for baseline and reference. These are RTL traces. See [verification](MEM_OPT_RESULTS/VERIFICATION_REPORT.md) and [simulation commands](SOURCE_NOTES.md) for Python 3, Icarus Verilog 13 and the golden model. Run python MEM_OPT_RESULTS/scripts/verify.py in a scratch copy. Vendor models are external prerequisites.

Vivado reports 39,600 LUTs, 85,594 FFs, 44 BRAM tiles, 1,025 DSPs, WNS +3.046 ns, WHS +0.010 ns and zero routing errors. Total estimated on-chip power is 3.027 W. See DRC and methodology warnings before reuse.

## Board build

From this directory use Vivado 2022.2, xck26-sfvc784-2LV-c and KV260 SOM board files 1.4. Run **vivado -mode batch -source vivado/build.tcl** in a clean copy. The script imports the captured [block design](vivado/GEMM_DSP_BD.bd), registers the packaged [IP](ip/component.xml), generates the wrapper and requests a bitstream and XSA in build/. Board clocks and interfaces come from the BD and IP constraints. Inspect IP status, generated paths, clock constraints and address assignments before accepting a new image. This reconstruction entry point is untested. Rebuilt artifacts require new identity verification.

See [implementation evidence](results/) and [synthesis provenance](results/ip_synthesis.txt). Decompress methodology.rpt.gz with gzip. Check SHA256SUMS from inside each of ip/ and results/. The source-deployment.sha256 file records the original board directory layout and is archival. Use the manifests under KV260_DEPLOY for transfer.
