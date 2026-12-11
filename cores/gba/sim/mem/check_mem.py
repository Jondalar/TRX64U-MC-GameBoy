#!/usr/bin/env python3
# SPDX-License-Identifier: CERN-OHL-S-2.0
# G4: reads a make_mem.py program's result words from its picture (tb_gba --out) and checks them against what make_mem.py computes.
#   check_mem.py romwalk|ewrun PPM
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import make_mem  # noqa: E402

NAMES = {"romwalk": ["the MiB in order", "8 KiB + 2 apart", "past the image 1", "past the image 2", "copied into EWRAM"],
         "ewrun": ["the rounds", "the 128 KiB"]}


def main():
    prog, ppm = sys.argv[1], sys.argv[2]
    want = make_mem.EXPECT[prog]()
    d = open(ppm, "rb").read()
    p = d[d.index(b"255\n") + 4:]
    n = 4 * len(want)
    pix = [(p[3 * k] >> 3) | (p[3 * k + 1] >> 3) << 5 for k in range(n + 1)]
    if pix[n] != make_mem.DONE:
        print(f"FAIL {prog}: the program did not finish (pixel {n} is {pix[n]:03X})")
        sys.exit(1)
    got = [int.from_bytes(bytes(v & 0xFF for v in pix[4 * k:4 * k + 4]), "little") for k in range(len(want))]
    bad = [f"{NAMES[prog][k]} {got[k]:08X}, want {want[k]:08X}" for k in range(len(want)) if got[k] != want[k]]
    print(f"{'FAIL' if bad else 'ok  '} {prog}: {', '.join(bad) if bad else ', '.join(f'{x:08X}' for x in got)}")
    sys.exit(1 if bad else 0)


if __name__ == "__main__":
    main()
