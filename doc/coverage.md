# hh-rk-zynq7100-dev coverage

<!-- SPDX-License-Identifier: MIT OR Apache-2.0 -->
<!-- SPDX-FileCopyrightText: 2026 Howard M. Harte -->

[README](../README.md) · [Design](hh-rk-zynq7100-design.md)

## Collection

All 18 manifest benches pass with Verilator 5.049, native Windows MSVC,
and the shared runner. The baseline measures RTL simulation.

Collection tree: a pre-release revision of `pl/board/rtl/`, `pl/ddr/rtl/` and
`pl/sim/`. The published trees differ from it only in comments, so the
figures apply to them unchanged.

Coverage points are merged across instances by logical identity. From the
repository root, regenerate the measurements and table with:

```sh
python ../retrosim-build/tools/bench_suite.py pl/sim/suite.json --mode coverage --jobs 2 --output tmp/coverage
python pl/sim/cov_summary.py tmp/coverage/merged.dat --md
```

Replace the table below with the summary output; retain and review the collection
provenance and hole triage. `--missed` lists uncovered line and branch points.
Run the full suite when refreshing this baseline; a filtered run has a narrower
scope. Coverage is optional and is not a commit gate.

## Design RTL

| File | Line | Branch | Toggle |
|---|---:|---:|---:|
| `axi4_regs.v` |  93.3% (42/45) | 100.0% (78/78) |  50.0% (1035/2068) |
| `axi_bist.v` | 100.0% (35/35) | 100.0% (74/74) |  55.7% (1371/2462) |
| `axi_owner.v` | 100.0% (6/6) | 100.0% (140/140) |  50.1% (875/1748) |
| `axis_cdc_fifo.v` | 100.0% (13/13) | 100.0% (4/4) |  80.9% (212/262) |
| `cam_guard.v` | 100.0% (5/5) | 100.0% (18/18) |  33.7% (173/514) |
| `emio_pads.v` | -- | -- |  91.7% (22/24) |
| `eth_crc32.sv` | 100.0% (6/6) | 100.0% (4/4) | 100.0% (214/214) |
| `eth_mac_rx.sv` |  80.0% (8/10) |  70.0% (7/10) |  90.9% (211/232) |
| `eth_mac_tx.sv` |  91.7% (11/12) |  90.9% (20/22) |  92.6% (274/296) |
| `fan_ctrl.v` | 100.0% (8/8) | 100.0% (10/10) |  58.0% (153/264) |
| `fb_reader.v` | 100.0% (11/11) | 100.0% (40/40) |  26.6% (432/1624) |
| `freq_ctr.v` | 100.0% (10/10) | 100.0% (12/12) |  31.2% (95/304) |
| `gtx_prbs.v` |  97.8% (90/92) | 100.0% (70/70) |  63.9% (1622/2538) |
| `hdmi_out.v` | 100.0% (2/2) |  50.0% (1/2) |  91.1% (173/190) |
| `hdmi_rx_capture.v` | 100.0% (53/53) | 100.0% (52/52) |  63.5% (868/1366) |
| `video_timing.v` | 100.0% (2/2) | 100.0% (16/16) |  94.1% (111/118) |
| `video_tpg.v` | 100.0% (12/12) | 100.0% (26/26) |  74.2% (178/240) |
| **TOTAL** |  97.5% (314/322) |  99.0% (572/578) |  55.4% (8019/14464) |

## Hole triage

The two top levels are elaborated and linted separately, not simulated by
these benches. Their wiring and status multiplexers are outside this report.
Wide counters and data paths do not reach every upper bit in a short simulation.
The register bench covers core byte lanes, manual LED override, all strobe
masks on each sub-block, burst geometry and error responses under backpressure.
The remaining register line points are defaults. The four-bit core read index
has an explicit case for each of its 16 values. The write FSM resets to IDLE
and changes only among IDLE, DATA and RESP during normal bus transactions.

The AXI BIST benches cover both error-response counters at saturation, all
five watchdog stall points, ownership handover, busy configuration writes,
ACK qualification and unmapped accesses. The GTX bench covers isolation,
reserved-rate rejection and failure recovery on both ports. Its remaining
state-machine default is outside normal operation because reset, rate commands
and DRP responses only select named states. The register-read default also
serves write-only pulse addresses. Both pulse addresses read back zero in
simulation, although Verilator attributes no line hit to that default.

The HDMI capture benches cover held beats, frame truncation, capture enable
transitions, and recovery after saturation of the DE, HS and VS counters.
The framebuffer bench covers packed and padded line strides and drains up to
512 outstanding reads. Remaining branch points belong to the Ethernet MAC
and HDMI output logic. `pl/sim/coverage.vlt` excludes testbenches and behavioral
models. All listed RTL points remain in the report.
