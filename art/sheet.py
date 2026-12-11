#!/usr/bin/env python3
"""Review helper: paste images side by side on a ground-coloured background.
Usage: art/sheet.py out.png scale bg image..."""
import sys
from PIL import Image
out, scale, bg = sys.argv[1], float(sys.argv[2]), sys.argv[3]
ims = [Image.open(p).convert("RGBA") for p in sys.argv[4:]]
w = sum(i.width for i in ims) + 10 * (len(ims) + 1)
h = max(i.height for i in ims) + 20
sheet = Image.new("RGBA", (w, h), bg)
x = 10
for im in ims:
    sheet.alpha_composite(im, (x, h - 10 - im.height))
    x += im.width + 10
if scale != 1:
    sheet = sheet.resize((int(w * scale), int(h * scale)), Image.LANCZOS if scale < 1 else Image.NEAREST)
sheet.save(out)
