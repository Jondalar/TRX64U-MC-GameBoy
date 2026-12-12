#!/usr/bin/env python3
# SPDX-License-Identifier: CERN-OHL-S-2.0
# G10, the gateware's half (spec docs/specs/gba.md): judges tb_gba --rtc-test's line. The clock was written at the start; after
# `clocks` raw clocks (the cartridge clock counts seconds of the raw clock, ../../rtl/gba_clk.v's rate) the core's port must show it
# advanced by that many whole seconds (or one more: the second's
# phase at the write is unknown), with day, month, year (two digits: 99 goes to 00) and weekday carried as the calendar (Python's
# datetime) says; the program, which read it through the GPIO port in the frame before, must show the same or one second less. The hour's bit 7 (PM) is not checked.
#   check_rtc.py LOG [--frozen]     --frozen: the control, which expects the clock not to have moved; must fail
import datetime as dt
import os
import re
import sys
from fractions import Fraction


def raw_hz():
    # the raw clock as chisel/generate.sh hands it to the cartridge clock: cpu_clk's 100 MHz through gba_clk.v's MMCM, rounded
    v = open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "rtl", "gba_clk.v")).read()
    f = {n: Fraction(re.search(r"\.%s\(([0-9.]+)\)" % n, v).group(1)) for n in ("CLKFBOUT_MULT_F", "DIVCLK_DIVIDE", "CLKOUT0_DIVIDE_F")}
    return round(100000000 * f["CLKFBOUT_MULT_F"] / (f["DIVCLK_DIVIDE"] * f["CLKOUT0_DIVIDE_F"]))


def unbcd(v):
    return (v >> 4) * 10 + (v & 15)


def when(b, start_yy):
    """the time of the clock's bytes; the clock counts two-digit years, so a year below the start's is the next century"""
    yy = unbcd(b[0])
    return dt.datetime(2000 + yy + (100 if yy < start_yy else 0), unbcd(b[1]), unbcd(b[2]), unbcd(b[4] & 0x3F), unbcd(b[5]), unbcd(b[6]))


def show(b):
    return f"20{b[0]:02x}-{b[1]:02x}-{b[2]:02x} wd {b[3]:x} {b[4] & 0x3F:02x}:{b[5]:02x}:{b[6]:02x}"


def main():
    frozen = "--frozen" in sys.argv
    log = [a for a in sys.argv[1:] if a != "--frozen"][0]
    line = next((l for l in open(log) if l.startswith("rtc set")), None)
    if not line:
        print(f"FAIL clock: no result line in {log}")
        sys.exit(1)
    w = line.split()
    s = [int(x, 16) for x in w[2:10]]
    clocks = int(w[11])
    reg = [int(x, 16) for x in w[13:21]]
    prog = [int(x, 16) for x in w[22:29]]
    yy0 = unbcd(s[0])
    start = when(s, yy0)
    hz = raw_hz()
    k = clocks // hz
    want = [start] if frozen else [start + dt.timedelta(seconds=k), start + dt.timedelta(seconds=k + 1)]
    bad = []
    try:
        r = when(reg, yy0)
    except ValueError:
        r = None
    if r not in want:
        bad.append(f"the port shows {show(reg)}, want {' or '.join(str(x) for x in want)}")
    elif reg[3] != (s[3] + (r.date() - start.date()).days) % 7:
        bad.append(f"the port's weekday is {reg[3]}, want {(s[3] + (r.date() - start.date()).days) % 7}")
    elif reg[7] != s[7]:
        bad.append(f"the port's status is {reg[7]:02x}, want {s[7]:02x}")
    try:
        p = when(prog + [0], yy0)
    except ValueError:
        p = None
    if r and (p is None or not (r - dt.timedelta(seconds=1) <= p <= r) or prog[3] != reg[3] and p.date() == r.date()):
        bad.append(f"the program read {' '.join(f'{x:02x}' for x in prog)}, the port shows {show(reg)}")
    for b in bad:
        print(f"FAIL clock: {b}")
    if not bad:
        print(f"ok   clock: {show(s)} + {clocks} clocks ({clocks / hz:.2f} s) = {show(reg)}; the program read {show(prog + [0])}")
    sys.exit(1 if bad else 0)


if __name__ == "__main__":
    main()
