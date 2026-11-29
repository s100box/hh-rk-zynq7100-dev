# RK-ZYNQ7100 PL verification

<!-- SPDX-License-Identifier: MIT OR Apache-2.0 -->
<!-- SPDX-FileCopyrightText: 2026 Howard M. Harte -->

Automated checks for the board and DDR programmable-logic designs.

## Documentation

| Document | Contents |
|---|---|
| [Verification guide](../../doc/verification.md) | Bench inventory, test strategy, elaboration, lint, and coverage. |
| [Design](../../doc/hh-rk-zynq7100-design.md) | Interfaces and hardware validation. |
| [Shared host services](https://github.com/s100box/retrosim-build/blob/main/doc/host-services.md) | Manifest runner and coverage contracts. |

## Repository layout

| Path | Contents |
|---|---|
| `benches/` | One source list per testbench. |
| `suite.json` | Consumer compiler options, verdict pattern and resource limits. |
| `run.sh` | Simulation, elaboration, lint, and inference gate. |
| `lint.sh` | Verible lint and release formatter check. |
| `cov.sh`, `coverage.vlt` | Optional Verilator coverage. |

## Requirements

Python, Icarus Verilog and the sibling `retrosim-build` are required.
Verilator and Yosys enable additional checks;
their absence is reported as a skip. Coverage also needs Verilator with
`--timing`, a C++ toolchain, and Python. See the root
[requirements](../../README.md#requirements).

## Getting started

From the repository root:

```sh
pl/sim/run.sh
```

On Windows, put the OSS CAD Suite's `bin` on PATH; the runner adds its `lib`
directory. Run the gate before synthesis.

## Verification

The runner exits nonzero if a check fails. See the
[verification guide](../../doc/verification.md) for individual checks,
stub regeneration, optional coverage commands, and recorded coverage limits.

### RTL style

Run `pl/sim/lint.sh` to check style or `pl/sim/lint.sh --fix` to apply
the formatter before linting. Set `VERIBLE_ROOT` to the Verible install
directory, or put `verible-verilog-lint` and `verible-verilog-format` on
`PATH`. The command exits 2 if either tool is missing. The commit hook
reports that skip and still runs the applicable functional checks.

The gate covers `.v` and `.sv` in `pl/board/rtl`, `pl/ddr/rtl`, and
`pl/sim`, including benches and behavioral models. It excludes
`pl/sim/stubs`, which contains generated interfaces and vendor primitive
stand-ins. Vivado-generated IP and vendor sources outside these directories
are also outside its scope.

`.verible.format` uses the shared 100-column release profile.
`.rules.verible_lint` preserves the project's parameter naming convention.
The `.v` files also use `.rules.verible_legacy_lint` to retain Verilog-2005
syntax and established declaration semantics. Inline waivers preserve the
GTX generate hierarchy and the seeded testbench random sequence.

## License

See the repository [license](../../README.md#license).
