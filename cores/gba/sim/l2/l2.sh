#!/usr/bin/env bash
# SPDX-License-Identifier: CERN-OHL-S-2.0
# The layer2 bench of the GBA core as ci/lint.sh core:gba calls it (no arguments): run.sh l2, which runs the bench of both cores,
# ../../../gameboy/sim/l2/l2.sh, for this core with the user's BIOS from GBA_BIOS (without it run.sh says so and skips, spec D7).
set -euo pipefail
exec "$(cd "$(dirname "$0")/.." && pwd)/run.sh" l2
