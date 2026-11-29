#!/usr/bin/env bash
# SPDX-License-Identifier: MIT OR Apache-2.0
# SPDX-FileCopyrightText: 2026 Howard M. Harte

set -eu
top=$(cd "$(dirname "$0")/../.." && pwd)
cd "$top"
build=${RETROSIM_BUILD:-$top/../retrosim-build}
if [ -f "$build/hooks/gate-env.sh" ]; then
    . "$build/hooks/gate-env.sh"
fi

case "${1:-}" in
    ''|--fix) ;;
    *) echo "usage: $0 [--fix]" >&2; exit 1 ;;
esac
if ! command -v verible-verilog-lint >/dev/null 2>&1 ||
   ! command -v verible-verilog-format >/dev/null 2>&1; then
    echo "lint.sh: Verible not found (set VERIBLE_ROOT or use PATH)" >&2
    exit 2
fi

sources() {
    find pl/board/rtl pl/ddr/rtl pl/sim -path pl/sim/stubs -prune -o "$@"
}

if [ "${1:-}" = --fix ]; then
    sources \( -name '*.v' -o -name '*.sv' \) -type f \
        -exec verible-verilog-format --flagfile=.verible.format --inplace {} +
fi

# Combine the common rules with the documented Verilog-2005 exceptions for .v.
legacy_rules=$(sed -n '/^-/p' .rules.verible_legacy_lint | paste -s -d , -)
sources -name '*.v' -type f \
    -exec verible-verilog-lint --rules_config=.rules.verible_lint --rules="$legacy_rules" {} +
sources -name '*.sv' -type f \
    -exec verible-verilog-lint --rules_config=.rules.verible_lint {} +
sources \( -name '*.v' -o -name '*.sv' \) -type f \
    -exec verible-verilog-format --flagfile=.verible.format --inplace --verify {} +
echo 'lint.sh: Verible lint and format PASS'
