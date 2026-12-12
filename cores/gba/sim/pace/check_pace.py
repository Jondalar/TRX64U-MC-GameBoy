#!/usr/bin/env python3
# SPDX-License-Identifier: CERN-OHL-S-2.0
# G13 (spec docs/specs/gba.md): judges tb_gba's pacing line "tb_gba: pace raw N granted T machine E samples V lag_max L held H".
#  - the pacing grants T of N raw clocks: the Game Boy Advance's 2^24 Hz per raw clock (../../rtl/gba_clk.v's rate), within 0.02 %
#    (TrxGba sets it 64 ppm above, so the filter's samples match the host's 48,003 Hz frames);
#  - the machine took E clocks: never more than granted, and at most the credit's cap (TrxGba maxCredits) fewer;
#  - its memories held it (H > 0) and the pacing owed clocks meanwhile (L > 0): the catching up was exercised;
#  - the filter gave V samples in E machine clocks: 48 kHz of machine time (48000 / 2^24 per clock), within 0.05 %.
#   check_pace.py LOG
import os
import re
import sys
from fractions import Fraction

CAP = 16383


def raw_hz():
    v = open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "rtl", "gba_clk.v")).read()
    f = {n: Fraction(re.search(r"\.%s\(([0-9.]+)\)" % n, v).group(1)) for n in ("CLKFBOUT_MULT_F", "DIVCLK_DIVIDE", "CLKOUT0_DIVIDE_F")}
    return 100000000 * f["CLKFBOUT_MULT_F"] / (f["DIVCLK_DIVIDE"] * f["CLKOUT0_DIVIDE_F"])


log = sys.argv[1]
m = re.search(r"tb_gba: pace raw (\d+) granted (\d+) machine (\d+) samples (\d+) lag_max (\d+) held (\d+)", open(log, errors="replace").read())
if not m:
    print(f"FAIL pace: no pacing line in {log}")
    sys.exit(1)
n, t, e, v, lag, held = map(int, m.groups())
want = 2 ** 24 / float(raw_hz())
bad = []
if not n or abs(t / n / want - 1) > 2e-4:
    bad.append(f"granted {t} of {n} raw clocks = {t / max(n, 1):.6f}, the machine's rate wants {want:.6f}")
if e > t or t - e > CAP:
    bad.append(f"the machine took {e} clocks, {t} were granted (it may take at most as many, and at most {CAP} fewer)")
if not held or not lag:
    bad.append(f"the memories held the machine {held} clocks, the pacing owed {lag} at most: the catching up was not exercised")
if not e or abs(v / e / (48000 / 2 ** 24) - 1) > 5e-4:
    bad.append(f"{v} samples in {e} machine clocks = {v / max(e, 1) * 2 ** 24:.1f} Hz of machine time, not 48000")
for b in bad:
    print(f"FAIL pace: {b}")
if not bad:
    print(f"ok   pace: {t} of {n} raw clocks granted ({t / n * float(raw_hz()):.0f} Hz), {e} taken, held {held}, owed {lag} at most, "
          f"{v} samples ({v / e * 2 ** 24:.1f} Hz of machine time)")
sys.exit(1 if bad else 0)
