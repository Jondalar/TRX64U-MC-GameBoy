#!/usr/bin/env python3
# SPDX-License-Identifier: CERN-OHL-S-2.0
# G10, the gateware's half (spec docs/specs/gba.md): a program that reads the cartridge clock as games do, through the GPIO port
# (0x080000C4 data, C6 direction, C8 control; pins SCK b0, SIO b1, CS b2) with the S-3511A's serial protocol (GBATEK "GBA Cart Real-Time
# Clock"): CS up, the command byte 0x65 (read date and time) MSB first, then 7 bytes LSB first (year, month, day, weekday, hour, minute,
# second, BCD). It does so forever and shows the 7 bytes as pixels 0-6 of line 0 in mode 3. The code starts at 0x100: 0xC4-0xC9 are the
# GPIO port.
#   make_rtc.py HEADER_SOURCE.gba OUT.gba
import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
from arm import Asm, LSL, LSR, MOV, ORR, NE, image, sh, shr  # noqa: E402

a = Asm(0x08000100)
a.mov(0, 0x04000000)                     # r0 = I/O
a.mov(1, 0x400)
a.orr(1, 1, 3)
a.strh(1, 0)                             # DISPCNT: mode 3, BG2
a.mov(4, 0x08000000)
a.orr(4, 4, 0xC4)                        # r4 = GPIO data
a.mov(1, 1)
a.strh(1, 4, 4)                          # control: the port reads back
a.label("frame")
a.mov(1, 7)
a.strh(1, 4, 2)                          # direction: SCK, SIO, CS out
a.mov(1, 1)
a.strh(1, 4)                             # SCK 1, CS 0
a.mov(1, 5)
a.strh(1, 4)                             # CS 1
a.mov(5, 0xA6)                           # 0x65 MSB first is 0xA6 LSB first
a.mov(6, 8)
a.label("send")
a.and_(7, 5, 1)
a.dp(MOV, 7, 0, sh(7, LSL, 1))
a.orr(8, 7, 4)
a.strh(8, 4)                             # SCK 0, SIO = the bit
a.orr(8, 7, 5)
a.strh(8, 4)                             # SCK 1: the clock takes it
a.dp(MOV, 5, 0, sh(5, LSR, 1))
a.subs(6, 6, 1)
a.b("send", NE)
a.mov(1, 5)
a.strh(1, 4, 2)                          # direction: SIO in
a.mov(10, 0x06000000)                    # r10 = the pixel
a.mov(9, 7)
a.label("byte")
a.mov(5, 0)
a.mov(6, 0)
a.label("bit")
a.mov(1, 4)
a.strh(1, 4)                             # SCK 0: the clock sets the bit
a.mov(1, 5)
a.strh(1, 4)                             # SCK 1
a.ldrh(7, 4)
a.dp(MOV, 7, 0, sh(7, LSR, 1))
a.and_(7, 7, 1)
a.dp(ORR, 5, 5, shr(7, LSL, 6))          # r5 |= bit << r6
a.add(6, 6, 1)
a.cmp(6, 8)
a.b("bit", NE)
a.strh_post(5, 10, 2)
a.subs(9, 9, 1)
a.b("byte", NE)
a.mov(1, 1)
a.strh(1, 4)                             # CS 0
a.b("frame")

if __name__ == "__main__":
    open(sys.argv[2], "wb").write(image(sys.argv[1], a))
