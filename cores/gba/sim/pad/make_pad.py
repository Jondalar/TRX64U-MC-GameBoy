#!/usr/bin/env python3
# SPDX-License-Identifier: CERN-OHL-S-2.0
# The button bench's program (spec docs/specs/gba.md G9): mode 3, then forever KEYINPUT (0x04000130) into the pixel at (0, 0), so the
# frame buffer shows the machine's own view of its ten buttons (bit set = released).
#   make_pad.py HEADER_SOURCE.gba OUT.gba
import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
from arm import Asm, image  # noqa: E402

a = Asm(0x080000C0)
a.mov(0, 0x04000000)                     # r0 = I/O
a.mov(1, 0x400)                          # DISPCNT: BG2 on
a.orr(1, 1, 3)                           # mode 3 (a 240 x 160 bitmap of BGR555)
a.strh(1, 0)
a.mov(2, 0x06000000)                     # r2 = VRAM, the pixel at (0, 0)
a.add(3, 0, 0x130)                       # r3 = KEYINPUT
a.label("loop")
a.ldrh(1, 3)                             # r1 = KEYINPUT
a.strh(1, 2)                             # pixel (0, 0) = r1
a.b("loop")

if __name__ == "__main__":
    open(sys.argv[2], "wb").write(image(sys.argv[1], a))
