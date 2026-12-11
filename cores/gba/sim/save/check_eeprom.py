#!/usr/bin/env python3
# SPDX-License-Identifier: CERN-OHL-S-2.0
# G9, the EEPROM save file's layout: where make_eeprom.py's blocks are in the save memory the core keeps (tb_gba --save-out, as the app
# writes it to the save file). Reported, and checked against the layout other emulators' .sav files use for EEPROM: block n at byte 8n,
# its 64 bits in the order they were sent (the first bit is bit 7 of byte 0).
#   check_eeprom.py SAVE
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from make_eeprom import BLOCKS, data  # noqa: E402


def main():
    s = open(sys.argv[1], "rb").read()
    bad = 0
    for k in BLOCKS:
        want, got = data(k), s[8 * k:8 * k + 8]
        if got != want:
            bad += 1
            hit = s.find(want)
            rev = s.find(want[::-1])
            print(f"FAIL eeprom file: block {k:#05x} at byte {8 * k:#06x} is {got.hex()}, want {want.hex()}"
                  f" (found as sent at {hit:#x}, byte-reversed at {rev:#x})")
    if not bad:
        print(f"ok   eeprom file: {len(BLOCKS)} blocks at 8 x block, bits in the order sent (the common .sav layout)")
    sys.exit(1 if bad else 0)


if __name__ == "__main__":
    main()
