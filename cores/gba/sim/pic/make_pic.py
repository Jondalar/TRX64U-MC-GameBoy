#!/usr/bin/env python3
# SPDX-License-Identifier: CERN-OHL-S-2.0
# G7, the picture (spec docs/specs/gba.md): still pictures, one program each, that use the video modes and effects as GBATEK ("LCD I/O
# Display Control", "BG Control", "BG Rotation/Scaling", "Window Feature", "Color Special Effects") documents them. Each program copies
# its data by DMA 3 while the display is blanked, sets the registers, and waits. The bench draws them (run.sh pic); the reference is the
# board drawing the same programs (spec G7: checked on the board, then the hashes are kept in pic/pic.expect).
#   mode0    four text BGs: 256 x 256 and 512 x 256 maps, 4 and 8 bits a pixel, flipped map entries, scrolled, priorities mixed
#   mode1    two text BGs and an affine BG2 (rotated 20 degrees, scaled 1.5, wrapping)
#   mode2    affine BG2 (rotated, not wrapping) over affine BG3 (scaled 0.75, wrapping)
#   mode3    the 240 x 160 bitmap, 15-bit colour
#   mode4    the paletted bitmap, page 1 shown (page 0 holds another picture)
#   mode5    the 160 x 128 bitmap, page 0
#   window   WIN0 and WIN1 overlapping (WIN0 wins), each with its own layers, outside another, blending only inside WIN1
#   alpha, bright, dark   colour effects: BG0 over BG1 at 11/16 + 6/16; BG0 brightened 10/16; BG0 and the backdrop darkened 7/16
#   make_pic.py NAME HEADER_SOURCE.gba OUT.gba
import math
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
from arm import Asm, image  # noqa: E402

NAMES = ["mode0", "mode1", "mode2", "mode3", "mode4", "mode5", "window", "alpha", "bright", "dark"]


def h16(v): return (v & 0xFFFF).to_bytes(2, "little")
def rgb(r, g, b): return (r & 31) | (g & 31) << 5 | (b & 31) << 10


# Every picture is meant to be compared by eye with a photo of the board, so the layers are plain: each background its own colour
# (palette bank), tiles with a black frame and a white mark in the top left corner (it moves with a flip), odd tiles with a hole in
# the middle, and upper layers with holes of whole tiles through which the lower ones show.
HUES = [(4, 4, 10), (31, 6, 6), (6, 28, 6), (8, 10, 31), (30, 28, 4), (28, 6, 28), (4, 26, 28), (31, 16, 2), (24, 24, 24)]


def palette(seed=0):
    p = []
    for bank in range(16):
        hr, hg, hb = HUES[bank % len(HUES)] if bank else HUES[0]
        for k in range(16):
            if bank == 0 and k == 0:
                p.append(rgb(*HUES[0]))                    # the backdrop: dark blue
            elif k == 15:
                p.append(rgb(31, 31, 31))                  # the mark
            elif k == 14:
                p.append(rgb(0, 0, 0))                     # the frame
            else:
                f = (k + 5 + seed % 3) / 19
                p.append(rgb(round(hr * f), round(hg * f), round(hb * f)))
    return b"".join(h16(c) for c in p)


def tile_px(k, x, y):
    """colour 0-15 of tile k at (x, y): tile 0 empty, the others framed, marked, odd ones with a hole"""
    if k == 0:
        return 0
    if x in (0, 7) or y in (0, 7):
        return 14
    if x in (1, 2) and y in (1, 2):
        return 15
    if k % 2 and 3 <= x <= 5 and 3 <= y <= 5:
        return 0
    return 1 + (k * 3) % 13


def tiles4(n):
    out = bytearray()
    for k in range(n):
        for y in range(8):
            for x in range(0, 8, 2):
                out.append(tile_px(k, x, y) | tile_px(k, x + 1, y) << 4)
    return bytes(out)


def tiles8(n):
    """8 bits a pixel: tile k in palette bank 1 + k % 8 (the whole 256-colour palette in use)"""
    out = bytearray()
    for k in range(n):
        bank = 1 + k % 8
        for y in range(8):
            for x in range(8):
                c = tile_px(k, x, y)
                out.append(0 if c == 0 else 16 * bank + c)
    return bytes(out)


def text_map(w, h, bank, salt, holes=True, flips=True, tiles=15):
    """screen entries in 32 x 32 screen blocks as the hardware reads them: tile 1 + (x + 2y + salt) % tiles, flips by position,
    the palette bank given, and with holes a hole (tile 0) in every 4 x 4 tiles' square where (x/4 + y/4 + salt) % 3 == 0"""
    out, across = bytearray(), w // 256                  # w, h in pixels; a screen block is 256 x 256 pixels
    for sb in range(across * (h // 256)):
        for yy in range(32):
            for xx in range(32):
                x, y = (sb % across) * 32 + xx, (sb // across) * 32 + yy
                if holes and (x // 4 + y // 4 + salt) % 3 == 0:
                    e = 0
                else:
                    e = 1 + (x + 2 * y + salt) % tiles
                    if flips:
                        e |= ((x // 2 + y) % 3 == 0) << 10 | ((x + y // 2) % 4 == 0) << 11
                out += h16(e | bank << 12)
    return bytes(out)


def affine_map(n, salt):
    """n x n tiles, one byte each: a checker of 2 x 2-tile squares of two tiles, their pair changing every 8 tiles"""
    return bytes(1 + ((x // 2 + y // 2) % 2) + 2 * ((x // 8 + y // 8 + salt) % 3) for y in range(n) for x in range(n))


class Prog:
    def __init__(self):
        self.a = Asm(0x08000100)
        self.blobs, self.at = [], 0x4000
        self.a.mov(0, 0x04000000)
        self.a.set16(0, 0x00, 0x0080)                     # forced blank while copying

    def copy(self, dst, data):
        data = bytes(data) + bytes(-len(data) % 4)
        src = self.at
        self.blobs.append((src, data))
        self.at += (len(data) + 0xFF) & ~0xFF
        a = self.a
        a.load(2, 0x040000D4)
        a.load(1, 0x08000000 + src)
        a.str_(1, 2, 0)
        a.load(1, dst)
        a.str_(1, 2, 4)
        a.load(1, 0x84000000 | len(data) // 4)
        a.str_(1, 2, 8)

    def reg16(self, off, v):
        self.a.set16(0, off, v)

    def reg32(self, off, v):
        self.a.load(1, v & 0xFFFFFFFF)
        self.a.str_(1, 0, off)

    def affine(self, n, deg, scale, x, y):                # BG2 (n = 2) or BG3: pa..pd, then the reference point
        t = math.radians(deg)
        pa, pb = round(256 * math.cos(t) / scale), round(-256 * math.sin(t) / scale)
        pc, pd = round(256 * math.sin(t) / scale), round(256 * math.cos(t) / scale)
        base = 0x20 if n == 2 else 0x30
        for k, v in enumerate((pa, pb, pc, pd)):
            self.reg16(base + 2 * k, v)
        self.reg32(base + 8, x)
        self.reg32(base + 12, y)

    def done(self, header, dispcnt):
        self.reg16(0x00, dispcnt)
        self.a.label("end")
        self.a.b("end")
        size = 1 << max(14, (self.at - 1).bit_length())
        return image(header, self.a, size=size, extra=self.blobs)


def build(name, header):
    p = Prog()
    if name == "mode0":
        p.copy(0x05000000, palette())
        p.copy(0x06000000, tiles4(16))                   # char block 0: 4 bits a pixel
        p.copy(0x06008000, tiles8(16))                   # char block 2: 8 bits a pixel
        p.copy(0x06004000, text_map(256, 256, 1, 0))     # screen block 8: BG0, red
        p.copy(0x06004800, text_map(256, 256, 0, 1, holes=False))  # block 9: BG1, 8 bits a pixel (the bank comes from the tile)
        p.copy(0x06005000, text_map(512, 256, 3, 2))     # blocks 10-11: BG2, blue, 512 wide
        p.copy(0x06006000, text_map(256, 256, 4, 0))     # block 12: BG3, yellow
        p.reg16(0x08, 0x0801)                            # BG0: priority 1, char 0, screen 8, 4 bpp, 256 x 256
        p.reg16(0x0A, 0x0980 | 2 << 2 | 3)               # BG1: priority 3, char 2, screen 9, 8 bpp
        p.reg16(0x0C, 0x4A00)                            # BG2: priority 0, char 0, screen 10, 512 x 256
        p.reg16(0x0E, 0x0C00 | 2)                        # BG3: priority 2, char 0, screen 12
        for off, v in ((0x10, 13), (0x12, 7), (0x14, 300), (0x16, 40), (0x18, 101), (0x1A, 250), (0x1C, 5), (0x1E, 3)):
            p.reg16(off, v)                                # scroll
        return p.done(header, 0x0F00)                    # mode 0, BG0-3
    if name == "mode1":
        p.copy(0x05000000, palette())
        p.copy(0x06000000, tiles4(16))
        p.copy(0x06008000, tiles8(16))                   # char block 2: BG2's tiles
        p.copy(0x06004000, text_map(256, 256, 1, 0))     # screen 8: BG0, red
        p.copy(0x06004800, text_map(256, 256, 2, 1, holes=False))   # screen 9: BG1, green
        p.copy(0x06006000, affine_map(32, 0))            # screen 12: BG2 affine, 256 x 256
        p.reg16(0x08, 0x0802)                            # BG0: priority 2
        p.reg16(0x0A, 0x0903)                            # BG1: priority 3
        p.reg16(0x0C, 0x6C00 | 2 << 2 | 1)               # BG2: priority 1, char 2, screen 12, wrap, 256 x 256
        p.affine(2, 20, 1.5, 40 << 8, -30 << 8)
        p.reg16(0x10, 17)
        p.reg16(0x16, 9)
        return p.done(header, 0x0701)
    if name == "mode2":
        p.copy(0x05000000, palette())
        p.copy(0x06000000, tiles8(16))
        p.copy(0x06008000, affine_map(16, 1))            # screen 16: BG2, 128 x 128
        p.copy(0x06008800, affine_map(64, 2))            # screens 17-18: BG3, 512 x 512
        p.reg16(0x0C, 0x1000)                            # BG2: priority 0, char 0, screen 16, 128 x 128, no wrap
        p.reg16(0x0E, 0x1100 | 1 << 13 | 2 << 14 | 1)    # BG3: priority 1, screen 17, wrap, 512 x 512
        p.affine(2, -35, 1.0, -20 << 8, 30 << 8)
        p.affine(3, 10, 0.75, 100 << 8, 60 << 8)
        return p.done(header, 0x0C02)
    if name == "mode3":
        px = bytearray()
        for y in range(160):
            for x in range(240):
                c = rgb(x * 32 // 240, y * 32 // 160, (x ^ y) & 31) if (x // 20 + y // 20) % 3 else rgb(31 - x // 8, 31 - y // 5, 16)
                px += h16(c)
        p.copy(0x06000000, px)
        return p.done(header, 0x0403)
    if name == "mode4":
        p.copy(0x05000000, palette())
        p.copy(0x06000000, bytes(16 * (1 + (y // 8) % 8) + 7 for y in range(160) for x in range(240)))    # page 0 (not shown): stripes
        rings = bytearray()
        for y in range(160):
            for x in range(240):
                r = int(((x - 120) ** 2 + (y - 80) ** 2) ** 0.5)
                rings.append(16 * (1 + (r // 12) % 8) + 1 + (r % 12))
        p.copy(0x0600A000, rings)                        # page 1: rings around the centre
        return p.done(header, 0x0414)                    # mode 4, page 1, BG2
    if name == "mode5":
        px = bytearray()
        for y in range(128):
            for x in range(160):
                px += h16(rgb((x + y) // 9, abs(80 - x) // 3, y // 4))
        p.copy(0x06000000, px)
        p.copy(0x0600A000, bytes(160 * 128 * 2))         # page 1 black: page 0 must show
        return p.done(header, 0x0405)
    # window and the effects: mode 0, BG0 red, BG1 green, BG2 blue
    p.copy(0x05000000, palette())
    p.copy(0x06000000, tiles4(16))
    holes = name != "window"
    p.copy(0x06004000, text_map(256, 256, 1, 0, holes=holes))
    p.copy(0x06004800, text_map(256, 256, 2, 1, holes=holes))
    p.copy(0x06005000, text_map(256, 256, 3, 2, holes=False))
    p.reg16(0x08, 0x0800)                                # BG0 priority 0
    p.reg16(0x0A, 0x0901)                                # BG1 priority 1
    p.reg16(0x0C, 0x0A02)                                # BG2 priority 2
    p.reg16(0x12, 4)
    if name == "window":
        p.reg16(0x40, 30 << 8 | 150)                     # WIN0H: x 30..150
        p.reg16(0x44, 20 << 8 | 110)                     # WIN0V: y 20..110
        p.reg16(0x42, 90 << 8 | 220)                     # WIN1H: x 90..220
        p.reg16(0x46, 60 << 8 | 150)                     # WIN1V: y 60..150
        p.reg16(0x48, 0x2601)                            # WININ: WIN0 BG0 (red); WIN1 BG1, BG2 and the effect
        p.reg16(0x4A, 0x0004)                            # WINOUT: outside BG2 only (blue)
        p.reg16(0x50, 0x0442)                            # BLDCNT: alpha, BG1 over BG2
        p.reg16(0x52, 0x0808)
        return p.done(header, 0x6700)                    # mode 0, BG0-2, WIN0, WIN1
    if name == "alpha":
        p.reg16(0x50, 0x0241)                            # alpha: BG0 over BG1
        p.reg16(0x52, 6 << 8 | 11)
    elif name == "bright":
        p.reg16(0x50, 0x0081)                            # brighten BG0
        p.reg16(0x54, 10)
    elif name == "dark":
        p.reg16(0x50, 0x00E1)                            # darken BG0 and the backdrop
        p.reg16(0x54, 7)
    return p.done(header, 0x0700)


if __name__ == "__main__":
    name = sys.argv[1]
    if name not in NAMES:
        sys.exit("make_pic: one of " + ", ".join(NAMES))
    open(sys.argv[3], "wb").write(build(name, sys.argv[2]))
