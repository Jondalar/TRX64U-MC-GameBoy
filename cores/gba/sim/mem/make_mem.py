#!/usr/bin/env python3
# SPDX-License-Identifier: CERN-OHL-S-2.0
# G4, the memories behind the caches (spec docs/specs/gba.md): two programs that run through rtl/gba_mem.v's caches and, built with
# IDEAL, through the bench's ideal memory; run.sh mem compares their dumps (EWRAM, save memory, picture) and checks their results
# against what this script computes. Each shows its result words byte by byte as pixels of mode 3 from (0, 0), then DONE.
#   romwalk: a 2 MiB image, its upper MiB pseudo-random words: the MiB summed as words in order; 6000 halfwords 8 KiB + 2 apart (every
#            one on the ROM cache's line index of the one before, wrapping in the MiB); two halfwords past the image (their address's
#            low 16 bits); 32 KiB copied by DMA 3 into EWRAM and summed there.
#   ewrun:   a routine copied into EWRAM and run there (its own lines share the EWRAM cache's indices with the data): 12000 rounds of a
#            pseudo-random halfword write, the halfword 4 bytes away read, the written one read back, a byte written and read back, a
#            word read, added to and written back, all in 128 KiB; then the 128 KiB summed as words.
#   make_mem.py romwalk|ewrun HEADER_SOURCE.gba OUT.gba
import os
import random
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
from arm import Asm, NE, LSL, LSR, image  # noqa: E402

M = 0xFFFFFFFF
DONE = 0x155
RES = 0x03000000                                         # result words in IWRAM
DATA = 0x100000                                          # romwalk: the pseudo-random MiB in the image
STRIDE, STEPS = 0x2002, 6000
PAST = (0x200010, 0x201234)                              # halfwords past the 2 MiB image (offsets in the cartridge space)
COPY = 0x180000                                          # 32 KiB of the MiB copied into EWRAM
ROUTINE = 0x1000                                         # ewrun: the routine in the image, copied to EWRAM 0x02000000
SEED, ROUNDS = 0x2545F491, 12000


def rom_data():
    r = random.Random(4)
    return bytes(r.randrange(256) for _ in range(0x100000))


def words(b):
    return [int.from_bytes(b[i:i + 4], "little") for i in range(0, len(b), 4)]


def show(a, n):
    """the n result bytes at RES as pixels from (0, 0), then DONE"""
    a.load(5, RES)
    a.mov(6, 0x06000000)
    a.load(9, n)
    top = a.label()
    a.ldrb_post(1, 5, 1)
    a.strh_post(1, 6, 2)
    a.subs(9, 9, 1)
    a.b(top, NE)
    a.load(1, DONE)
    a.strh(1, 6)
    a.label("end")
    a.b("end")


def dma3_words(a, src, dst, n):
    a.load(2, 0x040000D4)
    a.load(1, src)
    a.str_(1, 2, 0)
    a.load(1, dst)
    a.str_(1, 2, 4)
    a.load(1, 0x84000000 | n)                            # enable, 32-bit, start now
    a.str_(1, 2, 8)


def romwalk():
    a = Asm(0x08000100)
    a.mov(0, 0x04000000)
    a.set16(0, 0x00, 0x0403)                             # DISPCNT: mode 3, BG2
    a.load(2, 0x08000000 + DATA)                         # the MiB in order
    a.load(9, 0x40000)
    a.mov(11, 0)
    top = a.label()
    a.ldr_post(5, 2, 4)
    a.add_r(11, 11, 5)
    a.subs(9, 9, 1)
    a.b(top, NE)
    a.load(6, 0x08000000 + DATA)                         # 8 KiB + 2 apart
    a.mov(4, 0)
    a.load(3, STRIDE)
    a.load(9, STEPS)
    a.mov(10, 0)
    top = a.label()
    a.add_r(4, 4, 3)
    a.mov_sh(5, 4, LSL, 12)
    a.mov_sh(5, 5, LSR, 12)
    a.ldrh_r(7, 6, 5)
    a.add_r(10, 10, 7)
    a.subs(9, 9, 1)
    a.b(top, NE)
    a.load(6, 0x08000000 + PAST[0])                      # past the image
    a.ldrh(8, 6, 0)
    a.load(6, 0x08000000 + PAST[1])
    a.ldrh(7, 6, 0)
    dma3_words(a, 0x08000000 + COPY, 0x02000000, 0x2000)
    a.load(2, 0x02000000)
    a.load(9, 0x2000)
    a.mov(12, 0)
    top = a.label()
    a.ldr_post(5, 2, 4)
    a.add_r(12, 12, 5)
    a.subs(9, 9, 1)
    a.b(top, NE)
    a.load(4, RES)
    for k, r in enumerate((11, 10, 8, 7, 12)):
        a.str_(r, 4, 4 * k)
    show(a, 20)
    img = image(sys.argv[2], a, size=0x200000, extra=[(DATA, rom_data())])
    return img


def romwalk_expect():
    d = rom_data()
    seq = sum(words(d)) & M
    off, st = 0, 0
    for _ in range(STEPS):
        off += STRIDE
        o = off & 0xFFFFF
        st += d[o] | d[o + 1] << 8
    past = [(p >> 1) & 0xFFFF for p in PAST]
    ew = sum(words(d[COPY - DATA:COPY - DATA + 0x8000])) & M
    return [seq, st & M, past[0], past[1], ew]


def routine():
    r = Asm(0x02000000)
    r.load(0, 0x02010000)                                # the data: 64 KiB on, so on the routine's own cache indices
    r.load(1, SEED)
    r.mov(12, 0)
    r.load(9, ROUNDS)
    top = r.label()
    r.eor_sh(1, 1, 1, LSL, 13)                           # xorshift32
    r.eor_sh(1, 1, 1, LSR, 17)
    r.eor_sh(1, 1, 1, LSL, 5)
    r.mov_sh(2, 1, LSL, 15)                              # a halfword: bits 16-1
    r.mov_sh(2, 2, LSR, 16)
    r.mov_sh(2, 2, LSL, 1)
    r.strh_r(1, 0, 2)
    r.eor(3, 2, 4)
    r.ldrh_r(5, 0, 3)
    r.add_r(12, 12, 5)
    r.ldrh_r(5, 0, 2)                                    # the halfword just written: a hit after a write
    r.add_sh(12, 12, 5, LSL, 1)
    r.mov_sh(2, 1, LSR, 15)                              # a byte: bits 31-15
    r.strb_r(1, 0, 2)
    r.ldrb_r(5, 0, 2)
    r.eor_sh(12, 12, 5)
    r.mov_sh(3, 1, LSL, 15)                              # a word: bits 16-2
    r.mov_sh(3, 3, LSR, 17)
    r.mov_sh(3, 3, LSL, 2)
    r.ldr_r(5, 0, 3)
    r.add_r(12, 12, 5)
    r.str_r(12, 0, 3)
    r.subs(9, 9, 1)
    r.b(top, NE)
    r.mov_r(2, 0)                                        # the 128 KiB summed
    r.load(9, 0x8000)
    r.mov(11, 0)
    top = r.label()
    r.ldr_post(5, 2, 4)
    r.add_r(11, 11, 5)
    r.subs(9, 9, 1)
    r.b(top, NE)
    r.load(4, RES)
    r.str_(12, 4, 0)
    r.str_(11, 4, 4)
    r.bx(14)
    return r.code()


def ewrun():
    code = routine()
    a = Asm(0x08000100)
    a.mov(0, 0x04000000)
    a.set16(0, 0x00, 0x0403)
    dma3_words(a, 0x08000000 + ROUTINE, 0x02000000, len(code) // 4)
    a.load(4, 0x02000000)
    a.mov_r(14, 15)                                      # lr: the instruction after the BX
    a.bx(4)
    show(a, 8)
    if a.here() > 0x08000000 + ROUTINE:
        sys.exit("make_mem: the program runs into the routine")
    return image(sys.argv[2], a, size=0x2000, extra=[(ROUTINE, code)])


def ewrun_expect():
    m = bytearray(0x20000)
    r1, acc = SEED, 0
    h = lambda o: m[o] | m[o + 1] << 8
    for _ in range(ROUNDS):
        r1 ^= (r1 << 13) & M
        r1 ^= r1 >> 17
        r1 ^= (r1 << 5) & M
        o = ((r1 << 15) & M) >> 16 << 1
        m[o], m[o + 1] = r1 & 0xFF, r1 >> 8 & 0xFF
        acc = (acc + h(o ^ 4)) & M
        acc = (acc + (h(o) << 1)) & M
        b = r1 >> 15
        m[b] = r1 & 0xFF
        acc ^= m[b]
        w = ((r1 << 15) & M) >> 17 << 2
        acc = (acc + int.from_bytes(m[w:w + 4], "little")) & M
        m[w:w + 4] = acc.to_bytes(4, "little")
    return [acc, sum(words(m)) & M]


EXPECT = {"romwalk": romwalk_expect, "ewrun": ewrun_expect}

if __name__ == "__main__":
    img = {"romwalk": romwalk, "ewrun": ewrun}[sys.argv[1]]()
    open(sys.argv[3], "wb").write(img)
