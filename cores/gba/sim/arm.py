# SPDX-License-Identifier: CERN-OHL-S-2.0
# A small ARM (ARMv4T, ARM state) assembler for the bench's own test programs (pad/, rtc/, sound/, save/, swi/, mem/): the encodings of the ARM ARM, section
# A5 (data processing, halfword and word transfers, branches), with labels. The cartridge header of a program (entry branch, logo,
# checksum) is taken from a jsmolka/gba-tests program at bench time (image()), so no header bytes are in this repository.
import sys

EQ, NE, GT, AL = 0x0 << 28, 0x1 << 28, 0xC << 28, 0xE << 28
LSL, LSR = 0, 1
AND, EOR, SUB, ADD, CMP, ORR, MOV = 0x0, 0x1, 0x2, 0x4, 0xA, 0xC, 0xD


def imm(v):
    """Data-processing immediate: an 8-bit value rotated right by an even amount."""
    for rot in range(16):
        x = ((v << (2 * rot)) | (v >> (32 - 2 * rot))) & 0xFFFFFFFF if rot else v
        if x < 256:
            return 1 << 25 | rot << 8 | x
    sys.exit("arm: 0x%X is no ARM immediate" % v)


def sh(rm, kind, n):                     # rm shifted by an immediate
    return n << 7 | kind << 5 | rm


def shr(rm, kind, rs):                   # rm shifted by a register
    return rs << 8 | kind << 5 | 1 << 4 | rm


class Asm:
    def __init__(self, base):
        self.base, self.words, self.labels, self.n = base, [], {}, 0

    def here(self):
        return self.base + 4 * len(self.words)

    def label(self, name=None):
        if name is None:
            self.n += 1
            name = f"_l{self.n}"
        self.labels[name] = self.here()
        return name

    def dp(self, op, rd, rn, op2, s=0, cond=AL):
        self.words.append(cond | op << 21 | s << 20 | rn << 16 | rd << 12 | op2)

    def mov(self, rd, v): self.dp(MOV, rd, 0, imm(v))
    def orr(self, rd, rn, v): self.dp(ORR, rd, rn, imm(v))
    def and_(self, rd, rn, v): self.dp(AND, rd, rn, imm(v))
    def add(self, rd, rn, v): self.dp(ADD, rd, rn, imm(v))
    def subs(self, rd, rn, v): self.dp(SUB, rd, rn, imm(v), s=1)
    def cmp(self, rn, v): self.dp(CMP, 0, rn, imm(v), s=1)

    def load(self, rd, v):
        """rd = any 32-bit value: MOV of its lowest non-zero rotated byte, then ORR of the rest."""
        parts, x = [], v & 0xFFFFFFFF
        while x:
            lo = (x & -x).bit_length() - 1
            lo -= lo & 1
            parts.append(x & (0xFF << lo) & 0xFFFFFFFF)
            x &= ~(0xFF << lo) & 0xFFFFFFFF
        self.mov(rd, parts[0] if parts else 0)
        for p in parts[1:]:
            self.orr(rd, rd, p)

    @staticmethod
    def _off8(off):
        if not 0 <= off < 256:
            sys.exit("arm: a halfword transfer's offset is 0..255, not 0x%X" % off)
        return (off >> 4) << 8 | (off & 15)

    def strh(self, rd, rn, off=0):       # STRH rd, [rn, #off]
        self.words.append(AL | 0x01C000B0 | rn << 16 | rd << 12 | self._off8(off))

    def strh_post(self, rd, rn, off):    # STRH rd, [rn], #off
        self.words.append(AL | 0x00C000B0 | rn << 16 | rd << 12 | self._off8(off))

    def ldrh(self, rd, rn, off=0):       # LDRH rd, [rn, #off]
        self.words.append(AL | 0x01D000B0 | rn << 16 | rd << 12 | self._off8(off))

    def ldrh_post(self, rd, rn, off):    # LDRH rd, [rn], #off
        self.words.append(AL | 0x00D000B0 | rn << 16 | rd << 12 | self._off8(off))

    def cmp_r(self, rn, rm): self.dp(CMP, 0, rn, sh(rm, LSL, 0), s=1)
    def mov_r(self, rd, rm): self.dp(MOV, rd, 0, sh(rm, LSL, 0))
    def add_r(self, rd, rn, rm): self.dp(ADD, rd, rn, sh(rm, LSL, 0))
    def orr_r(self, rd, rn, rm): self.dp(ORR, rd, rn, sh(rm, LSL, 0))
    def eor(self, rd, rn, v): self.dp(EOR, rd, rn, imm(v))
    def eor_sh(self, rd, rn, rm, kind=LSL, n=0): self.dp(EOR, rd, rn, sh(rm, kind, n))
    def add_sh(self, rd, rn, rm, kind=LSL, n=0): self.dp(ADD, rd, rn, sh(rm, kind, n))
    def mov_sh(self, rd, rm, kind, n): self.dp(MOV, rd, 0, sh(rm, kind, n))

    # transfers with a register offset: [rn, rm]
    def strh_r(self, rd, rn, rm): self.words.append(AL | 0x018000B0 | rn << 16 | rd << 12 | rm)
    def ldrh_r(self, rd, rn, rm): self.words.append(AL | 0x019000B0 | rn << 16 | rd << 12 | rm)
    def str_r(self, rd, rn, rm): self.words.append(AL | 0x07800000 | rn << 16 | rd << 12 | rm)
    def ldr_r(self, rd, rn, rm): self.words.append(AL | 0x07900000 | rn << 16 | rd << 12 | rm)
    def strb_r(self, rd, rn, rm): self.words.append(AL | 0x07C00000 | rn << 16 | rd << 12 | rm)
    def ldrb_r(self, rd, rn, rm): self.words.append(AL | 0x07D00000 | rn << 16 | rd << 12 | rm)

    def ldr_post(self, rd, rn, off):     # LDR rd, [rn], #off
        self.words.append(AL | 0x04900000 | rn << 16 | rd << 12 | off)

    def swi(self, n):                    # SWI n (ARM state: the BIOS takes the number from bits 23-16)
        self.words.append(AL | 0x0F000000 | (n & 0xFF) << 16)

    def bx(self, rm):
        self.words.append(AL | 0x012FFF10 | rm)

    def ldr(self, rd, rn, off=0):        # LDR rd, [rn, #off]
        if not 0 <= off < 4096:
            sys.exit("arm: a word transfer's offset is 0..4095, not 0x%X" % off)
        self.words.append(AL | 0x05900000 | rn << 16 | rd << 12 | off)

    def str_post(self, rd, rn, off):     # STR rd, [rn], #off
        self.words.append(AL | 0x04800000 | rn << 16 | rd << 12 | off)

    def ldrb_post(self, rd, rn, off):    # LDRB rd, [rn], #off
        self.words.append(AL | 0x04D00000 | rn << 16 | rd << 12 | off)
    def ands(self, rd, rn, v): self.dp(AND, rd, rn, imm(v), s=1)

    def str_(self, rd, rn, off=0):       # STR rd, [rn, #off]
        if not 0 <= off < 4096:
            sys.exit("arm: a word transfer's offset is 0..4095, not 0x%X" % off)
        self.words.append(AL | 0x05800000 | rn << 16 | rd << 12 | off)

    def b(self, name, cond=AL):
        self.words.append((cond, name))

    def set16(self, base_reg, off, v, tmp=1):
        """the halfword I/O register at base_reg + off = v"""
        self.load(tmp, v)
        self.strh(tmp, base_reg, off)

    def code(self):
        out = bytearray()
        for i, w in enumerate(self.words):
            if isinstance(w, tuple):
                cond, name = w
                w = cond | 0x0A000000 | (((self.labels[name] - (self.base + 4 * i) - 8) >> 2) & 0xFFFFFF)
            out += w.to_bytes(4, "little")
        return out


def image(header_source, asm, size=0x400, extra=()):
    """A cartridge image: the header of `header_source`, an entry branch to the program at asm.base, the program; `extra`: (offset,
    bytes) pairs (data the program reads from the cartridge)."""
    src = open(header_source, "rb").read()
    img = bytearray(src[:0xC0]) + bytearray(size - 0xC0)
    img[0:4] = (AL | 0x0A000000 | ((asm.base - 0x08000000 - 8) >> 2)).to_bytes(4, "little")
    c = asm.code()
    o = asm.base - 0x08000000
    img[o:o + len(c)] = c
    for off, data in extra:
        img[off:off + len(data)] = data
    return img
