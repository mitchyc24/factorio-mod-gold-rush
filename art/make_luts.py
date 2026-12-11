#!/usr/bin/env python3
"""Colour grading: the look-up tables the game runs every pixel of the world through.

Usage: python3 art/make_luts.py            writes graphics/lut/{day,dusk,night,dawn}.png
       python3 art/make_luts.py look DIR   also grades a few of the mod's own pictures into DIR
A table is 256 by 16 pixels: sixteen 16x16 squares side by side, one for each level of blue,
with red across and green down. The game blends between tables through the day (data.lua).

The base game leaves the day ungraded and turns the night blue. Gold Rush has a dry, sunlit
day (warm highlights, olive greens, slightly faded), a short amber dusk, a night as dark as the
base game's but a little more indigo, and a rose dawn. Windows (the GUI) are not graded.
"""
import colorsys, os, sys
from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "graphics", "lut")


def clamp(v): return max(0.0, min(1.0, v))
def lum(c): return 0.30 * c[0] + 0.59 * c[1] + 0.11 * c[2]
def lerp(a, b, t): return a + (b - a) * t
def mix(a, b, t): return tuple(lerp(a[i], b[i], t) for i in range(3))
def smooth(t): t = clamp(t); return t * t * (3 - 2 * t)


def curve(v, toe=0.04, gain=1.06):
    """A gentle S: shadows keep a little air, the middle gains contrast."""
    s = v * v * (3 - 2 * v)
    return clamp(toe + (1 - toe) * lerp(v, s, 0.35) * gain)


def day(c):
    h, s, v = colorsys.rgb_to_hsv(*c)
    # greens lean towards olive and straw, the way dry grass does; blues are left alone
    green = max(0.0, 1 - abs(h - 0.30) / 0.14)
    h -= 0.035 * green
    s *= 1 - 0.20 * green
    s *= 0.93                                   # faded by the sun
    r, g, b = colorsys.hsv_to_rgb(h % 1.0, clamp(s), v)
    l = lum((r, g, b))
    warm = (1.045, 1.0, 0.905)                  # highlights
    cool = (1.00, 0.985, 0.97)                  # shadows: nearly neutral, so night lights still read
    t = smooth(l)
    out = [clamp(curve(x) * lerp(cool[i], warm[i], t)) for i, x in enumerate((r, g, b))]
    return tuple(out)


def dusk(c):
    r, g, b = day(c)
    l = lum((r, g, b))
    grey = (l, l, l)
    r, g, b = mix((r, g, b), grey, 0.18)
    amber = (1.00, 0.70, 0.44)
    k = 0.66                                    # about as dark as the base game's sunset
    return tuple(clamp(x * amber[i] * k + 0.012 * (i == 0)) for i, x in enumerate((r, g, b)))


def dawn(c):
    r, g, b = day(c)
    l = lum((r, g, b))
    r, g, b = mix((r, g, b), (l, l, l), 0.22)
    rose = (0.95, 0.72, 0.70)
    k = 0.64
    return tuple(clamp(x * rose[i] * k) for i, x in enumerate((r, g, b)))


def night(c):
    # The base game's night takes white to about (53, 63, 108). This keeps that brightness, so
    # nothing is harder to see than it was, and deepens the blue a little.
    l = lum(c)
    r, g, b = mix(c, (l, l, l), 0.50)
    tint = (0.195, 0.240, 0.435)
    return tuple(clamp(x * tint[i]) for i, x in enumerate((r, g, b)))


TABLES = {"day": day, "dusk": dusk, "night": night, "dawn": dawn}


def table(fn):
    im = Image.new("RGB", (256, 16))
    px = im.load()
    for b in range(16):
        for g in range(16):
            for r in range(16):
                out = fn((r / 15, g / 15, b / 15))
                px[b * 16 + r, g] = tuple(int(round(v * 255)) for v in out)
    return im


def grade(im, fn):
    """Run a picture through a table the way the game does (nearest lattice point is near enough)."""
    cache = {}
    im = im.convert("RGBA")
    px = im.load()
    for y in range(im.height):
        for x in range(im.width):
            r, g, b, a = px[x, y]
            key = (r >> 2, g >> 2, b >> 2)
            if key not in cache:
                cache[key] = tuple(int(round(v * 255)) for v in fn((r / 255, g / 255, b / 255)))
            px[x, y] = cache[key] + (a,)
    return im


def look(folder):
    os.makedirs(folder, exist_ok=True)
    for src in ("docs/img/towns/sacramento.jpg", "docs/img/towns/santa-fe.jpg"):
        path = os.path.join(ROOT, src)
        if not os.path.exists(path):
            continue
        im = Image.open(path).convert("RGB")
        im.thumbnail((520, 520))
        sheet = Image.new("RGB", (im.width * 5, im.height))
        sheet.paste(im, (0, 0))
        for i, name in enumerate(("day", "dusk", "night", "dawn")):
            sheet.paste(grade(im, TABLES[name]).convert("RGB"), ((i + 1) * im.width, 0))
        sheet.save(os.path.join(folder, "lut-" + os.path.basename(src).replace(".jpg", ".png")))


def main():
    os.makedirs(OUT, exist_ok=True)
    for name, fn in TABLES.items():
        table(fn).save(os.path.join(OUT, name + ".png"))
    print("wrote", len(TABLES), "tables")


if __name__ == "__main__":
    main()
    if len(sys.argv) > 2 and sys.argv[1] == "look":
        look(sys.argv[2])
