#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# T301 S7: unisim.v lints under verilator, and its PLLE2_BASE counts the right clocks (tests/sim/pll_model.v, iverilog). Needs verilator and iverilog.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
u="$ROOT/cores/example/sim/l2/unisim.v"
t="$(mktemp -d)"; trap 'rm -rf "$t"' EXIT
nice -n 15 verilator --lint-only -Wno-fatal -Wno-style --top-module PLLE2_BASE "$u"
nice -n 15 iverilog -g2012 -o "$t/pll" "$u" "$ROOT/tests/sim/pll_model.v"
out="$(vvp "$t/pll" | grep -E '^(PASS|FAIL)')"
echo "$out"
case "$out" in PASS*) ;; *) exit 1 ;; esac
