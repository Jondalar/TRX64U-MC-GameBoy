#!/usr/bin/env python3
# SPDX-License-Identifier: CERN-OHL-S-2.0
# G7 (spec docs/specs/gba.md): reads the pictures the bench drew from the programs of make_pic.py and obj/make_obj.py, hashes each
# (SHA-256 of the 240 x 160 RGB pixels, first 16 hex digits) and compares the hash with pic/pic.expect, which holds the hashes of
# pictures checked against the board (one line "name hash"). A picture without a line there is reported "no board reference yet"
# and fails nothing. Every picture must have at least 8 colours (a blank or one-colour picture fails), and the control: the same
# picture with red and blue swapped must hash differently (a picture the control cannot tell apart proves nothing about colour).
# Writes a contact sheet (PNG, the pictures 2x in rows of four, names in the order given) for the eye.
#   check_pic.py EXPECT SHEET.png NAME=FILE.ppm ...
import hashlib
import struct
import sys
import zlib

W, H = 240, 160


def pixels(path):
    d = open(path, "rb").read()
    if not d.startswith(b"P6\n240 160\n255\n"):
        raise SystemExit("check_pic: %s is not the bench's 240 x 160 PPM" % path)
    p = d[len(b"P6\n240 160\n255\n"):]
    if len(p) != W * H * 3:
        raise SystemExit("check_pic: %s has %d pixel bytes" % (path, len(p)))
    return p


def digest(p): return hashlib.sha256(p).hexdigest()[:16]


def swap_rb(p):
    b = bytearray(p)
    b[0::3], b[2::3] = p[2::3], p[0::3]
    return bytes(b)


def sheet(path, pics, cols=4, scale=2, gap=4):
    rows = (len(pics) + cols - 1) // cols
    sw, sh = cols * (W * scale + gap) + gap, rows * (H * scale + gap) + gap
    img = bytearray(b"\x40\x40\x40" * sw * sh)
    for i, p in enumerate(pics):
        ox, oy = gap + (i % cols) * (W * scale + gap), gap + (i // cols) * (H * scale + gap)
        for y in range(H * scale):
            src = (y // scale) * W * 3
            line = bytearray()
            for x in range(W):
                line += p[src + 3 * x:src + 3 * x + 3] * scale
            o = ((oy + y) * sw + ox) * 3
            img[o:o + len(line)] = line
    raw = b"".join(b"\x00" + bytes(img[y * sw * 3:(y + 1) * sw * 3]) for y in range(sh))

    def ch(t, b): return struct.pack(">I", len(b)) + t + b + struct.pack(">I", zlib.crc32(t + b) & 0xFFFFFFFF)
    open(path, "wb").write(b"\x89PNG\r\n\x1a\n" + ch(b"IHDR", struct.pack(">IIBBBBB", sw, sh, 8, 2, 0, 0, 0))
                           + ch(b"IDAT", zlib.compress(raw, 6)) + ch(b"IEND", b""))


def main():
    expect_path, sheet_path, items = sys.argv[1], sys.argv[2], sys.argv[3:]
    expect = {}
    for line in open(expect_path):
        f = line.split("#")[0].split()
        if len(f) == 2:
            expect[f[0]] = f[1]
    bad, pics, unref = 0, [], 0
    for it in items:
        name, path = it.split("=", 1)
        p = pixels(path)
        pics.append(p)
        h, colours = digest(p), len({p[k:k + 3] for k in range(0, len(p), 3)})
        if colours < 8:
            print("FAIL pic %s: %d colours (blank)" % (name, colours))
            bad += 1
            continue
        if digest(swap_rb(p)) == h:
            print("FAIL pic %s (control): red and blue swapped hash the same" % name)
            bad += 1
            continue
        if name not in expect:
            print("ok   pic %s: %s, %d colours, no board reference yet" % (name, h, colours))
            unref += 1
        elif expect[name] == h:
            print("ok   pic %s: %s as checked on the board" % (name, h))
        else:
            print("FAIL pic %s: %s, the board's picture hashed %s" % (name, h, expect[name]))
            bad += 1
    sheet(sheet_path, pics)
    print("pic: contact sheet %s; %d of %d without a board reference" % (sheet_path, unref, len(items)))
    sys.exit(1 if bad else 0)


if __name__ == "__main__":
    main()
