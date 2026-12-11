#!/usr/bin/env python3
"""Three candidate thumbnails for the mod, drawn at four times size and shrunk to 144 px.
Usage: python3 art/make_thumbs.py            writes art/thumbs/thumb-{a,b,c}.png (+ -big.png)
       python3 art/make_thumbs.py a          also copies that one to thumbnail.png
"""
import math
import os
import random
import sys
import tempfile

import cairo
from PIL import Image

import make_art as A
import make_map as MM
import make_pitch as MP
import train3d as T

K = 4
OUT = os.path.join(A.ROOT, "art", "thumbs")
rgb, shade, mix = A.rgb, A.shade, A.mix


def canvas():
    s = cairo.ImageSurface(cairo.FORMAT_ARGB32, 144 * K, 144 * K)
    c = cairo.Context(s)
    c.set_antialias(cairo.ANTIALIAS_BEST)
    c.scale(K, K)
    return s, c


def to_surface(im):
    with tempfile.NamedTemporaryFile(suffix=".png") as f:
        im.save(f.name)
        return cairo.ImageSurface.create_from_png(f.name)


def engine(name="steam-locomotive", scale=1.4):
    return MP.side(T.VEHICLES[name](), scale)


def paste(c, im, x, y, w):
    """Draw a PIL image w units wide with its bottom-left corner at x, y."""
    surf = to_surface(im)
    k = w / im.width
    c.save()
    c.translate(x, y - im.height * k)
    c.scale(k, k)
    c.set_source_surface(surf, 0, 0)
    c.get_source().set_filter(cairo.FILTER_BEST)
    c.paint()
    c.restore()
    return im.height * k


def lettering(c, s, cx, y, size, col, edge=None, edge_w=0, font="Noto Serif", spread=0):
    """Text centred on cx with its baseline at y, optionally outlined, optionally letter-spaced."""
    c.select_font_face(font, cairo.FONT_SLANT_NORMAL, cairo.FONT_WEIGHT_BOLD)
    c.set_font_size(size)
    widths = [c.text_extents(ch).x_advance for ch in s]
    total = sum(widths) + spread * (len(s) - 1)
    x = cx - total / 2
    c.new_path()
    for ch, w in zip(s, widths):
        c.move_to(x, y)
        c.text_path(ch)
        x += w + spread
    if edge:
        c.set_line_join(cairo.LINE_JOIN_ROUND)
        c.set_source_rgb(*edge)
        c.set_line_width(edge_w)
        c.stroke_preserve()
    c.set_source_rgb(*col)
    c.fill()


def frame(c, col, w=4):
    c.rectangle(w / 2 + 1, w / 2 + 1, 144 - w - 2, 144 - w - 2)
    A.stroke(c, col, w)


def finish(surface, key):
    os.makedirs(OUT, exist_ok=True)
    big = os.path.join(OUT, f"thumb-{key}-big.png")
    surface.write_to_png(big)
    Image.open(big).convert("RGB").resize((144, 144), Image.LANCZOS).save(os.path.join(OUT, f"thumb-{key}.png"))


# A: the express crossing in front of the setting sun -------------------------------------------

def thumb_a():
    s, c = canvas()
    g = cairo.LinearGradient(0, 0, 0, 120)
    g.add_color_stop_rgb(0, *rgb("f4bd58")); g.add_color_stop_rgb(0.6, *rgb("d9742f")); g.add_color_stop_rgb(1, *rgb("8a3a1e"))
    c.rectangle(0, 0, 144, 144); c.set_source(g); c.fill()
    c.arc(72, 86, 40, 0, 7); A.fill(c, rgb("ffe9a6"), 0.92)
    c.arc(72, 86, 46, 0, 7); A.fill(c, rgb("ffe9a6"), 0.18)
    # buttes on the skyline
    far = rgb("7a321c")
    A.poly(c, [(0, 110), (0, 92), (10, 90), (14, 80), (34, 80), (38, 91), (52, 96), (60, 110)]); A.fill(c, far)
    A.poly(c, [(96, 110), (104, 94), (112, 92), (115, 84), (126, 84), (129, 93), (144, 96), (144, 110)]); A.fill(c, far)
    # the ground, the ballast and the track
    c.rectangle(0, 108, 144, 36); A.fill(c, rgb("3a1c12"))
    A.poly(c, [(0, 121), (144, 121), (144, 128), (0, 128)]); A.fill(c, rgb("57301c"))
    for x in range(-2, 146, 6):
        c.rectangle(x, 120.5, 3, 3); A.fill(c, rgb("24100a"))
    c.rectangle(0, 119.4, 144, 1.4); A.fill(c, rgb("d8c7b0"))
    # smoke trailing back over the title's shoulder
    rnd = random.Random(3)
    for i in range(16):
        t = i / 15
        x = 103 - t * 96 + rnd.uniform(-2, 2)
        y = 68 - 14 * math.sqrt(t) - t * 4 + rnd.uniform(-1.5, 1.5)
        r = 4.5 + t * 9
        puff = cairo.RadialGradient(x, y, 0, x, y, r)
        puff.add_color_stop_rgba(0, 1, 0.95, 0.84, 0.5 - t * 0.3); puff.add_color_stop_rgba(1, 1, 0.95, 0.84, 0)
        c.arc(x, y, r, 0, 7); c.set_source(puff); c.fill()
    c.save(); c.translate(72, 121.5); c.scale(56, 2.6); c.arc(0, 0, 1, 0, 7); c.restore(); A.fill(c, rgb("1a0a06"), 0.55)
    paste(c, engine(), 15, 120.2, 114)
    # a little gold in the corner
    A.ingot(c, 6, 131, w=17, h=6, d=6, sk=4); A.ingot(c, 13, 124.5, w=17, h=6, d=6, sk=4)
    lettering(c, "GOLD", 72, 31, 31, rgb("fff0c2"), rgb("2a120a"), 3.2)
    lettering(c, "RUSH", 72, 58, 31, rgb("fff0c2"), rgb("2a120a"), 3.2)
    frame(c, rgb("2a120a"))
    finish(s, "a")


# B: a printed handbill ---------------------------------------------------------------------------

def sepia(im, dark, light):
    """One ink on paper: luminance mapped from the ink colour to the paper colour."""
    im = im.convert("RGBA")
    px = im.load()
    for y in range(im.height):
        for x in range(im.width):
            r, g, b, a = px[x, y]
            t = min(1.0, ((0.3 * r + 0.59 * g + 0.11 * b) / 255) ** 0.8 * 1.25)
            px[x, y] = tuple(int(255 * (dark[i] * (1 - t) + light[i] * t)) for i in range(3)) + (a,)
    return im


def thumb_b():
    s, c = canvas()
    paper, ink, red = rgb("ead9ae"), rgb("2b1a10"), rgb("a3301c")
    c.rectangle(0, 0, 144, 144); A.fill(c, paper)
    rnd = random.Random(11)
    for _ in range(70):   # foxing
        c.arc(rnd.uniform(0, 144), rnd.uniform(0, 144), rnd.uniform(2, 9), 0, 7); A.fill(c, rgb("b98f4e"), rnd.uniform(0.03, 0.09))
    g = cairo.RadialGradient(72, 72, 52, 72, 72, 104)
    g.add_color_stop_rgba(0, 0.45, 0.28, 0.1, 0); g.add_color_stop_rgba(1, 0.45, 0.28, 0.1, 0.55)
    c.rectangle(0, 0, 144, 144); c.set_source(g); c.fill()
    c.rectangle(5, 5, 134, 134); A.stroke(c, ink, 2.6)
    c.rectangle(9, 9, 126, 126); A.stroke(c, ink, 0.8)
    lettering(c, "GOLD", 72, 40, 34, ink, spread=1.5)
    lettering(c, "RUSH", 72, 69, 34, red, ink, 1.2, spread=1.5)
    for x0, x1 in ((16, 60), (84, 128)):
        c.move_to(x0, 75.5); c.line_to(x1, 75.5); A.stroke(c, ink, 1.2)
    A.poly(c, [(72, 71.5), (77, 75.5), (72, 79.5), (67, 75.5)]); A.fill(c, ink)
    paste(c, sepia(engine(), ink, mix(paper, rgb("ffffff"), 0.15)), 20, 113, 104)
    c.move_to(14, 113.6); c.line_to(130, 113.6); A.stroke(c, ink, 1.4)
    c.rectangle(14, 118, 116, 14); A.fill(c, red)
    lettering(c, "RAILS · GOLD · TRADE", 72, 128.6, 9.2, rgb("f6e8c4"), spread=0.5)
    finish(s, "b")


# C: the country, and a line across it ---------------------------------------------------------

BOX = (380, 96, 1150)   # the square of art/map-preview.png shown: left, top, side


def map_xy(lat, lon):
    x, y = MM.tile(lat, lon)
    px, py = (x - MM.X0) / 4, (y - MM.Y0) / 4 - 150.5
    return (px - BOX[0]) / BOX[2] * 144, (py - BOX[1]) / BOX[2] * 144


def land_mask():
    """Land from the map preview: whatever is not sea-blue."""
    im = Image.open(os.path.join(A.ROOT, "art", "map-preview.png")).convert("RGB")
    im = im.crop((BOX[0], BOX[1], BOX[0] + BOX[2], BOX[1] + BOX[2]))
    px = im.load()
    mask = Image.new("L", im.size, 0)
    mp = mask.load()
    for y in range(im.height):
        for x in range(im.width):
            r, g, b = px[x, y]
            if not (b > r + 20 and b > g and g < 105):
                mp[x, y] = 255
    return mask.resize((144 * K, 144 * K), Image.LANCZOS)


def thumb_c():
    s, c = canvas()
    sea, land, edge = rgb("16323f"), rgb("e3cf9c"), rgb("5a4526")
    g = cairo.LinearGradient(0, 0, 144, 144)
    g.add_color_stop_rgb(0, *shade(sea, 1.25)); g.add_color_stop_rgb(1, *shade(sea, 0.7))
    c.rectangle(0, 0, 144, 144); c.set_source(g); c.fill()
    mask = land_mask()
    # a dark edge under the land, then the land itself
    for col, grow in ((edge, 5), (land, 0)):
        m = mask
        if grow:
            from PIL import ImageFilter
            m = mask.filter(ImageFilter.MaxFilter(grow))
        layer = Image.new("RGBA", m.size, tuple(int(v * 255) for v in col) + (255,))
        layer.putalpha(m)
        surf = to_surface(layer)
        c.save(); c.scale(1 / K, 1 / K); c.set_source_surface(surf, 0, 0); c.paint(); c.restore()
    # shade the north, where the title sits
    g = cairo.LinearGradient(0, 0, 0, 62)
    g.add_color_stop_rgba(0, 0.05, 0.1, 0.13, 0.86); g.add_color_stop_rgba(0.75, 0.05, 0.1, 0.13, 0.5); g.add_color_stop_rgba(1, 0.05, 0.1, 0.13, 0)
    c.rectangle(0, 0, 144, 62); c.set_source(g); c.fill()
    # the line: San Francisco to New York by the towns on the way
    route = [(37.77, -122.42), (38.58, -121.49), (39.31, -119.65), (40.76, -111.89), (41.14, -104.82), (41.26, -95.94),
             (41.88, -87.63), (40.44, -80.00), (40.71, -74.01)]
    pts = [map_xy(*p) for p in route]
    c.set_line_join(cairo.LINE_JOIN_ROUND); c.set_line_cap(cairo.LINE_CAP_ROUND)
    c.move_to(*pts[0])
    for p in pts[1:]:
        c.line_to(*p)
    path = c.copy_path()
    A.stroke(c, rgb("f6ecd0"), 4.4)
    c.append_path(path); A.stroke(c, rgb("8f2415"), 2.6)
    c.append_path(path); c.set_dash([1.1, 2.6]); A.stroke(c, rgb("f6ecd0"), 1.2); c.set_dash([])
    for p in pts[2:]:
        c.arc(p[0], p[1], 2.3, 0, 7); A.fill_stroke(c, rgb("f6ecd0"), rgb("2b1a10"), 0.9)
    # the gold field
    gx, gy = map_xy(38.35, -120.75)
    c.arc(gx, gy, 9, 0, 7); A.fill(c, rgb("ffd23a"), 0.3)
    rnd = random.Random(7)
    A.nugget(c, rnd, gx, gy, 6.5, True)
    # bars in the Gulf
    A.ingot(c, 76, 129, w=20, h=7, d=7, sk=5); A.ingot(c, 98, 129, w=20, h=7, d=7, sk=5); A.ingot(c, 87, 121.5, w=20, h=7, d=7, sk=5)
    lettering(c, "GOLD", 72, 29, 30, rgb("ffd65a"), rgb("1a0e06"), 3.0)
    lettering(c, "RUSH", 72, 55, 30, rgb("ffd65a"), rgb("1a0e06"), 3.0)
    frame(c, rgb("c79a2e"), 3)
    finish(s, "c")


def main():
    thumb_a(); thumb_b(); thumb_c()
    if len(sys.argv) > 1:
        Image.open(os.path.join(OUT, f"thumb-{sys.argv[1]}.png")).save(os.path.join(A.ROOT, "thumbnail.png"))
        print("thumbnail.png is now", sys.argv[1])
    # a sheet for choosing: each at four times size, and at the size the game shows it
    names = ("a", "b", "c")
    sheet = Image.new("RGB", (3 * 596 + 20, 576 + 144 + 60), (36, 34, 32))
    for i, n in enumerate(names):
        sheet.paste(Image.open(os.path.join(OUT, f"thumb-{n}-big.png")).convert("RGB"), (20 + i * 596, 20))
        sheet.paste(Image.open(os.path.join(OUT, f"thumb-{n}.png")), (20 + i * 596 + 216, 616))
    sheet.save(os.path.join(OUT, "choose.png"))


if __name__ == "__main__":
    main()
