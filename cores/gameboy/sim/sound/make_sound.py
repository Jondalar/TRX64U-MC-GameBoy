#!/usr/bin/env python3
# SPDX-License-Identifier: CERN-OHL-S-2.0
# The sound bench (spec docs/specs/gameboy.md S8): a table for banks.asm's interpreter (see banks/make_banks.py) that plays each channel
# alone for 0.875 s after 0.875 s of silence, then switches the sound off; check_sound.py measures every part of the recording.
#
#   make_sound.py INTERPRETER.bin OUT.gb      a 32 KiB image without a mapper
import sys

TABLE = 0x0200
# the parts, in order: name, the period the recording must show in 48 kHz samples (None: silence)
PARTS = [
    ("square 1", 48000 / (131072 / (2048 - 1750))),     # 439.8 Hz
    ("square 2", 48000 / (131072 / (2048 - 1899))),     # 879.7 Hz
    ("wave", 48000 / (65536 / (2048 - 1922))),          # 520.1 Hz: 32 samples of a saw a period
    ("noise", 48000 / (524288 / 2 ** 4 / 127)),         # 7-bit LFSR at 32768 Hz: a period of 127 steps, 258.0 Hz
    ("off", None),
]
WAIT = 2                                                # 2 x 0.4375 s a part


def table(double):
    b = bytearray([4] if double else [])                 # double speed first: the waits count twice the rounds
    w = lambda r, v: b.extend([1, r & 255, 0xFF, v])
    wait = lambda: b.extend([3, WAIT * (2 if double else 1)])
    w(0x26, 0x00)                                        # the boot ROM's sound off, then a silence that marks the start
    wait()
    w(0x26, 0x80); w(0x24, 0x77); w(0x25, 0xFF)          # NR52 on, NR50 full volume, NR51 every channel to both sides
    w(0x10, 0x00); w(0x11, 0x80); w(0x12, 0xF0); w(0x13, 1750 & 255); w(0x14, 0x80 | 1750 >> 8)
    wait()
    w(0x12, 0x00)                                        # its DAC off: the channel stops
    w(0x16, 0x80); w(0x17, 0xF0); w(0x18, 1899 & 255); w(0x19, 0x80 | 1899 >> 8)
    wait()
    w(0x17, 0x00)
    w(0x1A, 0x00)
    for i in range(16):                                  # a saw over the 32 samples: 0 0 1 1 ... 15 15
        w(0x30 + i, i << 4 | i)
    w(0x1A, 0x80); w(0x1C, 0x20); w(0x1D, 1922 & 255); w(0x1E, 0x80 | 1922 >> 8)
    wait()
    w(0x1A, 0x00)
    w(0x21, 0xF0); w(0x22, 0x48); w(0x23, 0x80)          # NR43: shift 4, 7-bit, divisor 0: 524288 / 16 Hz
    wait()
    w(0x26, 0x00)                                        # all off
    wait()
    b.append(0)
    return b


def main():
    double = "--double" in sys.argv
    args = [a for a in sys.argv[1:] if a != "--double"]
    if len(args) != 2:
        sys.exit("usage: make_sound.py INTERPRETER.bin OUT.gb [--double]")
    sys.argv[1:] = args
    img = bytearray(0x8000)
    interp = open(sys.argv[1], "rb").read()
    img[:len(interp)] = interp[:0x4000]
    t = table(double)
    img[TABLE:TABLE + len(t)] = t
    img[0x147] = 0x00
    img[0x148] = 0x00
    img[0x149] = 0x00
    if double:
        img[0x143] = 0x80                                # a Game Boy Color program at double speed: the sound must not change
    open(sys.argv[2], "wb").write(img)


if __name__ == "__main__":
    main()
