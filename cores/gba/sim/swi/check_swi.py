#!/usr/bin/env python3
# SPDX-License-Identifier: CERN-OHL-S-2.0
# G6, the BIOS calls: reads make_swi.py's dump from the picture (tb_gba --out) and checks every call against what this script computes
# from GBATEK's definitions: Div (quotient toward zero, remainder, |quotient|), Sqrt (the integer root), the copies, fills and
# decompressions byte for byte, BitUnPack, VBlankIntrWait (5 interrupts counted, VCOUNT 160 or 161 after the last), Halt (6 counted, VCOUNT
# again 160 or 161). ArcTan2 and the
# affine sets use the BIOS's own tables and polynomial, which are not written down: they are checked against exact trigonometry within
# a tolerance (ArcTan2 0x80 of 0x10000, the affine parameters 2/256, the reference points 2 pixels).
#   check_swi.py PPM [--control]     --control: one expected value changed; must fail
import math
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
sys.argv[0] = "check_swi.py"
import make_swi  # noqa: E402


def s16(b, o): return int.from_bytes(b[o:o + 2], "little", signed=True)
def s32(b, o): return int.from_bytes(b[o:o + 4], "little", signed=True)
def u32(b): return b"".join(int(v & 0xFFFFFFFF).to_bytes(4, "little") for v in b)


def affine(sx, sy, ang):
    t = (ang >> 8) * 2 * math.pi / 256
    c, s = math.cos(t), math.sin(t)
    return sx * c, -sx * s, sy * s, sy * c


def main():
    control = "--control" in sys.argv
    ppm = [x for x in sys.argv[1:] if x != "--control"][0]
    _, _, dump = make_swi.build()
    d = open(ppm, "rb").read()
    p = d[d.index(b"255\n") + 4:]
    pix = [(p[3 * k] >> 3) | (p[3 * k + 1] >> 3) << 5 for k in range(dump.n + 1)]
    if pix[dump.n] != make_swi.DONE:
        print(f"FAIL swi: the program did not finish (pixel {dump.n} is {pix[dump.n]:03X})")
        sys.exit(1)
    got = bytes(v & 0xFF for v in pix[:dump.n])
    bad = n = 0
    first = True
    for name, o, size, kind in dump.items:
        g = got[o:o + size]
        n += 1
        ok, want = True, None
        if kind == "exact":
            if name[0] == "div":
                num, den = name[1], name[2]
                q = abs(num) // abs(den) * (1 if (num < 0) == (den < 0) else -1)
                want = u32([q, num - q * den, abs(q)])
            elif name[0] == "sqrt":
                want = u32([math.isqrt(name[1])])
            else:
                want = name[1]
            if control and first:
                want = bytes([want[0] ^ 1]) + want[1:]
                first = False
            ok = g == want
        elif kind == "atan":
            x, y = name[1], name[2]
            w = round(math.atan2(y, x) / (2 * math.pi) * 0x10000) % 0x10000
            v = int.from_bytes(g[:2], "little")
            ok = min((v - w) % 0x10000, (w - v) % 0x10000) <= 0x80
            want = f"{w:04X} +- 0x80"
        elif kind == "objaffine":
            for k, (sx, sy, ang) in enumerate(name[1]):
                exp = affine(sx, sy, ang)
                ok &= all(abs(s16(g, 8 * k + 2 * j) - exp[j]) <= 2 for j in range(4))
            want = "pa..pd within 2/256"
        elif kind == "bgaffine":
            for k, (ox, oy, dx, dy, sx, sy, ang) in enumerate(name[1]):
                pa, pb, pc, pd = affine(sx, sy, ang)
                exp = [pa, pb, pc, pd]
                ok &= all(abs(s16(g, 16 * k + 2 * j) - exp[j]) <= 2 for j in range(4))
                ok &= abs(s32(g, 16 * k + 8) - (ox - (pa * dx + pb * dy))) <= 512
                ok &= abs(s32(g, 16 * k + 12) - (oy - (pc * dx + pd * dy))) <= 512
            want = "pa..pd within 2/256, x, y within 2 pixels"
        elif kind == "vblank":
            ok = s32(g, 0) == name[1] and s32(g, 4) in (160, 161)
            want = f"{name[1]} interrupts, VCOUNT 160/161"
        if not ok:
            bad += 1
            print(f"FAIL swi {name[0]} {name[1:] if name[0] in ('div', 'sqrt', 'atan') else ''}: got {g.hex()}, want "
                  f"{want.hex() if isinstance(want, bytes) else want}")
    print(f"{'ok  ' if not bad else 'FAIL'} swi: {n - bad} of {n} BIOS calls as computed")
    sys.exit(1 if bad else 0)


if __name__ == "__main__":
    main()
