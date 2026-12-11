#!/usr/bin/env python3
# SPDX-License-Identifier: CERN-OHL-S-2.0
# G8, the sound bench's program (spec docs/specs/gba.md): after a silence, each sound source alone for PART frames, then everything off.
# The registers as GBATEK ("GBA Sound Controller") documents them: the four PSG channels at the Game Boy's frequencies (square 1 and 2:
# 131072 / (2048 - n) Hz, wave: 65536 / (2048 - n) Hz over 32 samples, noise: 7-bit LFSR at 524288 / 0.5 / 2^(s+1) Hz, period 127),
# then direct sound A fed by DMA 1 from a square wave in the cartridge (timer 0 at 2^24 / 512 = 32768 Hz, 64 samples a period: 512 Hz).
#   make_sound.py HEADER_SOURCE.gba OUT.gba
import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
from arm import EQ, NE, Asm, image  # noqa: E402

PART = 30                                                # frames a part (0.50 s)
QUIET = 60                                               # frames of silence first: the checker's start mark
WAVE = 0x08001000                                        # direct sound A's samples in the cartridge
PARTS = [                                                # name, frequency (None: silence)
    ("square 1", 131072 / (2048 - 1750)),
    ("square 2", 131072 / (2048 - 1899)),
    ("wave", 65536 / (2048 - 1922)),
    ("noise", 524288 / 0.5 / 2 ** 5 / 127),
    ("direct A", 2 ** 24 / 512 / 64),
    ("off", None),
]

a = Asm(0x08000100)


def wait(frames):
    """`frames` times: VCOUNT reaches 160, then leaves it"""
    a.mov(9, frames)
    top = a.label()
    l1 = a.label()
    a.ldrh(1, 0, 0x06)
    a.cmp(1, 160)
    a.b(l1, NE)
    l2 = a.label()
    a.ldrh(1, 0, 0x06)
    a.cmp(1, 160)
    a.b(l2, EQ)
    a.subs(9, 9, 1)
    a.b(top, NE)


a.mov(0, 0x04000000)                     # r0 = I/O
a.add(4, 0, 0x100)                       # r4 = the timers (a halfword transfer reaches 255 bytes past its base)
a.set16(0, 0x84, 0x0080)                 # SOUNDCNT_X: the sound on (first: the other registers are read-only while it is off)
a.set16(0, 0x80, 0xFF77)                 # SOUNDCNT_L: PSG volume 7 both sides, all four channels on both sides
a.set16(0, 0x82, 0x0B06)                 # SOUNDCNT_H: PSG 100 %, A 100 %, A on both sides from timer 0, A's FIFO reset
wait(QUIET)
a.set16(0, 0x60, 0x0000)                 # square 1: no sweep, duty 50 %, volume 15, n = 1750
a.set16(0, 0x62, 0xF080)
a.set16(0, 0x64, 0x8000 | 1750)
wait(PART)
a.set16(0, 0x62, 0x0000)                 # its DAC off: the channel stops
a.set16(0, 0x68, 0xF080)                 # square 2: duty 50 %, volume 15, n = 1899
a.set16(0, 0x6C, 0x8000 | 1899)
wait(PART)
a.set16(0, 0x68, 0x0000)
a.set16(0, 0x70, 0x0040)                 # wave: bank 1 plays, so bank 0 is the one written; DAC off
for i in range(8):                       # a saw over the 32 samples: 0 0 1 1 ... 15 15
    lo, hi = 2 * i, 2 * i + 1
    a.set16(0, 0x90 + 2 * i, (hi << 4 | hi) << 8 | (lo << 4 | lo))
a.set16(0, 0x70, 0x0080)                 # bank 0 plays, 32 samples, DAC on
a.set16(0, 0x72, 0x2000)                 # volume 100 %
a.set16(0, 0x74, 0x8000 | 1922)
wait(PART)
a.set16(0, 0x70, 0x0000)
a.set16(0, 0x78, 0xF000)                 # noise: volume 15
a.set16(0, 0x7C, 0x8048)                 # shift 4, 7-bit, divisor 0
wait(PART)
a.set16(0, 0x78, 0x0000)
a.load(2, WAVE)                          # direct sound A: DMA 1 from the samples to FIFO A, timer 0 at 32768 Hz
a.str_(2, 0, 0xBC)
a.load(2, 0x040000A0)
a.str_(2, 0, 0xC0)
a.set16(4, 0x00, 0xFE00)
a.set16(0, 0xC6, 0xB640)                 # DMA 1: on, sound FIFO timing, 32 bit, repeat, destination fixed
a.set16(4, 0x02, 0x0080)                # timer 0 on
wait(PART)
a.set16(4, 0x02, 0x0000)                # timer 0 off: the FIFO is no longer read
a.set16(0, 0xC6, 0x0000)
a.set16(0, 0x84, 0x0000)                 # all off
wait(PART)
a.label("end")
a.b("end")

if __name__ == "__main__":
    period = bytes([0x40] * 32 + [0xC0] * 32)            # signed 8-bit: +64 then -64
    open(sys.argv[2], "wb").write(image(sys.argv[1], a, size=0x10000, extra=[(WAVE - 0x08000000, period * (0x8000 // 64))]))
