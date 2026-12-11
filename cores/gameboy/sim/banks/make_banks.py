#!/usr/bin/env python3
# SPDX-License-Identifier: CERN-OHL-S-2.0
# The mapper bench (spec docs/specs/gameboy.md S5): cartridge images for MBC1, MBC2, MBC3 and MBC5 whose every 16 KiB bank holds its own
# number at offset 0, with a table for banks.asm's interpreter. The expected values come from the mapper model below, written from the
# mappers' documented behaviour (Pan Docs), not from Game Bub's code.
#
#   make_banks.py INTERPRETER.gb OUTDIR     writes OUTDIR/<name>.gb for every image of IMAGES, OUTDIR/<name>_2x.gb for those of DOUBLE
#                                           (Game Boy Color programs that switch to double speed first, S2) and OUTDIR/control.gb (S5's
#                                           control: an MBC5 image whose header says MBC1; its table must fail)
# rgbfix (rgbds) then fixes logo and checksums (run.sh).
import random
import sys

TABLE = 0x0200

# name, header type, ROM banks, RAM bytes, steps
DOUBLE = ("mbc3_2m", "mbc5_8m")
IMAGES = [
    ("mbc1_512k", 0x03, 32, 32768),
    ("mbc1_2m", 0x03, 128, 8192),
    ("mbc2_128k", 0x06, 8, 512),
    ("mbc3_2m", 0x10, 128, 32768),
    ("mbc3_64k", 0x13, 4, 8192),
    ("mbc5_8m", 0x1B, 512, 131072),
    ("mbc5_256k", 0x1B, 16, 8192),
]
RAM_CODE = {0: 0, 2048: 1, 8192: 2, 32768: 3, 131072: 4, 65536: 5, 512: 0}
KIND = {0x03: "mbc1", 0x06: "mbc2", 0x10: "mbc3", 0x13: "mbc3", 0x1B: "mbc5"}


class Mapper:
    """The cartridge as a game sees it: bank registers, RAM, the MBC3 clock is checked by the table, not modelled here."""

    def __init__(self, kind, banks, ram):
        self.kind, self.banks, self.ram_size = kind, banks, ram
        self.ram = bytearray([0xFF] * max(ram, 1))
        self.ram_on = False
        self.lo, self.hi, self.mode, self.ram_bank = 1, 0, 0, 0

    def write(self, a, v):
        k = self.kind
        if k == "mbc2":
            if a < 0x4000:
                if a & 0x100:
                    self.lo = (v & 15) or 1
                else:
                    self.ram_on = (v & 15) == 0x0A
            elif 0xA000 <= a < 0xC000 and self.ram_on:
                self.ram[a & 0x1FF] = v & 15
            return
        if a < 0x2000:
            self.ram_on = (v if k == "mbc5" else v & 15) == 0x0A
        elif a < 0x4000:
            if k == "mbc1":
                self.lo = (v & 31) or 1
            elif k == "mbc3":
                self.lo = (v & 127) or 1
            elif a < 0x3000:
                self.lo = v
            else:
                self.hi = v & 1
        elif a < 0x6000:
            if k == "mbc1":
                self.hi = v & 3
            else:
                self.ram_bank = v & 15
        elif a < 0x8000:
            if k == "mbc1":
                self.mode = v & 1
        elif 0xA000 <= a < 0xC000:
            off = self.ram_off(a)
            if off is not None:
                self.ram[off] = v

    def rom_bank(self, high):
        k = self.kind
        if k == "mbc1":
            b = (self.hi << 5 | self.lo) if high else (self.hi << 5 if self.mode else 0)
        elif k == "mbc5":
            b = (self.hi << 8 | self.lo) if high else 0
        else:
            b = self.lo if high else 0
        return b % self.banks

    def ram_off(self, a):
        if not self.ram_on or self.ram_size == 0:
            return None
        if self.kind == "mbc1":
            bank = self.hi if self.mode else 0
        else:
            bank = self.ram_bank
        if self.kind == "mbc3" and bank & 8:
            return None
        return (bank << 13 | (a & 0x1FFF)) % self.ram_size

    def read(self, a):
        if a < 0x4000:
            b = self.rom_bank(False)
            return [b & 255, b >> 8][a] if a < 2 else None
        if a < 0x8000:
            b = self.rom_bank(True)
            return [b & 255, b >> 8][a - 0x4000]
        if self.kind == "mbc2":
            return 0xF0 | self.ram[a & 0x1FF] if self.ram_on else 0xFF
        off = self.ram_off(a)
        return 0xFF if off is None else self.ram[off]


class Table:
    def __init__(self, m, double=False):
        self.m, self.b, self.f = m, bytearray(), 2 if double else 1
        if double:
            self.b.append(4)                                  # double speed first; the waits count twice the rounds

    def w(self, a, v):
        self.m.write(a, v)
        self.b += bytes([1, a & 255, a >> 8, v & 255])

    def c(self, a, v=None):
        v = self.m.read(a) if v is None else v
        self.b += bytes([2, a & 255, a >> 8, v & 255])

    def rom(self):
        self.c(0x4000)
        self.c(0x4001)

    def wait(self, n):
        self.b += bytes([3, n * self.f])


def rom_steps(t, kind, banks, rng):
    """Bank switches: up, down, random, the zero rule, past the size."""
    sel = {
        "mbc1": lambda n: (t.w(0x2000, n & 31), t.w(0x4000, n >> 5 & 3)),
        "mbc2": lambda n: t.w(0x2100, n & 15),
        "mbc3": lambda n: t.w(0x2000, n & 127),
        "mbc5": lambda n: (t.w(0x2000, n & 255), t.w(0x3000, n >> 8 & 1)),
    }[kind]
    reg_banks = {"mbc1": 128, "mbc2": 16, "mbc3": 128, "mbc5": 512}[kind]
    for n in list(range(banks)) + (list(range(banks - 1, -1, -1)) if banks <= 128 else []):   # down too where bank 0 has room
        sel(n)
        t.rom()
    for _ in range(64):
        sel(rng.randrange(reg_banks))
        t.rom()
    for n in range(banks, reg_banks, max(1, (reg_banks - banks) // 16)):   # past the size: wraps as the header's size says
        sel(n)
        t.rom()
    if kind == "mbc2":                                       # A8 clear writes RAM enable, not the bank
        sel(5)
        t.w(0x2000, 0x03)
        t.rom()
    if kind == "mbc3":                                       # bit 7 is not a bank bit
        t.w(0x2000, 0x83)
        t.rom()


def ram_steps(t, kind, ram, rng):
    if ram == 0:
        return
    t.w(0x0000, 0x0A)
    if kind == "mbc2":
        for a in (0xA000, 0xA001, 0xA1FF, 0xA0F0):
            t.w(a, rng.randrange(256))
        for a in (0xA000, 0xA001, 0xA1FF, 0xA0F0, 0xA200, 0xA3FF, 0xBE01, 0xBFFF):   # 512 nibbles, mirrored, upper nibble 1s
            t.c(a)
    else:
        nb = max(1, ram // 8192)
        if kind == "mbc1":
            t.w(0x6000, 1)
            pick = lambda b: t.w(0x4000, b)
        else:
            pick = lambda b: t.w(0x4000, b)
        for b in range(nb):
            pick(b)
            for a in (0xA000, 0xA001, 0xBFFF):
                t.w(a, rng.randrange(256))
        order = list(range(nb)) * 2
        rng.shuffle(order)
        for b in order:
            pick(b)
            for a in (0xA000, 0xA001, 0xBFFF):
                t.c(a)
        if kind == "mbc1":                                   # mode 0: RAM bank 0 whatever BANK2 holds
            t.w(0x4000, 3)
            t.w(0x6000, 0)
            t.c(0xA000)
            t.c(0xBFFF)
            t.w(0x4000, 0)
    t.w(0x0000, 0x00)                                        # disabled: 0xFF
    t.c(0xA000)


def mbc1_zero_region(t, banks):
    """MBC1 mode 1: 0x0000-0x3FFF follows BANK2 (images of 1 MiB and more)."""
    if banks < 64:
        return
    t.w(0x6000, 1)
    for b2 in (1, 2, 3, 0):
        t.w(0x4000, b2)
        t.c(0x0000)
        t.c(0x0001)
        t.w(0x2000, 0)                                       # 0x20, 0x40, 0x60 at 0x4000 read as 0x21, 0x41, 0x61
        t.rom()
    t.w(0x6000, 0)


def rtc_steps(t):
    """MBC3 clock: stop it at day 511 23:59:59, start it, after 1.3 s the latched time is day 0 0:00:00 with the carry; latched values
    stay while the clock runs; a new latch after 2.6 s says 1 s."""
    m = t.m
    sel = lambda r: t.b.extend([1, 0x00, 0x40, r])          # register select without touching the RAM model
    wr = lambda v: t.b.extend([1, 0x00, 0xA0, v])
    rd = lambda v: t.b.extend([2, 0x00, 0xA0, v])
    latch = lambda: t.b.extend([1, 0x00, 0x60, 0, 1, 0x00, 0x60, 1])
    t.b.extend([1, 0x00, 0x00, 0x0A])
    sel(0x0C); wr(0x40)
    sel(0x08); wr(59)
    sel(0x09); wr(59)
    sel(0x0A); wr(23)
    sel(0x0B); wr(0xFF)
    sel(0x0C); wr(0x01)
    t.wait(3)
    latch()
    for r, v in ((0x08, 0), (0x09, 0), (0x0A, 0), (0x0B, 0), (0x0C, 0x80)):
        sel(r); rd(v)
    t.wait(3)
    sel(0x08); rd(0)
    latch()
    rd(1)
    sel(0x0C); wr(0x40)                                      # stop it again, leave the RAM banking to the model's state
    t.b.extend([1, 0x00, 0x40, m.ram_bank, 1, 0x00, 0x00, 0x00])


def build(interp, kind, htype, banks, ram, seed, double=False):
    rng = random.Random(seed)
    img = bytearray(banks * 0x4000)
    for b in range(banks):
        img[b * 0x4000:b * 0x4000 + 2] = bytes([b & 255, b >> 8])
    m = Mapper(kind, banks, ram)
    t = Table(m, double)
    rom_steps(t, kind, banks, rng)
    if kind == "mbc1":
        mbc1_zero_region(t, banks)
    ram_steps(t, kind, ram, rng)
    if htype == 0x10:
        rtc_steps(t)
    t.b.append(0)
    if TABLE + len(t.b) > 0x4000:
        sys.exit(f"make_banks: the table of {kind} {banks} banks is {len(t.b)} bytes, more than bank 0 holds")
    img[2:0x4000] = interp[2:0x4000]
    img[TABLE:TABLE + len(t.b)] = t.b
    img[0x147] = htype
    img[0x148] = (banks // 2).bit_length() - 1
    img[0x149] = RAM_CODE[ram]
    if double:
        img[0x143] = 0x80                                     # a Game Boy Color program (the bench runs it in that mode)
    if kind == "mbc1":                                        # mode 1 maps 0x20/0x40/0x60 at 0x0000: the same code there
        for b in (0x20, 0x40, 0x60):
            if b < banks:
                img[b * 0x4000 + 2:(b + 1) * 0x4000] = img[2:0x4000]
    return img


def main():
    if len(sys.argv) != 3:
        sys.exit("usage: make_banks.py INTERPRETER.gb OUTDIR")
    interp = open(sys.argv[1], "rb").read()
    out = sys.argv[2]
    for i, (name, htype, banks, ram) in enumerate(IMAGES):
        open(f"{out}/{name}.gb", "wb").write(build(interp, KIND[htype], htype, banks, ram, i))
    # Game Boy Color at double speed: the clock cartridge (its waits keep their time) and the largest image
    for i, (name, htype, banks, ram) in enumerate(IMAGES):
        if name in DOUBLE:
            open(f"{out}/{name}_2x.gb", "wb").write(build(interp, KIND[htype], htype, banks, ram, 100 + i, double=True))
    ctl = build(interp, "mbc5", 0x1B, 16, 8192, 99)
    ctl[0x147] = 0x03                                         # the header says MBC1: S5's control
    open(f"{out}/control.gb", "wb").write(ctl)


if __name__ == "__main__":
    main()
