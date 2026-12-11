#!/usr/bin/env python3
# SPDX-License-Identifier: CERN-OHL-S-2.0
# Sprites (spec docs/specs/gba.md G7, and the proof of the sprite line buffer's rewrite): a still picture in mode 0 with BG0 (a tile with
# transparent pixels) and 34 sprites as GBATEK ("LCD OBJ - OAM Attributes") lays them out: every size, horizontal and vertical flip,
# 8 bits per pixel, priorities above and below BG0 and equal ones overlapping, semi-transparent (alpha blending with BG0), an object
# window that hides the sprites inside it, mosaic, two affine sprites (one double size), sprites cut at the left, top and right edges,
# and a row of twenty overlapping 8 x 8 sprites. All data is copied by DMA 3 while the display is blanked; the picture then stays.
#   make_obj.py HEADER_SOURCE.gba OUT.gba
import math
import os
import random
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
from arm import Asm, image  # noqa: E402

PAL, BGT, MAP, OBJ, OAM = 0x1000, 0x1400, 0x1800, 0x2000, 0x3000      # the blobs in the image


def h16(v): return (v & 0xFFFF).to_bytes(2, "little")


def blobs():
    r = random.Random(7)
    pal = b"".join(h16(r.randrange(0x8000)) for _ in range(512))           # BG and OBJ palettes
    pal = h16(0x2800) + pal[2:]                                              # the backdrop: dark blue
    # BG0 tile 1: 4 bits a pixel, colours 1 and 2 in a checker, colour 0 (transparent) on the diagonals
    t = bytearray(32)
    for y in range(8):
        for x in range(8):
            c = 0 if (x + y) % 4 == 0 else 1 + (x // 2 + y // 2) % 2
            t[y * 4 + x // 2] |= c << (4 * (x % 2))
    bgt = bytes(32) + bytes(t)
    mp = b"".join(h16(1) for _ in range(1024))
    # OBJ tiles: 128 tiles of 32 bytes, pseudo-random with transparent pixels (about one in four)
    obj = bytearray()
    for _ in range(128 * 32):
        lo = r.randrange(16) if r.random() > 0.25 else 0
        hi = r.randrange(16) if r.random() > 0.25 else 0
        obj.append(lo | hi << 4)
    # OAM: 128 entries; unused ones hidden (attr0 bit 9 without bit 8)
    ent = [(0x0200, 0, 0)] * 128
    S = []                                                                   # (attr0, attr1, attr2)

    def spr(x, y, shape, size, tile, pal=0, prio=0, mode=0, mosaic=0, bpp8=0, hflip=0, vflip=0, aff=None, double=0):
        a0 = (y & 0xFF) | mode << 10 | mosaic << 12 | bpp8 << 13 | shape << 14
        a1 = (x & 0x1FF) | size << 14
        if aff is not None:
            a0 |= 0x100 | double << 9
            a1 |= aff << 9
        else:
            a1 |= hflip << 12 | vflip << 13
        a2 = tile | prio << 10 | pal << 12
        S.append((a0, a1, a2))
    spr(20, 10, 0, 1, 0, pal=1, prio=1)                      # 16 x 16
    spr(28, 18, 0, 2, 4, pal=2, prio=0)                      # 32 x 32 over it
    spr(60, 30, 0, 3, 8, pal=3, prio=3)                      # 64 x 64 behind BG0 (seen through its transparent pixels)
    spr(130, 20, 1, 2, 12, pal=4, prio=1, hflip=1, vflip=1)  # 32 x 16, flipped
    spr(150, 50, 0, 1, 32, prio=1, bpp8=1)                   # 16 x 16, 8 bits a pixel
    spr(100, 80, 0, 2, 40, pal=5, prio=1, mode=1)            # semi-transparent
    spr(0, 100, 1, 3, 48, mode=2)                            # 64 x 32 object window
    spr(170, 90, 0, 2, 56, pal=6, prio=1, mosaic=1)          # mosaic
    spr(190, 20, 0, 2, 64, pal=7, prio=1, aff=0)             # affine
    spr(180, 100, 0, 2, 68, pal=8, prio=1, aff=1, double=1)  # affine, double size
    spr(500, 60, 0, 1, 72, pal=9, prio=0)                    # cut at the left edge (x = -12)
    spr(80, 250, 0, 1, 76, pal=10, prio=0)                   # cut at the top (y = -6)
    spr(200, 120, 0, 3, 80, pal=11, prio=2)                  # 64 x 64 past the right edge
    spr(40, 60, 2, 1, 84, pal=12, prio=2, vflip=1)           # 8 x 32
    for k in range(20):                                      # twenty 8 x 8 overlapping, mixed priorities
        spr(10 + 9 * k // 2, 140 + (k % 3), 0, 0, 88 + k % 8, pal=k % 16, prio=(k * 7) % 4)
    for i, e in enumerate(S):
        ent[i] = e
    oam = bytearray()
    for e in ent:
        oam += h16(e[0]) + h16(e[1]) + h16(e[2]) + h16(0)

    def put_aff(g, pa, pb, pc, pd):
        for k, v in enumerate((pa, pb, pc, pd)):
            o = (4 * g + k) * 8 + 6
            oam[o:o + 2] = h16(v)
    a, s = math.radians(30), 1.2
    put_aff(0, round(256 * math.cos(a) / s), round(-256 * math.sin(a) / s), round(256 * math.sin(a) / s), round(256 * math.cos(a) / s))
    a, s = math.radians(-50), 0.7
    put_aff(1, round(256 * math.cos(a) / s), round(-256 * math.sin(a) / s), round(256 * math.sin(a) / s), round(256 * math.cos(a) / s))
    return pal, bgt, mp, bytes(obj), bytes(oam)


def dma3_words(a, src, dst, n):
    a.load(2, 0x040000D4)
    a.load(1, src)
    a.str_(1, 2, 0)
    a.load(1, dst)
    a.str_(1, 2, 4)
    a.load(1, 0x84000000 | n)
    a.str_(1, 2, 8)


def program():
    pal, bgt, mp, obj, oam = blobs()
    a = Asm(0x08000100)
    a.mov(0, 0x04000000)
    a.set16(0, 0x00, 0x0080)                     # forced blank while copying
    for src, dst, data in ((PAL, 0x05000000, pal), (BGT, 0x06000000, bgt), (MAP, 0x06004000, mp), (OBJ, 0x06010000, obj),
                           (OAM, 0x07000000, oam)):
        dma3_words(a, 0x08000000 + src, dst, len(data) // 4)
    a.set16(0, 0x08, 0x0802)                     # BG0CNT: priority 2, tiles at 0x06000000, map at 0x06004000, 4 bits a pixel
    a.set16(0, 0x4A, 0x013F)                     # WINOUT: outside every layer, inside the object window BG0 only
    a.set16(0, 0x50, 0x2150)                     # BLDCNT: alpha, first target OBJ, second BG0 and backdrop
    a.set16(0, 0x52, 0x0808)                     # BLDALPHA: 8/16 each
    a.set16(0, 0x4C, 0x1300)                     # MOSAIC: OBJ 4 wide, 2 high
    a.set16(0, 0x00, 0x9140)                     # DISPCNT: mode 0, OBJ 1D, BG0, OBJ, OBJ window
    a.label("end")
    a.b("end")
    return image(sys.argv[1], a, size=0x4000, extra=[(PAL, pal), (BGT, bgt), (MAP, mp), (OBJ, obj), (OAM, oam)])


if __name__ == "__main__":
    open(sys.argv[2], "wb").write(program())
