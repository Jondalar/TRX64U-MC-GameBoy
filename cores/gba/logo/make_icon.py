#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Writes icon.rgb565 beside this file: the 32 x 32 tile of the host menu (RGB565, little endian, 2048 bytes; record 4 of the .cor).
"GBA" in the style of MultiCore's core logos (TRX64U-MultiCore tools/core_logos/build.py, c7f3329d8): its colours, Arial Bold, a 256 px
master snapped to the two colours, then LANCZOS to 32 px. The checked-in icon.rgb565 is what the packer takes (made on macOS, Arial Bold)."""
import os
import struct
from PIL import Image, ImageDraw, ImageFont

BG, INK = (0x07, 0x0A, 0x12), (0xF4, 0xF2, 0xFB)
TEXT, SIZE, Y_ADJUST, MASTER = "GBA", 93, -2, 256
FONTS = ["/System/Library/Fonts/Supplemental/Arial Bold.ttf", "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf"]

face = ImageFont.truetype(next(f for f in FONTS if os.path.exists(f)), SIZE)
image = Image.new("RGB", (MASTER, MASTER), BG)
draw = ImageDraw.Draw(image)
box = draw.textbbox((0, 0), TEXT, font=face)
draw.text(((MASTER - (box[2] - box[0])) // 2 - box[0], (MASTER - (box[3] - box[1])) // 2 - box[1] + Y_ADJUST), TEXT, fill=INK, font=face)
px = image.load()
for y in range(MASTER):
    for x in range(MASTER):
        c = px[x, y]
        px[x, y] = min((BG, INK), key=lambda t: sum((c[i] - t[i]) ** 2 for i in range(3)))
out = bytearray()
for r, g, b in image.resize((32, 32), Image.Resampling.LANCZOS).getdata():
    out += struct.pack("<H", ((r >> 3) << 11) | ((g >> 2) << 5) | (b >> 3))
open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "icon.rgb565"), "wb").write(out)
