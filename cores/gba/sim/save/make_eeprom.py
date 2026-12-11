#!/usr/bin/env python3
# SPDX-License-Identifier: CERN-OHL-S-2.0
# G9, the EEPROM save (spec docs/specs/gba.md): two programs for the 8 KiB EEPROM as GBATEK ("GBA Cart Backup EEPROM") documents it,
# reached by DMA 3 with halfwords whose bit 0 is the serial line, at 0x0D000000. The bit sequences are first copied to IWRAM, as games
# build them in RAM: a DMA from the cartridge itself would raise the chip select between the bits, which ends a command.
#   write: one read of block 0 first (as a game reads its save at start; the core finds the EEPROM's size from that read's length),
#          then for each block of BLOCKS "10", the 14-bit block address, 64 data bits (MSB first), "0" (81 halfwords); then bit 0 of a
#          read is polled until the EEPROM is ready. Shows WRITTEN as the pixel at (0, 0).
#   read:  for each block "11", the address, "0" (17 halfwords), then 68 halfwords back (4 ignored, 64 data bits) into IWRAM, compared
#          with the data; shows PASS or FAIL as the pixel at (0, 0).
# The bench runs `write` with an empty save memory and keeps it (tb_gba --save-out), then `read` with it (--save-in): the save survives a
# restart; `read` without it must fail (an empty save memory). The data bits come from data(), here and in the checker.
#   make_eeprom.py HEADER_SOURCE.gba OUT_WRITE.gba OUT_READ.gba
import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
from arm import EQ, GT, NE, Asm, image  # noqa: E402

BLOCKS = [0x000, 0x001, 0x155, 0x3FF]                    # 8-byte blocks of the 1,024
WRITTEN, PASS, FAIL = 0x111, 0x155, 0x0AA
BUF = 0x2000                                             # the bit sequences in the cartridge
RAM = 0x03001000                                         # and their copy in IWRAM
REPLY = 0x03000000                                       # where a read's 68 halfwords go


def data(block):
    """the 8 bytes a block gets"""
    return bytes(((block * 8 + j) * 37 + 11) & 0xFF for j in range(8))


def bits(v, n):
    return [(v >> (n - 1 - i)) & 1 for i in range(n)]


def halfwords(bs):
    return b"".join(bytes([b, 0]) for b in bs)


def sequences():
    """offset in the image -> bytes, and per block the offsets of its write, request and expected reply"""
    out, where, off = [], {}, BUF
    for k in BLOCKS:
        d = int.from_bytes(data(k), "big")
        w = halfwords([1, 0] + bits(k, 14) + bits(d, 64) + [0])
        r = halfwords([1, 1] + bits(k, 14) + [0])
        e = halfwords([0] * 4 + bits(d, 64))
        where[k] = (off, off + len(w), off + len(w) + len(r))
        out.append((off, w + r + e))
        off += len(w) + len(r) + len(e)
    return out, where


def dma3(a, src, dst, count):
    """DMA 3 now: halfwords, both addresses counting up"""
    a.load(2, src)
    a.str_(2, 0, 0xD4)
    a.load(2, dst)
    a.str_(2, 0, 0xD8)
    a.load(2, 0x80000000 | count)
    a.str_(2, 0, 0xDC)


def program(write):
    seqs, where = sequences()
    size = sum(len(s) for _, s in seqs)
    a = Asm(0x08000100)
    a.mov(0, 0x04000000)                 # r0 = I/O
    a.set16(0, 0x00, 0x0403)             # DISPCNT: mode 3, BG2
    a.mov(10, 0x06000000)                # r10 = the pixel
    a.mov(7, 0x0D000000)                 # r7 = the EEPROM
    dma3(a, 0x08000000 + BUF, RAM, size // 2)
    ram = lambda o: RAM + o - BUF
    if write:
        dma3(a, ram(where[BLOCKS[0]][1]), 0x0D000000, 17)
        dma3(a, 0x0D000000, REPLY, 68)
    for i, k in enumerate(BLOCKS):
        w, r = ram(where[k][0]), ram(where[k][1])
        e = 0x08000000 + where[k][2]
        if write:
            dma3(a, w, 0x0D000000, 81)
            poll = a.label()
            a.ldrh(1, 7)
            a.ands(1, 1, 1)
            a.b(poll, EQ)                # busy while bit 0 is 0
        else:
            dma3(a, r, 0x0D000000, 17)
            dma3(a, 0x0D000000, REPLY, 68)
            a.load(5, REPLY)
            a.load(6, e)
            a.mov(9, 68)
            top = a.label()
            a.ldrh_post(1, 5, 2)
            a.and_(1, 1, 1)
            a.ldrh_post(3, 6, 2)
            a.cmp(9, 64)                 # the first 4 bits back are not data
            skip = f"skip{i}"
            a.b(skip, GT)                # r9 > 64: skip
            a.cmp_r(1, 3)
            a.b("fail", NE)
            a.label(skip)
            a.subs(9, 9, 1)
            a.b(top, NE)
    a.set16(10, 0, WRITTEN if write else PASS)
    a.label("end")
    a.b("end")
    if not write:
        a.label("fail")
        a.set16(10, 0, FAIL)
        a.label("end2")
        a.b("end2")
    return a, seqs


if __name__ == "__main__":
    for path, write in ((sys.argv[2], True), (sys.argv[3], False)):
        a, seqs = program(write)
        open(path, "wb").write(image(sys.argv[1], a, size=0x4000, extra=seqs))
