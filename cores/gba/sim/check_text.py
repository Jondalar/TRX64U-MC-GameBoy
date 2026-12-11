#!/usr/bin/env python3
# SPDX-License-Identifier: CERN-OHL-S-2.0
# Reads the result line of a jsmolka/gba-tests program from a frame (tb_gba --out, 240 x 160 PPM): the programs draw "All tests passed"
# at (56, 76) or "Failed test NNN" at (60, 76) in mode 4 with tonclib's 8 x 8 glyphs (their lib/glyphs.asm), black on white.
#   check_text.py FRAME.ppm GLYPHS.asm      prints the text it reads; exit 0 for "All tests passed" on an otherwise white screen, 1 else
import re, sys

def ppm(path):
    d = open(path, "rb").read()
    parts = d.split(b"\n", 3)
    if parts[0] != b"P6" or parts[1] != b"240 160":
        sys.exit("check_text: %s is not a 240 x 160 PPM" % path)
    px = parts[3]
    return [[px[(y * 240 + x) * 3:(y * 240 + x) * 3 + 3] for x in range(240)] for y in range(160)]

def glyphs(path):
    words = [int(w, 16) for w in re.findall(r"0x([0-9A-Fa-f]{8})", open(path).read())]
    g = {}
    for c in range(32, 32 + len(words) // 2):
        up, lo = words[2 * (c - 32)], words[2 * (c - 32) + 1]
        g[chr(c)] = tuple((up if i < 32 else lo) >> (i % 32) & 1 for i in range(64))
    return g

frame, g = ppm(sys.argv[1]), glyphs(sys.argv[2])
WHITE, BLACK = b"\xff\xff\xff", b"\x00\x00\x00"
odd = sum(1 for row in frame for p in row if p not in (WHITE, BLACK))
cell = lambda x0: tuple(1 if frame[76 + i // 8][x0 + i % 8] == BLACK else 0 for i in range(64))
def read(x0, n):
    out = ""
    for k in range(n):
        m = [c for c, bits in g.items() if bits == cell(x0 + 8 * k)]
        out += m[0] if m else "?"
    return out
best = min((read(56, 16), read(60, 15)), key=lambda s: s.count("?"))
# every black pixel outside the text line is wrong
stray = sum(1 for y in range(160) for x in range(240) if frame[y][x] == BLACK and not (76 <= y < 84 and 56 <= x < 184))
print("%s%s" % (best.strip(), "" if not (odd or stray) else " (+%d other pixels, %d not black or white)" % (stray, odd)))
sys.exit(0 if best == "All tests passed" and not odd and not stray else 1)
