#!/usr/bin/env python3
# SPDX-License-Identifier: CERN-OHL-S-2.0
# G6, the BIOS calls (spec docs/specs/gba.md): a program that calls the user's BIOS (SWI numbers and registers as GBATEK's "BIOS
# Functions" documents them) and writes every result into a dump in IWRAM, which it then shows byte by byte as pixels of mode 3 (one
# byte a pixel, from (0, 0) on; the pixel after the dump says DONE). check_swi.py computes what each call must give.
#   Div, Sqrt, ArcTan2 (r0..r3 as the BIOS leaves them), CpuSet and CpuFastSet (copy and fill), LZ77UnCompWram, RLUnCompWram,
#   HuffUnComp, BitUnPack, BgAffineSet, ObjAffineSet, VBlankIntrWait (5 calls, counted by our own interrupt handler, which is what
#   IntrWait's halt waits for), then Halt (one more interrupt).
#   make_swi.py HEADER_SOURCE.gba OUT.gba
import os
import random
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
from arm import Asm, NE, image  # noqa: E402
import formats  # noqa: E402

DATA = 0x2000                                            # inputs in the cartridge
DUMP = 0x03002000                                        # the results in IWRAM
DONE = 0x155
HANDLER = 0x08000F00

DIV = [(100, 7), (-100, 7), (100, -7), (-100, -7), (0x7FFFFFFF, 3), (1, 0x10000), (-1, 2), (-0x80000000, 0x10)]
SQRT = [0, 1, 2, 3, 4, 15, 16, 17, 0xFFFF, 0x10000, 123456789, 0xFFFFFFFF]
ATAN = [(0x4000, 0), (0, 0x4000), (-0x4000, 0), (0, -0x4000), (0x4000, 0x4000), (0x2000, -0x3000), (-0x1000, 0x2800), (0x3000, 0x0800)]
rng = random.Random(6)
TEXT = bytes(rng.choice(b"GAME BUB TRX64 the quick brown fox \x00\x00\x00\xff") for _ in range(240))
COPY = bytes(rng.randrange(256) for _ in range(64))
BITS = bytes(rng.randrange(256) for _ in range(8))
UNPACK = [(2, 8, 0x10, False), (1, 4, 3, True)]          # source width, destination width, offset, zero flag
BG = [(0x4000, 0x2800, 120, 80, 0x0100, 0x0100, 0x0000), (-0x1234, 0x5678, 100, 60, 0x0180, 0x00C0, 0x2A00)]
OBJ = [(0x0100, 0x0100, 0x4000), (0x0200, 0x0080, 0x9C00)]


class Layout:
    def __init__(self, base):
        self.base, self.n, self.items = base, 0, []

    def add(self, name, size, kind="exact"):
        self.n = (self.n + 3) & ~3
        o = self.n
        self.items.append((name, o, size, kind))
        self.n += size
        return self.base + o


def build():
    rom, dump = Layout(0x08000000 + DATA), Layout(DUMP)
    blobs = []

    def put(data):
        addr = rom.add("in", len(data))
        blobs.append((addr - 0x08000000, data))
        return addr

    a = Asm(0x08000100)
    a.mov(0, 0x04000000)
    a.set16(0, 0x00, 0x0403)                 # DISPCNT: mode 3, BG2

    def store(*regs, name, kind="exact"):
        d = dump.add(name, 4 * len(regs), kind)
        a.load(11, d)
        for r in regs:
            a.str_post(r, 11, 4)

    def call(n, r0=None, r1=None, r2=None, r3=None):
        for r, v in ((0, r0), (1, r1), (2, r2), (3, r3)):
            if v is not None:
                a.load(r, v & 0xFFFFFFFF)
        a.swi(n)

    for num, den in DIV:
        call(0x06, num, den)
        store(0, 1, 3, name=("div", num, den))
    for x in SQRT:
        call(0x08, x)
        store(0, name=("sqrt", x))
    for x, y in ATAN:
        call(0x0A, x, y)
        store(0, name=("atan", x, y), kind="atan")
    src = put(COPY)
    d = dump.add(("cpuset copy", COPY[:32 * 2]), 64)
    call(0x0B, src, d, 32)
    word = put(bytes.fromhex("78563412"))
    d = dump.add(("cpuset fill", bytes.fromhex("78563412") * 8), 32)
    call(0x0B, word, d, 8 | 1 << 24 | 1 << 26)
    d = dump.add(("cpufastset copy", COPY[:64]), 64)
    call(0x0C, src, d, 16)
    word2 = put(bytes.fromhex("efbeadde"))
    d = dump.add(("cpufastset fill", bytes.fromhex("efbeadde") * 8), 32)
    call(0x0C, word2, d, 8 | 1 << 24)
    for name, n, enc in (("lz77", 0x11, formats.lz77), ("rl", 0x14, formats.rl), ("huffman", 0x13, formats.huffman)):
        z = enc(TEXT)
        dec = {"lz77": formats.un_lz77, "rl": formats.un_rl, "huffman": formats.un_huffman}[name](z)
        assert dec == TEXT, f"make_swi: the {name} encoder does not round-trip"
        s = put(z)
        d = dump.add((name, TEXT), len(TEXT))
        call(n, s, d)
    for sw, dw, off, zero in UNPACK:
        want = formats.bitunpack(BITS, sw, dw, off, zero)
        info = put(len(BITS).to_bytes(2, "little") + bytes([sw, dw]) + (off | (1 << 31 if zero else 0)).to_bytes(4, "little"))
        s = put(BITS)
        d = dump.add(("bitunpack", want), len(want))
        call(0x10, s, d, info)
    s = put(b"".join(ox.to_bytes(4, "little", signed=True) + oy.to_bytes(4, "little", signed=True) + dx.to_bytes(2, "little", signed=True)
                     + dy.to_bytes(2, "little", signed=True) + sx.to_bytes(2, "little", signed=True) + sy.to_bytes(2, "little", signed=True)
                     + ang.to_bytes(2, "little") + b"\0\0" for ox, oy, dx, dy, sx, sy, ang in BG))
    d = dump.add(("bgaffine", BG), 16 * len(BG), "bgaffine")
    call(0x0E, s, d, len(BG))
    s = put(b"".join(sx.to_bytes(2, "little", signed=True) + sy.to_bytes(2, "little", signed=True) + ang.to_bytes(2, "little") + b"\0\0"
                     for sx, sy, ang in OBJ))
    d = dump.add(("objaffine", OBJ), 8 * len(OBJ), "objaffine")
    call(0x0F, s, d, len(OBJ), 2)
    # VBlankIntrWait: our handler at 0x03007FFC acknowledges IF, sets the BIOS's flags at 0x03007FF8 and counts at 0x03007FF0
    a.load(3, 0x03007F00)
    a.load(1, HANDLER)
    a.str_(1, 3, 0xFC)
    a.mov(1, 0)
    a.str_(1, 3, 0xF0)
    a.strh(1, 3, 0xF8)
    a.mov(0, 0x04000000)                     # r0 again: the BIOS calls leave r0-r3 changed
    a.set16(0, 0x04, 0x0008)                 # DISPSTAT: the vblank interrupt
    a.add(2, 0, 0x200)
    a.set16(2, 0x02, 0xFFFF)                 # IF: clear what is pending
    a.set16(2, 0x00, 0x0001)                 # IE: vblank
    a.set16(2, 0x08, 0x0001)                 # IME
    a.mov(9, 5)
    loop = a.label()
    a.swi(0x05)
    a.subs(9, 9, 1)
    a.b(loop, NE)
    a.mov(0, 0x04000000)
    a.ldrh(1, 0, 0x06)                       # VCOUNT just after the last one
    a.load(3, 0x03007F00)
    a.ldr(2, 3, 0xF0)
    store(2, 1, name=("vblank", 5), kind="vblank")
    a.swi(0x02)                              # Halt: until the next interrupt request (the next vblank's)
    a.mov(0, 0x04000000)
    a.ldrh(1, 0, 0x06)
    a.load(3, 0x03007F00)
    a.ldr(2, 3, 0xF0)
    store(2, 1, name=("halt", 6), kind="vblank")
    # the dump as pixels, then DONE
    a.load(5, DUMP)
    a.mov(6, 0x06000000)
    a.load(9, dump.n)
    top = a.label()
    a.ldrb_post(1, 5, 1)
    a.strh_post(1, 6, 2)
    a.subs(9, 9, 1)
    a.b(top, NE)
    a.load(1, DONE)
    a.strh(1, 6)
    a.label("end")
    a.b("end")
    # the interrupt handler (ARM, position-independent, at HANDLER; the BIOS calls it with r0 = 0x04000000 and returns through lr)
    h = Asm(HANDLER)
    h.add(2, 0, 0x200)
    h.ldrh(1, 2, 0x02)
    h.strh(1, 2, 0x02)                       # acknowledge IF
    h.mov(3, 0x03000000)
    h.orr(3, 3, 0x7F00)
    h.ldrh(12, 3, 0xF8)
    h.orr_r(12, 12, 1)
    h.strh(12, 3, 0xF8)                      # the BIOS's interrupt flags, which IntrWait waits on
    h.ldr(12, 3, 0xF0)
    h.add(12, 12, 1)
    h.str_(12, 3, 0xF0)                      # our count
    h.bx(14)
    if a.here() > HANDLER:
        sys.exit("make_swi: the program runs into the handler")
    blobs.append((HANDLER - 0x08000000, h.code()))
    return a, blobs, dump


if __name__ == "__main__":
    a, blobs, dump = build()
    open(sys.argv[2], "wb").write(image(sys.argv[1], a, size=0x4000, extra=blobs))
