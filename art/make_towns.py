#!/usr/bin/env python3
"""Draws the towns' buildings and lays every town out.

Usage: python3 art/make_towns.py            sprites, graphics/towns.lua, scripts/townplans.lua
       python3 art/make_towns.py look DIR   also writes review pictures into DIR
The buildings are drawn the way make_art.py draws: the roof seen from above, the front wall
below it. The plans are worked out here, not in the game, so they can be looked at as pictures:
each town gets streets of buildings chosen for its kind and size from a seed made of its name.
"""
import math, os, random, re, sys
import zlib

import cairo

import make_art as M
from make_art import (TILE, rgb, shade, mix, new, save, poly, fill, stroke, fill_stroke, planks, shingles, bricks, vgrad,
                      text_center, window, door, crate, barrel, log_end, log_pile)

ROOT = M.ROOT
SIZES = {}     # key -> (tiles wide, tiles deep)
TITLES = {}    # key -> what the game calls it

CREAM, INK = "efe2bd", "3b1f10"


# ---------------------------------------------------------------------------- helpers

class Frame:
    """A canvas for one building: a footprint of tw by td tiles, a front wall wall_h pixels high
    standing `yard` pixels back from the footprint's front edge, and the roof above the wall."""
    def __init__(self, key, title, tw, td, wall_h, seed, yard=0, top=0, margin=14):
        self.key, self.tw, self.td = key, tw, td
        TITLES[key] = title
        self.rnd = random.Random(seed)
        self.bw = tw * TILE - 12
        self.foot = td * TILE - 12
        self.yard = yard
        self.depth = self.foot - yard
        self.wall_h = wall_h
        self.W = self.bw + margin * 2
        self.H = self.depth + wall_h + margin + yard + 10 + top
        self.s, self.c = new(self.W, self.H)
        self.x0, self.x1 = margin, margin + self.bw
        self.cx = (self.x0 + self.x1) / 2
        self.yd = self.H - 10
        self.yg = self.yd - yard
        self.yw = self.yg - wall_h
        self.yr = self.yw - self.depth

    def done(self, shadow=None):
        """shadow: (x0, x1, y of its front foot, depth, height) of the box that throws it."""
        rel = f"entity/{self.key}.png"
        save(self.s, rel)
        px, py = (self.x0 + self.x1) / 2, self.yd - self.foot / 2
        M.register(self.key, rel, self.W, self.H, px, py)
        sx0, sx1, sy, sd, sh = shadow or (self.x0, self.x1, self.yg, self.depth, self.wall_h)
        M.shadow_for(self.key + "-shadow", f"entity/{self.key}-shadow.png", self.W, self.H, px, py, sx0, sx1, sy, sd, sh)
        SIZES[self.key] = (self.tw, self.td)
        return self.s


def ell(c, cx, cy, rx, ry):
    c.save(); c.translate(cx, cy); c.scale(rx, ry); c.arc(0, 0, 1, 0, 2 * math.pi); c.restore()


def arch(c, x, y, w, h):
    """A doorway or window with a round head: x, y is its top left corner."""
    r = w / 2
    c.move_to(x, y + h); c.line_to(x, y + r); c.arc(x + r, y + r, r, math.pi, 2 * math.pi); c.line_to(x + w, y + h); c.close_path()


def stones(c, rnd, x, y, w, h, base, rows=None):
    c.save(); c.rectangle(x, y, w, h); c.clip()
    c.rectangle(x, y, w, h); fill(c, shade(base, 0.55))
    rows = rows or max(3, int(h / 11))
    rh = h / rows
    for r in range(rows):
        bx = x - (rnd.random() * 14 if r % 2 else 0)
        while bx < x + w:
            bwid = 14 + rnd.random() * 16
            c.rectangle(bx + 0.7, y + r * rh + 0.7, bwid - 1.4, rh - 1.4); fill(c, shade(base, 0.82 + rnd.random() * 0.34))
            bx += bwid
    c.restore()


def logs(c, rnd, x, y, w, h, base):
    c.save(); c.rectangle(x, y, w, h); c.clip()
    for i in range(int(h / 8) + 1):
        yy = y + i * 8
        c.rectangle(x, yy, w, 8); fill(c, shade(base, 0.85 + rnd.random() * 0.25))
        c.move_to(x, yy + 7.4); c.line_to(x + w, yy + 7.4); stroke(c, shade(base, 0.4), 1.4)
        c.move_to(x, yy + 1.4); c.line_to(x + w, yy + 1.4); stroke(c, shade(base, 1.25), 0.8, 0.5)
    c.restore()


def adobe(c, rnd, x, y, w, h, base):
    c.save(); c.rectangle(x, y, w, h); c.clip()
    c.rectangle(x, y, w, h); fill(c, base)
    for _ in range(int(w * h / 500)):
        ell(c, x + rnd.random() * w, y + rnd.random() * h, 6 + rnd.random() * 14, 3 + rnd.random() * 6)
        fill(c, shade(base, 0.9 + rnd.random() * 0.2), 0.35)
    c.restore()


def tin(c, rnd, x, y, w, h, base):
    c.save(); c.rectangle(x, y, w, h); c.clip()
    c.rectangle(x, y, w, h); fill(c, base)
    i = 0
    xx = x
    while xx < x + w:
        c.move_to(xx, y); c.line_to(xx, y + h); stroke(c, shade(base, 0.72 if i % 2 else 1.18), 1.4, 0.8)
        xx += 5; i += 1
    for _ in range(int(w * h / 1800)):
        ell(c, x + rnd.random() * w, y + rnd.random() * h, 5 + rnd.random() * 12, 3 + rnd.random() * 9)
        fill(c, rgb("8a4a2a"), 0.22)
    c.restore()


def cover(c, rnd, x, y, w, h, col, kind):
    if kind == "shingle": shingles(c, rnd, x, y, w, h, col)
    elif kind == "slate": shingles(c, rnd, x, y, w, h, col, row=10, tile_w=13)
    elif kind == "tile": shingles(c, rnd, x, y, w, h, col, row=7, tile_w=8)
    elif kind == "plank": planks(c, rnd, x, y, w, h, col, size=13, vertical=True, gap=0.9)
    elif kind == "tin": tin(c, rnd, x, y, w, h, col)
    else:
        adobe(c, rnd, x, y, w, h, col)


def texture(c, rnd, x, y, w, h, col, style):
    if style == "brick": bricks(c, rnd, x, y, w, h, col)
    elif style == "stone": stones(c, rnd, x, y, w, h, col)
    elif style == "log": logs(c, rnd, x, y, w, h, col)
    elif style == "adobe": adobe(c, rnd, x, y, w, h, col)
    elif style == "boards": planks(c, rnd, x, y, w, h, col, size=10, vertical=True)
    elif style == "clap": planks(c, rnd, x, y, w, h, col, size=6, gap=0.3)
    else:
        planks(c, rnd, x, y, w, h, col, size=8)


def roof_ew(f, col, kind="shingle", over=0, ridge=0.45):
    """A roof whose ridge runs east to west: the far slope in shade, the near one lit."""
    c, col = f.c, rgb(col)
    x, w, y, d = f.x0 - over, f.bw + 2 * over, f.yr - (4 if over else 0), f.depth + (10 if over else 0)
    cover(c, f.rnd, x, y, w, d, col, kind)
    ry = y + d * ridge
    vgrad(c, x, y, w, d * ridge, 0.32, 0.04)
    vgrad(c, x, ry, w, d * (1 - ridge), 0.0, 0.24)
    c.rectangle(x, ry - 2, w, 4); fill(c, shade(col, 1.3))
    c.rectangle(x, y, w, d); stroke(c, shade(col, 0.35), 2)
    return ry


def roof_ns(f, col, kind="shingle", over=4):
    """A roof whose ridge runs north to south: its west slope lit, its east slope in shade."""
    c, col = f.c, rgb(col)
    x, w, y, d = f.x0 - over, f.bw + 2 * over, f.yr, f.depth + 4
    cover(c, f.rnd, x, y, w, d, col, kind)
    c.rectangle(x, y, w / 2, d); fill(c, (1, 1, 1), 0.07)
    c.rectangle(x + w / 2, y, w / 2, d); fill(c, (0, 0, 0), 0.26)
    c.rectangle(x + w / 2 - 2, y, 4, d); fill(c, shade(col, 1.35))
    c.rectangle(x, y, w, d); stroke(c, shade(col, 0.35), 2)


def roof_flat(f, col, rim="e2c9a0"):
    c, col = f.c, rgb(col)
    adobe(c, f.rnd, f.x0, f.yr, f.bw, f.depth, col)
    vgrad(c, f.x0, f.yr, f.bw, f.depth, 0.22, 0.0)
    c.rectangle(f.x0 + 3, f.yr + 3, f.bw - 6, f.depth - 3); stroke(c, rgb(rim), 6)
    c.rectangle(f.x0, f.yr, f.bw, f.depth); stroke(c, shade(col, 0.4), 2)


def wall(f, col, style="wood", x=None, w=None, y=None, h=None):
    c, col = f.c, rgb(col)
    x = f.x0 if x is None else x
    w = f.bw if w is None else w
    y = f.yw if y is None else y
    h = f.yg - y if h is None else h
    texture(c, f.rnd, x, y, w, h, col, style)
    vgrad(c, x, y, w, h, 0.0, 0.18)
    vgrad(c, x, y, w, min(h, 16), 0.34, 0.0)          # the shade of the eaves
    c.rectangle(x, y, w, h); stroke(c, shade(col, 0.35), 2)


def gable(f, col, style, peak, trim=None):
    """A front wall that rises to a point under a north-south roof."""
    c, col = f.c, rgb(col)
    pts = [(f.x0, f.yg), (f.x1, f.yg), (f.x1, f.yw), (f.cx, f.yw - peak), (f.x0, f.yw)]
    c.save(); poly(c, pts); c.clip()
    texture(c, f.rnd, f.x0, f.yw - peak, f.bw, f.wall_h + peak, col, style)
    vgrad(c, f.x0, f.yw - peak, f.bw, f.wall_h + peak, 0.0, 0.18)
    c.restore()
    poly(c, pts); stroke(c, shade(col, 0.35), 2)
    if trim:
        c.move_to(f.x0 - 4, f.yw + 2); c.line_to(f.cx, f.yw - peak - 3); c.line_to(f.x1 + 4, f.yw + 2)
        stroke(c, rgb(trim), 5)
        c.move_to(f.x0 - 4, f.yw + 4); c.line_to(f.cx, f.yw - peak - 1); c.line_to(f.x1 + 4, f.yw + 4)
        stroke(c, shade(rgb(trim), 0.5), 1)


def sign(c, text, cx, cy, w, h, bg=CREAM, fg=INK):
    x, y = cx - w / 2, cy - h / 2
    c.rectangle(x + 2, y + 3, w, h); fill(c, (0, 0, 0), 0.35)
    c.rectangle(x, y, w, h); fill_stroke(c, rgb(bg), rgb(fg), 1.8)
    c.rectangle(x + 2.5, y + 2.5, w - 5, h - 5); stroke(c, rgb(fg), 0.7)
    text_center(c, text, cx, cy, h * 0.62, rgb(fg), max_w=w - 10)


def stack(c, rnd, x, y_base, w, h, col="8a4a38", brick=True):
    """A chimney standing up from y_base."""
    col = rgb(col)
    if brick:
        bricks(c, rnd, x, y_base - h, w, h, col, row=6, bw=11)
    else:
        c.rectangle(x, y_base - h, w, h); fill(c, col)
        for yy in range(int(y_base - h + 18), int(y_base), 26):
            c.rectangle(x - 1, yy, w + 2, 3); fill(c, shade(col, 0.5))
    c.rectangle(x + w * 0.55, y_base - h, w * 0.45, h); fill(c, (0, 0, 0), 0.28)
    c.rectangle(x, y_base - h, w, h); stroke(c, shade(col, 0.35), 1.5)
    c.rectangle(x - 3, y_base - h - 5, w + 6, 7); fill_stroke(c, shade(col, 0.8), shade(col, 0.3), 1.2)
    c.rectangle(x + 3, y_base - h - 4, w - 6, 3); fill(c, rgb("120d0b"))
    M.mark_stack(c, x + w / 2, y_base - h - 5)


def glow(c, x, y, w, h, hot="ffd27a", cool="c2410c"):
    g = cairo.RadialGradient(x + w / 2, y + h * 0.7, 2, x + w / 2, y + h * 0.6, max(w, h) * 0.7)
    g.add_color_stop_rgb(0, *rgb(hot)); g.add_color_stop_rgb(1, *rgb(cool))
    x1, y1, x2, y2 = c.fill_extents()
    M.mark_lit(c, x1, y1, x2 - x1, y2 - y1)
    c.set_source(g); c.fill()


def boardwalk(f, x=None, w=None, y=None, h=9):
    x = f.x0 - 8 if x is None else x
    w = f.bw + 16 if w is None else w
    y = f.yg - 3 if y is None else y
    planks(f.c, f.rnd, x, y, w, h, rgb("9c7b52"), size=10, vertical=True)
    f.c.rectangle(x, y, w, h); stroke(f.c, rgb("4a3521"), 1.2)


def sack(c, x, y, w=20, h=13):
    ell(c, x + w / 2, y + h / 2, w / 2, h / 2); fill_stroke(c, rgb("cdbb8e"), rgb("6b5a38"), 1)
    c.move_to(x + 3, y + h / 2); c.line_to(x + w - 3, y + h / 2); stroke(c, rgb("8f7d52"), 0.8)


# ---------------------------------------------------------------------------- common buildings

def false_front(key, title, tw, td, text, wall_col, trim, roof, seed, **kw):
    kw.setdefault("wall_h", 74)
    kw.setdefault("parapet", 30)
    s = M.false_front(key, tw, td, text, wall_col, trim, roof, seed, **kw)
    SIZES[key], TITLES[key] = (tw, td), title
    return s


def two_storey(key, title, tw, td, text, wall_col, trim, roof, seed, style="wood", sign_bg=CREAM, sign_fg=INK):
    """Two floors behind a false front, with a balcony over the boardwalk."""
    f = Frame(key, title, tw, td, 126, seed)
    c, rnd, parapet = f.c, f.rnd, 30
    ry = roof_ew(f, roof)
    c.rectangle(f.x0 + f.bw * 0.2, ry - 30, 16, 22); fill(c, rgb("7b4a3a"))
    c.rectangle(f.x0 + f.bw * 0.2 - 2, ry - 32, 20, 5); fill(c, rgb("4f2f25"))
    M.mark_stack(c, f.x0 + f.bw * 0.2 + 8, ry - 32)
    top = f.yw - parapet
    wall(f, wall_col, style, y=top)
    t = rgb(trim)
    c.rectangle(f.x0 - 5, top - 6, f.bw + 10, 9); fill_stroke(c, t, shade(t, 0.45), 1.2)
    for x in (f.x0, f.x1 - 7):
        c.rectangle(x, top + 6, 7, f.yg - top - 6); fill_stroke(c, t, shade(t, 0.5), 1)
    sign(c, text, f.cx, top + 9 + parapet * 0.37, f.bw * 0.8, parapet * 0.74, sign_bg, sign_fg)
    # upper floor: windows, and a door on to the balcony
    by = f.yg - 66                                    # the balcony floor
    n = tw
    for i in range(n):
        x = f.x0 + 14 + (f.bw - 28 - 24) * i / (n - 1)
        if n % 2 == 1 and i == n // 2:
            door(c, x - 1, by - 42, 26, 42, rgb("5b3a1e"))
        else:
            window(c, x, by - 38, 24, 28)
    # ground floor
    dw, dh = 28, 44
    door(c, f.cx - dw / 2, f.yg - dh, dw, dh, rgb("5b3a1e"))
    for i in range(n - 1):
        x = f.x0 + 16 + (f.bw - 32 - 26) * i / (n - 2)
        if abs(x + 13 - f.cx) > 30:
            window(c, x, f.yg - 50, 26, 30)
    # the balcony: floor, rail and posts
    vgrad(c, f.x0, by + 5, f.bw, 14, 0.4, 0.0)
    c.rectangle(f.x0 - 7, by, f.bw + 14, 5); fill_stroke(c, t, shade(t, 0.45), 1)
    for i in range(int(f.bw / 7) + 2):
        c.rectangle(f.x0 - 6 + i * 7, by - 14, 2, 14); fill(c, shade(t, 0.9))
    c.rectangle(f.x0 - 7, by - 16, f.bw + 14, 3); fill_stroke(c, t, shade(t, 0.45), 0.8)
    for i in range(tw + 1):
        c.rectangle(f.x0 - 4 + i * (f.bw + 4) / tw, by + 5, 4, f.yg - by - 5); fill_stroke(c, t, shade(t, 0.45), 0.8)
    boardwalk(f)
    return f.done()


def church():
    f = Frame("church", "Church", 3, 4, 62, 21)
    c = f.c
    roof_ns(f, "50535c", "slate")
    gable(f, "e9e4d6", "clap", 42)
    cx = f.cx
    # the tower over the door, its belfry and spire
    tw_, t0, t1 = 44, f.yw - 30, f.yw - 100
    texture(c, f.rnd, cx - tw_ / 2, t1, tw_, t0 - t1 + 40, rgb("e9e4d6"), "clap")
    c.rectangle(cx + 4, t1, tw_ / 2 - 4, t0 - t1 + 40); fill(c, (0, 0, 0), 0.10)
    c.rectangle(cx - tw_ / 2, t1, tw_, t0 - t1 + 40); stroke(c, rgb("77736a"), 1.5)
    arch(c, cx - 9, t1 + 14, 18, 30); fill(c, rgb("2a2622"))
    for i in range(5):
        c.rectangle(cx - 8, t1 + 22 + i * 5, 16, 2); fill(c, rgb("8f8a7c"))
    c.arc(cx, t1 + 30, 5, 0, 7); fill(c, rgb("c9a23f"))
    c.rectangle(cx - tw_ / 2 - 4, t1 - 5, tw_ + 8, 7); fill_stroke(c, rgb("f4f0e4"), rgb("77736a"), 1)
    spire = rgb("50535c")
    poly(c, [(cx - tw_ / 2 - 2, t1 - 5), (cx, t1 - 66), (cx, t1 - 5)]); fill(c, shade(spire, 1.25))
    poly(c, [(cx + tw_ / 2 + 2, t1 - 5), (cx, t1 - 66), (cx, t1 - 5)]); fill(c, shade(spire, 0.75))
    poly(c, [(cx - tw_ / 2 - 2, t1 - 5), (cx, t1 - 66), (cx + tw_ / 2 + 2, t1 - 5)]); stroke(c, shade(spire, 0.35), 1.5)
    c.move_to(cx, t1 - 64); c.line_to(cx, t1 - 86); c.move_to(cx - 7, t1 - 78); c.line_to(cx + 7, t1 - 78); stroke(c, rgb("d9c36a"), 3)
    # doors, windows, steps
    arch(c, cx - 18, f.yg - 50, 36, 50); fill_stroke(c, rgb("5b3a1e"), rgb("2e1d10"), 2)
    c.move_to(cx, f.yg - 50); c.line_to(cx, f.yg); stroke(c, rgb("2e1d10"), 1.4)
    for side in (-1, 1):
        x = cx + side * 58 - 9
        arch(c, x, f.yg - 48, 18, 36); fill_stroke(c, rgb("5f86a0"), rgb("f4f0e4"), 2.5)
        c.move_to(x + 9, f.yg - 48); c.line_to(x + 9, f.yg - 12); stroke(c, rgb("f4f0e4"), 1.2)
    c.rectangle(cx - 26, f.yg - 4, 52, 5); fill_stroke(c, rgb("b9b3a4"), rgb("6f6a5e"), 1)
    c.rectangle(cx - 32, f.yg + 1, 64, 5); fill_stroke(c, rgb("a9a394"), rgb("6f6a5e"), 1)
    return f.done()


def stable():
    f = Frame("stable", "Livery stable", 4, 3, 66, 22)
    c, cx = f.c, f.cx
    roof_ns(f, "6a5038", "plank")
    gable(f, "8a3b2a", "boards", 48, trim="e9e0cc")
    # the hay door and its hoist
    c.rectangle(cx - 15, f.yw - 28, 30, 26); fill_stroke(c, rgb("2a1a10"), rgb("e9e0cc"), 2.5)
    c.rectangle(cx - 11, f.yw - 12, 22, 9); fill(c, rgb("d9b85a"))
    c.rectangle(cx - 2, f.yw - 44, 4, 14); fill(c, rgb("3a2a1c"))
    # the great doors, one leaf open
    dw, dh = 84, 58
    c.rectangle(cx - dw / 2, f.yg - dh, dw, dh); fill(c, rgb("1d130c"))
    for x in (cx - dw / 2, cx + 6):
        lw = dw / 2 - 6
        c.rectangle(x, f.yg - dh, lw, dh); fill_stroke(c, rgb("7a3222"), rgb("e9e0cc"), 2.5)
        c.move_to(x, f.yg - dh); c.line_to(x + lw, f.yg); c.move_to(x + lw, f.yg - dh); c.line_to(x, f.yg); stroke(c, rgb("e9e0cc"), 2.2)
    sign(c, "LIVERY", cx, f.yw + 2, 78, 17)
    for x in (f.x0 + 14, f.x1 - 38):
        window(c, x, f.yg - 44, 24, 22, lit=False)
    # hay and a trough out front
    for i, (x, y) in enumerate(((f.x1 - 40, f.yg - 14), (f.x1 - 22, f.yg - 14), (f.x1 - 31, f.yg - 27))):
        c.rectangle(x, y, 20, 13); fill_stroke(c, shade(rgb("d9b85a"), 1 - i * 0.05), rgb("7a6428"), 1)
        c.move_to(x + 6, y); c.line_to(x + 6, y + 13); c.move_to(x + 14, y); c.line_to(x + 14, y + 13); stroke(c, rgb("8a6f2f"), 0.8)
    c.rectangle(f.x0 + 8, f.yg - 12, 44, 12); fill_stroke(c, rgb("6a4a2c"), rgb("2f1f10"), 1.2)
    c.rectangle(f.x0 + 11, f.yg - 11, 38, 4); fill(c, rgb("5f86a0"))
    return f.done()


def sheriff():
    f = Frame("sheriff", "Sheriff's office", 3, 2, 62, 23)
    c = f.c
    roof_ew(f, "4d4a50", "slate")
    wall(f, "8d8578", "stone")
    sign(c, "SHERIFF", f.cx, f.yw + 4, 96, 20, "2c3a2a", "e9cf7a")
    door(c, f.cx - 13, f.yg - 44, 26, 44, rgb("3a2c20"))
    x = f.x0 + 16
    c.rectangle(x - 2, f.yg - 46, 34, 30); fill(c, rgb("3a2616"))
    c.rectangle(x, f.yg - 44, 30, 26); fill(c, rgb("14110f"))
    for i in range(1, 6):
        c.move_to(x + i * 5, f.yg - 44); c.line_to(x + i * 5, f.yg - 18); stroke(c, rgb("8a8d92"), 1.8)
    window(c, f.x1 - 44, f.yg - 46, 26, 28)
    # a tin star
    sx, sy = f.x1 - 24, f.yw + 4
    pts = []
    for i in range(10):
        r = 9 if i % 2 == 0 else 4
        a = -math.pi / 2 + i * math.pi / 5
        pts.append((sx + math.cos(a) * r, sy + math.sin(a) * r))
    poly(c, pts); fill_stroke(c, rgb("e3c15a"), rgb("6b5418"), 1)
    # the hitching rail
    c.rectangle(f.x0 + 6, f.yg - 2, 60, 3); fill(c, rgb("5a3d22"))
    for x in (f.x0 + 8, f.x0 + 62):
        c.rectangle(x, f.yg - 2, 3, 11); fill(c, rgb("4a3118"))
    return f.done()


def station_house():
    f = Frame("station-house", "Railroad depot", 5, 2, 56, 24, yard=20)
    c = f.c
    ry = roof_ew(f, "5f3f30", "shingle", over=11)
    c.rectangle(f.x0 + 40, ry - 28, 16, 22); fill(c, rgb("7b4a3a"))
    c.rectangle(f.x0 + 38, ry - 30, 20, 5); fill(c, rgb("4f2f25"))
    M.mark_stack(c, f.x0 + 48, ry - 30)
    wall(f, "c9a24a", "clap")
    wall(f, "7a4a2a", "boards", y=f.yg - 20)
    trim = rgb("5a3418")
    c.rectangle(f.x0, f.yg - 22, f.bw, 3); fill(c, trim)
    # the agent's bay, doors and windows
    bx = f.cx - 34
    c.rectangle(bx, f.yw + 6, 68, f.wall_h - 6); fill_stroke(c, rgb("d4b05a"), trim, 2)
    for i in range(3):
        window(c, bx + 6 + i * 20, f.yg - 44, 16, 24)
    for x in (f.x0 + 20, f.x1 - 46):
        door(c, x, f.yg - 44, 26, 44, rgb("5a3418"))
    for x in (f.x0 + 64, f.x1 - 90):
        window(c, x, f.yg - 46, 26, 26)
    sign(c, "DEPOT", f.cx, f.yw - 2, 84, 20, "f2ead2", "2a2018")
    # the platform, a bench and somebody's luggage
    planks(c, f.rnd, f.x0 - 10, f.yg - 2, f.bw + 20, f.yard + 4, rgb("9c7b52"), size=11, vertical=True)
    c.rectangle(f.x0 - 10, f.yg - 2, f.bw + 20, f.yard + 4); stroke(c, rgb("4a3521"), 1.5)
    c.rectangle(f.x0 + 62, f.yg - 2, 40, 4); fill_stroke(c, rgb("6a4a2c"), rgb("2f1f10"), 1)
    for x in (f.x0 + 64, f.x0 + 98):
        c.rectangle(x, f.yg + 2, 3, 7); fill(c, rgb("2f1f10"))
    crate(c, f.rnd, f.x1 - 78, f.yg - 6, 26, 18, rgb("8a5a3a"))
    crate(c, f.rnd, f.x1 - 50, f.yg - 1, 20, 13, rgb("5f6f4a"))
    barrel(c, f.x1 - 28, f.yg - 10, 16, 22, rgb("8a5a30"))
    return f.done(shadow=(f.x0, f.x1, f.yg, f.depth, f.wall_h))


def tent():
    f = Frame("tent", "Tent", 2, 2, 24, 25, yard=44)
    c, cx = f.c, f.cx
    # a ring of stones, the ashes of a fire and a stool
    fy = f.yd - 16
    for i in range(8):
        a = i * math.pi / 4
        ell(c, f.x1 - 30 + math.cos(a) * 11, fy + math.sin(a) * 6, 3.5, 2.5); fill_stroke(c, rgb("8d8578"), rgb("4a463e"), 0.8)
    ell(c, f.x1 - 30, fy, 7, 4); fill(c, rgb("2a2622"))
    c.move_to(f.x1 - 36, fy + 1); c.line_to(f.x1 - 24, fy - 2); stroke(c, rgb("5a3d22"), 2.5)
    c.arc(f.x1 - 30, fy - 1, 2.5, 0, 7); fill(c, rgb("e0702a"))
    c.rectangle(f.x0 + 16, fy - 6, 14, 4); fill_stroke(c, rgb("7a5a38"), rgb("2f1f10"), 0.8)
    c.rectangle(f.x0 + 18, fy - 2, 2, 7); fill(c, rgb("2f1f10")); c.rectangle(f.x0 + 26, fy - 2, 2, 7); fill(c, rgb("2f1f10"))
    canvas = rgb("d9cfb2")
    x, w, y, d = f.x0 + 6, f.bw - 12, f.yr + 4, f.depth
    c.rectangle(x, y, w, d); fill(c, canvas)
    c.rectangle(x, y, w / 2, d); fill(c, (1, 1, 1), 0.12)
    c.rectangle(x + w / 2, y, w / 2, d); fill(c, (0, 0, 0), 0.22)
    for i in range(1, 4):
        c.move_to(x + 4, y + d * i / 4); c.line_to(x + w - 4, y + d * i / 4); stroke(c, shade(canvas, 0.8), 0.8, 0.5)
    c.rectangle(cx - 1.5, y, 3, d); fill(c, shade(canvas, 1.12))
    c.rectangle(x, y, w, d); stroke(c, shade(canvas, 0.45), 1.5)
    pts = [(x, f.yg), (x + w, f.yg), (x + w, f.yw + 4), (cx, f.yw - 22), (x, f.yw + 4)]
    poly(c, pts); fill_stroke(c, shade(canvas, 0.92), shade(canvas, 0.45), 1.5)
    poly(c, [(cx - 15, f.yg), (cx + 15, f.yg), (cx, f.yw - 12)]); fill(c, rgb("2a2118"))
    poly(c, [(cx - 15, f.yg), (cx - 5, f.yg - 26), (cx, f.yw - 12)]); fill_stroke(c, canvas, shade(canvas, 0.5), 1)
    poly(c, [(cx + 15, f.yg), (cx + 5, f.yg - 26), (cx, f.yw - 12)]); fill_stroke(c, shade(canvas, 0.85), shade(canvas, 0.5), 1)
    c.rectangle(cx - 1.5, f.yw - 30, 3, 10); fill(c, rgb("5a3d22"))
    for sx, ex in ((x, f.x0 - 8), (x + w, f.x1 + 8)):
        c.move_to(sx, f.yw + 4); c.line_to(ex, f.yg + 4); stroke(c, rgb("8a7a5a"), 1)
        c.rectangle(ex - 1.5, f.yg, 3, 7); fill(c, rgb("5a3d22"))
    return f.done(shadow=(x, x + w, f.yg, f.depth, 30))


def shack():
    f = Frame("shack", "Shack", 2, 2, 42, 26)
    c = f.c
    ry = roof_ew(f, "7a5a48", "tin", over=3)
    c.rectangle(f.x1 - 34, ry - 30, 8, 30); fill_stroke(c, rgb("3a3839"), rgb("131212"), 1)
    M.mark_stack(c, f.x1 - 30, ry - 30)
    c.rectangle(f.x1 - 36, ry - 33, 12, 4); fill(c, rgb("242222"))
    wall(f, "7d6a55", "boards")
    door(c, f.x0 + 18, f.yg - 34, 20, 34, rgb("5a4634"))
    window(c, f.x1 - 40, f.yg - 32, 20, 18)
    c.rectangle(f.x0 + 50, f.yw + 8, 22, 12); fill_stroke(c, rgb("9a8468"), rgb("3a2c20"), 1)
    return f.done()


def adobe_house():
    f = Frame("adobe", "Adobe house", 3, 2, 58, 27)
    c = f.c
    roof_flat(f, "b08a5e")
    c.move_to(f.x0 + 30, f.yr + 14); c.line_to(f.x0 + 30, f.yr + 60); c.move_to(f.x0 + 42, f.yr + 14); c.line_to(f.x0 + 42, f.yr + 60)
    stroke(c, rgb("6a4a2c"), 2.5)
    for i in range(5):
        c.move_to(f.x0 + 30, f.yr + 20 + i * 9); c.line_to(f.x0 + 42, f.yr + 20 + i * 9); stroke(c, rgb("6a4a2c"), 2)
    wall(f, "c99a66", "adobe")
    for i in range(int(f.bw / 22)):
        x = f.x0 + 14 + i * 22
        c.arc(x, f.yw + 12, 3.5, 0, 7); fill_stroke(c, rgb("6a4a2c"), rgb("2f1f10"), 0.8)
        c.rectangle(x - 3, f.yw + 16, 6, 5); fill(c, (0, 0, 0), 0.25)
    door(c, f.cx - 12, f.yg - 40, 24, 40, rgb("3f6f8f"))
    for x in (f.x0 + 18, f.x1 - 40):
        c.rectangle(x - 3, f.yg - 41, 28, 26); fill(c, rgb("a87c4e"))
        c.rectangle(x, f.yg - 38, 22, 20); fill_stroke(c, rgb("2a2622"), rgb("3f6f8f"), 2)
    for i in range(6):                                # a string of chillies by the door
        c.arc(f.cx + 20, f.yg - 36 + i * 4, 3, 0, 7); fill(c, rgb("b3261e"))
    for x, r in ((f.x1 - 14, 8), (f.x0 + 8, 6)):
        ell(c, x, f.yg - r, r, r * 1.1); fill_stroke(c, rgb("a5553a"), rgb("4f2418"), 1)
    return f.done()


def mission():
    f = Frame("mission", "Mission church", 4, 4, 74, 28)
    c, cx = f.c, f.cx
    roof_ns(f, "a5553a", "tile")
    white = rgb("eadfc6")
    yw = f.yw
    def outline():
        c.move_to(f.x0, f.yg); c.line_to(f.x0, yw + 6)
        c.curve_to(f.x0 + 30, yw + 6, cx - 60, yw - 30, cx - 34, yw - 36)
        c.line_to(cx - 34, yw - 62)
        c.arc(cx, yw - 62, 34, math.pi, 2 * math.pi)
        c.line_to(cx + 34, yw - 36)
        c.curve_to(cx + 60, yw - 30, f.x1 - 30, yw + 6, f.x1, yw + 6)
        c.line_to(f.x1, f.yg); c.close_path()
    c.save(); outline(); c.clip()
    adobe(c, f.rnd, f.x0, yw - 100, f.bw, f.wall_h + 100, white)
    vgrad(c, f.x0, yw - 100, f.bw, f.wall_h + 100, 0.0, 0.16)
    c.restore()
    outline(); stroke(c, rgb("8a7a5a"), 2)
    arch(c, cx - 11, yw - 80, 22, 34); fill_stroke(c, rgb("2a2622"), rgb("b8a888"), 2)
    poly(c, [(cx - 7, yw - 52), (cx + 7, yw - 52), (cx + 4, yw - 66), (cx - 4, yw - 66)]); fill_stroke(c, rgb("c9a23f"), rgb("6b5418"), 1)
    c.move_to(cx, yw - 96); c.line_to(cx, yw - 120); c.move_to(cx - 8, yw - 111); c.line_to(cx + 8, yw - 111); stroke(c, rgb("5a3d22"), 3.5)
    arch(c, cx - 22, f.yg - 60, 44, 60); fill_stroke(c, rgb("5b3a1e"), rgb("2e1d10"), 2.5)
    c.move_to(cx, f.yg - 60); c.line_to(cx, f.yg); stroke(c, rgb("2e1d10"), 1.5)
    c.arc(cx, yw - 14, 9, 0, 7); fill_stroke(c, rgb("5f86a0"), rgb("b8a888"), 2.5)
    for side in (-1, 1):
        x = cx + side * 84
        arch(c, x - 8, f.yg - 46, 16, 28); fill_stroke(c, rgb("2a2622"), rgb("b8a888"), 2)
        poly(c, [(x + side * 22 - 9, f.yg), (x + side * 22 + 9, f.yg), (x + side * 22 + 5, f.yg - 44), (x + side * 22 - 5, f.yg - 44)])
        fill_stroke(c, shade(white, 0.93), rgb("8a7a5a"), 1.2)
    return f.done()


def town_pump():
    f = Frame("town-pump", "Town pump", 2, 2, 0, 29, top=34)
    c, y = f.c, f.yd - 30
    planks(c, f.rnd, f.x0 + 6, y - 22, f.bw - 12, 40, rgb("9c7b52"), size=10, vertical=True)
    c.rectangle(f.x0 + 6, y - 22, f.bw - 12, 40); stroke(c, rgb("4a3521"), 1.2)
    # the trough
    poly(c, [(f.x0 + 12, y - 8), (f.x0 + 70, y - 8), (f.x0 + 74, y - 16), (f.x0 + 16, y - 16)]); fill_stroke(c, rgb("5f86a0"), rgb("2f1f10"), 1)
    c.rectangle(f.x0 + 12, y - 8, 58, 16); fill_stroke(c, rgb("6a4a2c"), rgb("2f1f10"), 1.2)
    for i in (1, 2):
        c.move_to(f.x0 + 12 + i * 19, y - 8); c.line_to(f.x0 + 12 + i * 19, y + 8); stroke(c, rgb("3b3b3f"), 1.6)
    # the pump
    px = f.x1 - 28
    iron = rgb("2f4a3a")
    c.rectangle(px - 5, y - 52, 10, 56); fill_stroke(c, iron, shade(iron, 0.4), 1.2)
    c.rectangle(px - 7, y - 56, 14, 6); fill_stroke(c, shade(iron, 1.2), shade(iron, 0.4), 1)
    poly(c, [(px - 5, y - 40), (px - 22, y - 36), (px - 22, y - 31), (px - 5, y - 33)]); fill_stroke(c, iron, shade(iron, 0.4), 1)
    c.move_to(px + 2, y - 54); c.curve_to(px + 16, y - 66, px + 24, y - 50, px + 22, y - 26); stroke(c, shade(iron, 0.7), 3.5)
    c.rectangle(px - 9, y + 2, 18, 5); fill_stroke(c, rgb("8d8578"), rgb("4a463e"), 1)
    return f.done(shadow=(f.x0 + 10, f.x1 - 14, y + 8, 24, 22))


def windmill():
    f = Frame("windmill", "Windmill", 2, 2, 0, 30, top=150)
    c, cx = f.c, f.cx
    base, topy = f.yd - 22, f.yd - 196
    wood = rgb("7a5a38")
    # the far legs first, then the near ones, with their bracing
    for dx, col, wdt in ((22, shade(wood, 0.7), 3), (38, wood, 4.5)):
        for side in (-1, 1):
            c.move_to(cx + side * dx, base - (10 if dx == 22 else 0)); c.line_to(cx + side * 5, topy); stroke(c, col, wdt)
    for i in range(4):
        t0, t1 = i / 4, (i + 1) / 4
        y0, y1 = base + (topy - base) * t0, base + (topy - base) * t1
        w0, w1 = 38 - 33 * t0, 38 - 33 * t1
        c.move_to(cx - w0, y0); c.line_to(cx + w1, y1); c.move_to(cx + w0, y0); c.line_to(cx - w1, y1); stroke(c, shade(wood, 0.85), 2)
        c.move_to(cx - w1, y1); c.line_to(cx + w1, y1); stroke(c, wood, 3)
    c.rectangle(cx - 12, topy - 2, 24, 5); fill_stroke(c, wood, shade(wood, 0.4), 1)
    c.move_to(cx, topy); c.line_to(cx, base - 6); stroke(c, rgb("3b3b3f"), 1.5)
    # the tail and the wheel
    hx, hy, r = cx, topy - 26, 38
    poly(c, [(hx + 30, hy - 2), (hx + 62, hy - 18), (hx + 62, hy + 14), (hx + 30, hy + 3)]); fill_stroke(c, rgb("8a3b2a"), rgb("3d1c14"), 1.2)
    c.move_to(hx, hy); c.line_to(hx + 34, hy); stroke(c, rgb("3b3b3f"), 3)
    for i in range(18):
        a = i * 2 * math.pi / 18
        poly(c, [(hx + math.cos(a) * 9, hy + math.sin(a) * 9), (hx + math.cos(a - 0.07) * r, hy + math.sin(a - 0.07) * r),
                 (hx + math.cos(a + 0.20) * r, hy + math.sin(a + 0.20) * r)])
        fill_stroke(c, rgb("d8dadc") if i % 2 else rgb("b9bcc0"), rgb("55585c"), 0.7)
    c.arc(hx, hy, r, 0, 7); stroke(c, rgb("6f7378"), 1.5)
    c.arc(hx, hy, r * 0.55, 0, 7); stroke(c, rgb("6f7378"), 1.2)
    c.arc(hx, hy, 6, 0, 7); fill_stroke(c, rgb("8a3b2a"), rgb("3d1c14"), 1)
    # a stock tank at its foot
    ell(c, cx + 20, base + 2, 24, 9); fill_stroke(c, rgb("6a4a2c"), rgb("2f1f10"), 1.2)
    ell(c, cx + 20, base + 1, 20, 6.5); fill(c, rgb("5f86a0"))
    return f.done(shadow=(cx - 14, cx + 14, base + 6, 22, 120))


def wagon():
    f = Frame("wagon", "Wagon", 3, 2, 0, 31, top=24)
    c, y = f.c, f.yd - 14
    red, box, canvas = rgb("9a2f22"), rgb("3f5f6a"), rgb("e4dcc4")
    def wheel(wx, r):
        c.arc(wx, y - r, r, 0, 7); stroke(c, rgb("2f1f10"), 5)
        c.arc(wx, y - r, r, 0, 7); stroke(c, red, 3)
        for i in range(8):
            a = i * math.pi / 4
            c.move_to(wx, y - r); c.line_to(wx + math.cos(a) * r, y - r + math.sin(a) * r); stroke(c, red, 1.8)
        c.arc(wx, y - r, 4, 0, 7); fill_stroke(c, rgb("5a3d22"), rgb("2f1f10"), 1)
    bx0, bx1 = f.x0 + 20, f.x0 + 146
    c.move_to(bx1, y - 30); c.line_to(f.x1 + 6, y - 20); stroke(c, rgb("5a3d22"), 3.5)          # the tongue
    # the cover over its hoops
    c.move_to(bx0 - 4, y - 50); c.curve_to(bx0 - 8, y - 108, bx1 + 8, y - 108, bx1 + 4, y - 50); c.close_path()
    fill_stroke(c, canvas, shade(canvas, 0.5), 1.5)
    for i in range(1, 5):
        x = bx0 + (bx1 - bx0) * i / 5
        c.move_to(x, y - 50); c.curve_to(x - 2, y - 92, x - 2, y - 92, x, y - 93 + abs(i - 2.5) * 5); stroke(c, shade(canvas, 0.72), 1.2)
    c.move_to(bx0 - 4, y - 50); c.curve_to(bx0 - 8, y - 108, bx0 + 30, y - 100, bx0 + 34, y - 92)
    c.curve_to(bx0 + 20, y - 80, bx0 + 14, y - 64, bx0 + 14, y - 50); c.close_path(); fill(c, (0, 0, 0), 0.18)
    planks(c, f.rnd, bx0, y - 54, bx1 - bx0, 24, box, size=8)
    c.rectangle(bx0, y - 54, bx1 - bx0, 24); stroke(c, shade(box, 0.4), 1.5)
    c.rectangle(bx0 - 2, y - 32, bx1 - bx0 + 4, 4); fill(c, red)
    wheel(bx0 + 26, 25); wheel(bx1 - 22, 20)
    return f.done(shadow=(bx0, bx1, y, 34, 70))


def crates():
    f = Frame("crates", "Freight", 2, 1, 0, 32, top=40)
    c, y = f.c, f.yd - 8
    crate(c, f.rnd, f.x0 + 6, y - 34, 40, 34, rgb("9c7445"))
    crate(c, f.rnd, f.x0 + 12, y - 62, 26, 22, rgb("7a5a3a"))
    barrel(c, f.x0 + 50, y - 34, 22, 34, rgb("8a5a30"))
    barrel(c, f.x0 + 74, y - 30, 20, 30, rgb("6a4a2c"))
    sack(c, f.x0 + 90, y - 12); sack(c, f.x0 + 84, y - 22, 18, 12)
    return f.done(shadow=(f.x0 + 6, f.x1 - 14, y, 26, 36))


def lumber_stack():
    f = Frame("lumber-stack", "Lumber stack", 3, 2, 0, 33, top=10)
    c, y = f.c, f.yd - 10
    for sx, rows in ((f.x0 + 4, 8), (f.x0 + 84, 6)):
        for r in range(rows):
            yy = y - 7 - r * 7
            c.rectangle(sx, yy, 72, 6); fill_stroke(c, shade(rgb("e2c890"), 1.0 - (r % 3) * 0.05), rgb("7a5d30"), 0.8)
            for k in range(1, 8):
                c.move_to(sx + k * 9, yy); c.line_to(sx + k * 9, yy + 6); stroke(c, rgb("a8854f"), 0.6)
            if r % 3 == 2:
                for k in (8, 34, 60):
                    c.rectangle(sx + k, yy - 1.5, 5, 2); fill(c, rgb("5a3d22"))
    log_pile(c, f.x0 + 30, y - 58, 3, 8, 40, rgb("6a4a2c"))
    return f.done(shadow=(f.x0 + 4, f.x1 - 10, y, 60, 50))


def barrels():
    f = Frame("barrels", "Whiskey barrels", 2, 2, 0, 34, top=14)
    c, y = f.c, f.yd - 14
    wood = rgb("8a5a30")
    r, row, n = 14, 0, 3
    while n > 0:
        for i in range(n):
            bx, by = f.x0 + 14 + (3 - n) * r + i * 2 * r, y - r - row * (2 * r - 4)
            c.arc(bx, by, r, 0, 7); fill_stroke(c, shade(wood, 1.0 - row * 0.05), rgb("2f1f10"), 1.2)
            c.arc(bx, by, r - 3, 0, 7); stroke(c, rgb("3b3b3f"), 1.6)
            c.arc(bx, by, r * 0.45, 0, 7); stroke(c, shade(wood, 0.65), 0.8)
            c.move_to(bx - r + 4, by); c.line_to(bx + r - 4, by); stroke(c, shade(wood, 0.65), 0.8)
            c.arc(bx + 3, by - 4, 2, 0, 7); fill(c, rgb("2f1f10"))
        n -= 1; row += 1
    barrel(c, f.x1 - 22, y - 30, 20, 30, wood)
    return f.done(shadow=(f.x0 + 14, f.x1 - 4, y, 40, 56))


def coal_heap():
    f = Frame("coal-heap", "Coal heap", 2, 2, 0, 35, top=6)
    c, y, cx = f.c, f.yd - 16, f.cx
    c.move_to(f.x0 + 2, y)
    c.curve_to(f.x0 + 10, y - 40, cx - 20, y - 66, cx, y - 64)
    c.curve_to(cx + 24, y - 62, f.x1 - 6, y - 34, f.x1 - 2, y)
    c.curve_to(f.x1 - 20, y + 10, f.x0 + 20, y + 10, f.x0 + 2, y); c.close_path()
    c.save(); c.clip_preserve(); fill(c, rgb("1b1b1e"))
    for _ in range(90):
        x, yy, s = f.x0 + f.rnd.random() * f.bw, y + 8 - f.rnd.random() * 74, 3 + f.rnd.random() * 5
        poly(c, [(x, yy), (x + s, yy - s * 0.5), (x + s * 1.4, yy + s * 0.4), (x + s * 0.5, yy + s)])
        fill(c, rgb("3a3a40") if f.rnd.random() < 0.5 else rgb("0e0e10"), 0.9)
    vgrad(c, f.x0, y - 70, f.bw / 2, 84, 0.0, 0.0)
    c.rectangle(cx, y - 70, f.bw / 2 + 4, 84); fill(c, (0, 0, 0), 0.25)
    c.restore()
    return f.done(shadow=(f.x0 + 20, f.x1 - 10, y + 6, 40, 40))


# ---------------------------------------------------------------------------- one landmark for each kind of town

def lighthouse():
    f = Frame("lighthouse", "Lighthouse", 2, 2, 0, 36, top=178)
    c, cx = f.c, f.cx
    base, top = f.yd - 26, f.yd - 216
    ell(c, cx, base, 40, 13); fill_stroke(c, rgb("8d8578"), rgb("4a463e"), 1.5)
    pts = [(cx - 32, base), (cx + 32, base), (cx + 20, top), (cx - 20, top)]
    c.save(); poly(c, pts); c.clip()
    c.rectangle(cx - 40, top, 80, base - top); fill(c, rgb("ece8dc"))
    for i in (0, 2):
        yb = top + (base - top) * (i + 0.5) / 4.0
        c.rectangle(cx - 40, yb, 80, (base - top) / 4.4); fill(c, rgb("b3261e"))
    g = cairo.LinearGradient(cx - 32, 0, cx + 32, 0)
    g.add_color_stop_rgba(0, 1, 1, 1, 0.10); g.add_color_stop_rgba(0.45, 0, 0, 0, 0.0); g.add_color_stop_rgba(1, 0, 0, 0, 0.42)
    c.rectangle(cx - 40, top, 80, base - top); c.set_source(g); c.fill()
    c.restore()
    poly(c, pts); stroke(c, rgb("4a463e"), 1.8)
    arch(c, cx - 9, base - 30, 18, 30); fill_stroke(c, rgb("3a2616"), rgb("2a1a10"), 1.5)
    for yy in (base - 84, base - 136):
        c.rectangle(cx - 5, yy, 10, 14); fill_stroke(c, rgb("2f4048"), rgb("3a2616"), 1.5)
    # the gallery, the lantern and its cap
    c.rectangle(cx - 30, top - 5, 60, 7); fill_stroke(c, rgb("2e2c2c"), rgb("0e0d0d"), 1)
    for i in range(11):
        c.move_to(cx - 29 + i * 5.8, top - 5); c.line_to(cx - 29 + i * 5.8, top - 17); stroke(c, rgb("2e2c2c"), 1.2)
    c.move_to(cx - 30, top - 17); c.line_to(cx + 30, top - 17); stroke(c, rgb("2e2c2c"), 1.6)
    c.rectangle(cx - 16, top - 36, 32, 31); glow(c, cx - 16, top - 36, 32, 31, "fff3b0", "e0a030")
    for i in range(5):
        c.move_to(cx - 16 + i * 8, top - 36); c.line_to(cx - 16 + i * 8, top - 5); stroke(c, rgb("2e2c2c"), 1.4)
    c.rectangle(cx - 16, top - 36, 32, 31); stroke(c, rgb("2e2c2c"), 1.6)
    c.move_to(cx - 20, top - 36); c.curve_to(cx - 18, top - 56, cx + 18, top - 56, cx + 20, top - 36); c.close_path()
    fill_stroke(c, rgb("7a1f18"), rgb("2a0c0a"), 1.5)
    c.arc(cx, top - 54, 3.5, 0, 7); fill(c, rgb("2e2c2c"))
    return f.done(shadow=(cx - 30, cx + 30, base + 8, 34, 170))


def warehouse():
    f = Frame("warehouse", "Warehouse", 5, 3, 92, 37, yard=18)
    c = f.c
    roof_ew(f, "6d6f73", "tin", over=3)
    wall(f, "8d4a3a", "brick")
    c.rectangle(f.x0 + 30, f.yw + 8, f.bw - 60, 20); fill_stroke(c, rgb("2b2622"), rgb("15110f"), 1.2)
    text_center(c, "WAREHOUSE", f.cx, f.yw + 18, 14, rgb("eadfc6"), max_w=f.bw - 80)
    for i in range(3):
        x = f.x0 + 22 + i * (f.bw - 44 - 56) / 2
        arch(c, x, f.yg - 58, 56, 58); fill_stroke(c, rgb("17110c"), rgb("d8c7a0"), 3)
        if i != 1:
            c.rectangle(x + 3, f.yg - 34, 24, 34); fill_stroke(c, rgb("5a4634"), rgb("2a1f16"), 1.2)
            c.move_to(x + 3, f.yg - 34); c.line_to(x + 27, f.yg); stroke(c, rgb("2a1f16"), 1.2)
        else:
            crate(c, f.rnd, x + 8, f.yg - 22, 24, 20, rgb("9c7445")); crate(c, f.rnd, x + 28, f.yg - 16, 20, 15, rgb("7a5a3a"))
    for x in (f.x0 + 84, f.x1 - 100):
        arch(c, x, f.yw + 34, 16, 24); fill_stroke(c, rgb("2f4048"), rgb("d8c7a0"), 2)
    for x in (f.x0, f.x1 - 9):
        c.rectangle(x, f.yw, 9, f.wall_h); fill_stroke(c, rgb("7a3f32"), rgb("3d1c14"), 1)
    planks(c, f.rnd, f.x0 - 8, f.yg, f.bw + 16, f.yard, rgb("8a6c48"), size=11, vertical=True)
    c.rectangle(f.x0 - 8, f.yg, f.bw + 16, f.yard); stroke(c, rgb("4a3521"), 1.4)
    barrel(c, f.x0 + 4, f.yg - 14, 18, 26, rgb("8a5a30")); barrel(c, f.x0 + 24, f.yg - 10, 16, 22, rgb("6a4a2c"))
    crate(c, f.rnd, f.x1 - 44, f.yg - 12, 30, 22, rgb("9c7445"))
    sack(c, f.x1 - 78, f.yg + 2); sack(c, f.x1 - 70, f.yg - 8)
    return f.done()


def engine_house():
    f = Frame("engine-house", "Engine house", 5, 4, 98, 38, yard=24)
    c = f.c
    ry = roof_ew(f, "4b4a52", "slate")
    c.rectangle(f.x0 + 30, ry - 14, f.bw - 60, 28); fill_stroke(c, rgb("63626b"), rgb("1e1d22"), 1.5)   # the vent along the ridge
    for i in range(12):
        c.rectangle(f.x0 + 36 + i * (f.bw - 80) / 11, ry + 2, 8, 9); fill(c, rgb("24232a"))
    for x in (f.x0 + 78, f.x1 - 96):
        c.rectangle(x, ry - 62, 18, 50); fill_stroke(c, rgb("3a3839"), rgb("131212"), 1.2)
        c.rectangle(x + 10, ry - 62, 8, 50); fill(c, (0, 0, 0), 0.3)
        poly(c, [(x - 6, ry - 62), (x + 24, ry - 62), (x + 18, ry - 72), (x, ry - 72)]); fill_stroke(c, rgb("242222"), rgb("0e0d0d"), 1)
    wall(f, "9a5440", "brick")
    stones(c, f.rnd, f.x0, f.yg - 12, f.bw, 12, rgb("8d8578"), rows=1)
    for i in range(int(f.bw / 12)):                                     # a toothed cornice
        c.rectangle(f.x0 + 3 + i * 12, f.yw + 3, 7, 6); fill(c, rgb("d8c7a0"))
    sign(c, "ENGINE HOUSE", f.cx, f.yw + 20, 130, 18, "2b2622", "eadfc6")
    dw, dh = 96, 66
    for i, x in enumerate((f.x0 + 30, f.x1 - 30 - dw)):
        arch(c, x, f.yg - dh, dw, dh); fill_stroke(c, rgb("120e0b"), rgb("d8c7a0"), 3.5)
        if i == 0:      # shut: two leaves of green boards
            c.save(); arch(c, x + 3, f.yg - dh + 3, dw - 6, dh - 3); c.clip()
            planks(c, f.rnd, x, f.yg - dh, dw, dh, rgb("3f5a44"), size=9, vertical=True)
            c.move_to(x + dw / 2, f.yg - dh); c.line_to(x + dw / 2, f.yg); stroke(c, rgb("1a2a1e"), 2.5)
            for sx in (x + 3, x + dw / 2):
                c.move_to(sx, f.yg - 4); c.line_to(sx + dw / 2 - 3, f.yg - dh + 26); stroke(c, rgb("2a3f30"), 3)
            c.restore()
        else:           # open: an engine looking out
            ex, ey = x + dw / 2, f.yg - 24
            c.save(); arch(c, x + 2, f.yg - dh + 2, dw - 4, dh - 2); c.clip()
            c.rectangle(ex - 7, ey - 36, 14, 12); fill_stroke(c, rgb("2a2a2e"), rgb("0c0c0e"), 1)          # stack
            c.arc(ex, ey, 18, 0, 7); fill_stroke(c, rgb("2e2f34"), rgb("0c0c0e"), 1.5)
            c.arc(ex, ey, 12, 0, 7); stroke(c, rgb("c9a23f"), 2)
            c.arc(ex, ey, 3, 0, 7); fill(c, rgb("c9a23f"))
            c.rectangle(ex - 6, ey - 27, 12, 10); fill_stroke(c, rgb("c9a23f"), rgb("5a4410"), 1)
            c.arc(ex, ey - 22, 3.5, 0, 7); fill(c, rgb("fff3b0"))
            poly(c, [(ex - 24, f.yg), (ex + 24, f.yg), (ex + 13, f.yg - 12), (ex - 13, f.yg - 12)]); fill_stroke(c, rgb("8a2a20"), rgb("2a0c0a"), 1.2)
            for k in range(-2, 3):
                c.move_to(ex + k * 5, f.yg - 12); c.line_to(ex + k * 9, f.yg); stroke(c, rgb("2a0c0a"), 1)
            c.restore()
        # the track out of the door
        for k in range(4):
            c.rectangle(x + 16, f.yg + 2 + k * 6, dw - 32, 3); fill(c, rgb("4a3521"))
        for rx in (x + 28, x + dw - 30):
            c.rectangle(rx, f.yg, 3, f.yard); fill(c, rgb("9a9ca2"))
    return f.done()


def headframe():
    f = Frame("headframe", "Mine head", 3, 3, 0, 39, top=120)
    c, cx = f.c, f.cx - 26
    base, top = f.yd - 50, f.yd - 262
    wood = rgb("7a5a38")
    # the spoil heap behind
    c.move_to(f.x0, base + 6); c.curve_to(f.x0 + 20, base - 50, f.x0 + 70, base - 60, f.x0 + 96, base + 6); c.close_path()
    fill_stroke(c, rgb("7c6e58"), rgb("4a4032"), 1.2)
    # the hoist house, on the right
    hx0, hx1, hy = f.x1 - 78, f.x1, base + 10
    tin(c, f.rnd, hx0 - 3, hy - 96, hx1 - hx0 + 6, 46, rgb("7a5a48"))
    c.rectangle(hx0 - 3, hy - 96, hx1 - hx0 + 6, 46); stroke(c, rgb("2f2018"), 1.5)
    planks(c, f.rnd, hx0, hy - 50, hx1 - hx0, 50, rgb("7d6a55"), size=10, vertical=True)
    c.rectangle(hx0, hy - 50, hx1 - hx0, 50); stroke(c, rgb("2f2018"), 1.5)
    door(c, hx0 + 10, hy - 36, 20, 36, rgb("5a4634")); window(c, hx1 - 32, hy - 36, 20, 18)
    c.rectangle(hx1 - 22, hy - 126, 9, 34); fill_stroke(c, rgb("3a3839"), rgb("131212"), 1)
    # the back stays, then the frame itself
    for dx in (-10, 10):
        c.move_to(cx + dx, top + 8); c.line_to(hx0 + 26 + dx, hy - 50); stroke(c, shade(wood, 0.75), 5)
    for dx in (-20, 20):
        c.move_to(cx + dx, base); c.line_to(cx + dx * 0.6, top); stroke(c, wood, 6)
        c.move_to(cx + dx, base); c.line_to(cx + dx * 0.6, top); stroke(c, shade(wood, 1.3), 1.5, 0.5)
    for i in range(5):
        t0, t1 = i / 5, (i + 1) / 5
        y0, y1 = base + (top - base) * t0, base + (top - base) * t1
        w0, w1 = 20 - 8 * t0, 20 - 8 * t1
        c.move_to(cx - w0, y0); c.line_to(cx + w1, y1); stroke(c, shade(wood, 0.85), 2.5)
        c.move_to(cx - w1, y1); c.line_to(cx + w1, y1); stroke(c, wood, 4)
    # the wheel and the rope
    wy = top - 14
    c.move_to(cx + 18, wy); c.line_to(hx0 + 30, hy - 60); stroke(c, rgb("1e1e20"), 1.6)
    c.move_to(cx - 4, wy + 16); c.line_to(cx - 4, base - 8); stroke(c, rgb("1e1e20"), 1.6)
    c.arc(cx, wy, 20, 0, 7); stroke(c, rgb("2e2f34"), 5)
    for i in range(6):
        a = i * math.pi / 3
        c.move_to(cx, wy); c.line_to(cx + math.cos(a) * 20, wy + math.sin(a) * 20); stroke(c, rgb("2e2f34"), 2)
    c.arc(cx, wy, 4, 0, 7); fill(c, rgb("c9a23f"))
    # the collar of the shaft and an ore car on its rails
    c.rectangle(cx - 26, base - 10, 52, 22); fill_stroke(c, rgb("120e0b"), wood, 5)
    c.rectangle(f.x0 + 2, f.yd - 16, 150, 3); fill(c, rgb("9a9ca2"))
    for k in range(9):
        c.rectangle(f.x0 + 6 + k * 17, f.yd - 14, 4, 8); fill(c, rgb("4a3521"))
    ox = f.x0 + 30
    poly(c, [(ox, f.yd - 42), (ox + 46, f.yd - 42), (ox + 40, f.yd - 20), (ox + 6, f.yd - 20)]); fill_stroke(c, rgb("4a4a50"), rgb("17171a"), 1.5)
    for k in range(6):
        ell(c, ox + 8 + k * 6, f.yd - 44 - (k % 2) * 3, 5, 4); fill_stroke(c, rgb("c9a23f") if k % 3 == 0 else rgb("7c6e58"), rgb("3a3226"), 0.8)
    for wx in (ox + 12, ox + 34):
        c.arc(wx, f.yd - 17, 5, 0, 7); fill_stroke(c, rgb("2e2f34"), rgb("0c0c0e"), 1)
    return f.done(shadow=(cx - 22, cx + 22, base + 12, 30, 150))


def bunkhouse():
    f = Frame("bunkhouse", "Bunkhouse", 5, 2, 48, 40)
    c = f.c
    roof_ew(f, "6e4a32", "shingle", over=4)
    wall(f, "8a6038", "log")
    # a stone chimney up the end wall
    stones(c, f.rnd, f.x0 + 6, f.yw - 44, 26, f.wall_h + 44, rgb("8d8578"))
    c.rectangle(f.x0 + 6, f.yw - 44, 26, f.wall_h + 44); stroke(c, rgb("4a463e"), 1.5)
    c.rectangle(f.x0 + 3, f.yw - 48, 32, 6); fill_stroke(c, rgb("6f6a5e"), rgb("3a362e"), 1)
    M.mark_stack(c, f.x0 + 19, f.yw - 48)
    for x in (f.x0 + 78, f.x1 - 96):
        door(c, x, f.yg - 36, 22, 36, rgb("4f3018"))
    for x in (f.x0 + 44, f.cx - 12, f.x1 - 56):
        window(c, x, f.yg - 36, 24, 20)
    sign(c, "BUNKHOUSE", f.cx, f.yw + 2, 96, 16)
    # a crosscut saw and an axe against the wall
    c.move_to(f.x1 - 34, f.yg - 4); c.curve_to(f.x1 - 26, f.yg - 30, f.x1 - 14, f.yg - 30, f.x1 - 6, f.yg - 4); stroke(c, rgb("b7bbc3"), 3)
    c.move_to(f.x0 + 126, f.yg); c.line_to(f.x0 + 134, f.yg - 30); stroke(c, rgb("b58a55"), 2.5)
    poly(c, [(f.x0 + 131, f.yg - 32), (f.x0 + 142, f.yg - 30), (f.x0 + 140, f.yg - 22), (f.x0 + 133, f.yg - 24)]); fill(c, rgb("9a9ca2"))
    return f.done()


def tipple():
    f = Frame("tipple", "Coal tipple", 4, 4, 0, 41, top=64)
    c = f.c
    yg = f.yd - 74
    dark, wood = rgb("5a4a3c"), rgb("6a5038")
    tx0, tx1, th = f.x0 + 92, f.x0 + 188, 168
    # the trestle and the covered incline up from the pit
    for i in range(4):
        x = f.x0 + 10 + i * 22
        topy = yg - 46 - i * 26
        c.rectangle(x, topy, 5, yg - topy); fill(c, wood)
        if i:
            c.move_to(x - 17, yg); c.line_to(x + 2, topy + 20); stroke(c, shade(wood, 0.8), 2.5)
    pts = [(f.x0, yg - 26), (f.x0, yg - 56), (tx0, yg - 150), (tx0, yg - 116)]
    c.save(); poly(c, pts); c.clip(); planks(c, f.rnd, f.x0, yg - 150, tx0 - f.x0, 130, dark, size=9, vertical=True); c.restore()
    poly(c, pts); stroke(c, rgb("241c14"), 1.8)
    # the tower: boards under a tin roof
    tin(c, f.rnd, tx0 - 5, yg - th - 54, tx1 - tx0 + 10, 54, rgb("6f5646"))
    vgrad(c, tx0 - 5, yg - th - 54, tx1 - tx0 + 10, 54, 0.3, 0.0)
    c.rectangle(tx0 - 5, yg - th - 54, tx1 - tx0 + 10, 54); stroke(c, rgb("241c14"), 2)
    planks(c, f.rnd, tx0, yg - th, tx1 - tx0, th, dark, size=10, vertical=True)
    vgrad(c, tx0, yg - th, tx1 - tx0, th, 0.0, 0.25)
    c.rectangle(tx0, yg - th, tx1 - tx0, th); stroke(c, rgb("241c14"), 2)
    for yy in (yg - th + 44, yg - th + 96):
        for x in (tx0 + 14, tx1 - 34):
            c.rectangle(x, yy, 20, 16); fill_stroke(c, rgb("14110f"), rgb("8a7a66"), 1.5)
    sign(c, "COAL CO.", (tx0 + tx1) / 2, yg - th + 22, 84, 20)
    for x in (tx0 + 4, tx1 - 10):
        c.rectangle(x, yg - 40, 6, 40); fill(c, wood)
    c.rectangle(tx0 + 10, yg - 40, tx1 - tx0 - 20, 40); fill(c, rgb("120e0b"))
    # the chute and the heap under it
    poly(c, [(tx1, yg - 86), (tx1, yg - 66), (f.x1 - 22, yg - 24), (f.x1 - 10, yg - 34)]); fill_stroke(c, rgb("3a3839"), rgb("131212"), 1.5)
    hx = f.x1 - 50
    c.move_to(hx - 62, f.yd - 6); c.curve_to(hx - 40, yg - 22, hx + 10, yg - 34, hx + 30, yg - 30)
    c.curve_to(hx + 46, yg - 20, hx + 54, f.yd - 30, hx + 56, f.yd - 6); c.close_path()
    c.save(); c.clip_preserve(); fill(c, rgb("1b1b1e"))
    for _ in range(110):
        x, yy, s = hx - 62 + f.rnd.random() * 120, f.yd - 4 - f.rnd.random() * 96, 3 + f.rnd.random() * 5
        poly(c, [(x, yy), (x + s, yy - s * 0.5), (x + s * 1.4, yy + s * 0.4), (x + s * 0.5, yy + s)])
        fill(c, rgb("3a3a40") if f.rnd.random() < 0.5 else rgb("0e0e10"), 0.9)
    c.restore()
    # a mine car waiting at the foot of the incline
    c.rectangle(f.x0, f.yd - 12, 86, 3); fill(c, rgb("9a9ca2"))
    poly(c, [(f.x0 + 14, f.yd - 38), (f.x0 + 58, f.yd - 38), (f.x0 + 52, f.yd - 16), (f.x0 + 20, f.yd - 16)]); fill_stroke(c, rgb("6a5038"), rgb("241c14"), 1.5)
    ell(c, f.x0 + 36, f.yd - 39, 20, 6); fill(c, rgb("1b1b1e"))
    for wx in (f.x0 + 26, f.x0 + 46):
        c.arc(wx, f.yd - 13, 5, 0, 7); fill_stroke(c, rgb("2e2f34"), rgb("0c0c0e"), 1)
    return f.done(shadow=(tx0, tx1, yg, 60, th))


def foundry():
    f = Frame("foundry", "Iron works", 5, 4, 100, 42, yard=22, top=96)
    c = f.c
    ry = roof_ew(f, "4f5054", "tin")
    c.rectangle(f.x0 + 60, ry - 12, f.bw - 150, 24); fill_stroke(c, rgb("66676d"), rgb("1e1d22"), 1.5)
    stack(c, f.rnd, f.x0 + 20, ry + 30, 26, 190, "8a4a38")
    stack(c, f.rnd, f.x1 - 70, ry + 10, 22, 150, "7d4434")
    wall(f, "7f3f33", "brick")
    c.rectangle(f.x0 + 40, f.yw + 8, f.bw - 80, 22); fill_stroke(c, rgb("2b2622"), rgb("15110f"), 1.2)
    text_center(c, "IRON WORKS", f.cx, f.yw + 19, 15, rgb("eadfc6"), max_w=f.bw - 100)
    # the casting floor through the great door
    dw, dh = 84, 62
    arch(c, f.cx - dw / 2, f.yg - dh, dw, dh); c.save(); c.clip_preserve(); glow(c, f.cx - dw / 2, f.yg - dh, dw, dh);
    poly(c, [(f.cx - 20, f.yg - 30), (f.cx + 20, f.yg - 30), (f.cx + 14, f.yg - 10), (f.cx - 14, f.yg - 10)]); fill(c, rgb("1a1210"))
    c.rectangle(f.cx - 3, f.yg - 62, 6, 34); fill(c, rgb("1a1210"))
    c.rectangle(f.cx - dw / 2, f.yg - 8, dw, 8); fill(c, rgb("1a1210"), 0.8)
    c.restore()
    arch(c, f.cx - dw / 2, f.yg - dh, dw, dh); stroke(c, rgb("d8c7a0"), 3.5)
    for i in range(2):
        for side in (-1, 1):
            x = f.cx + side * (70 + i * 38) - 11
            arch(c, x, f.yg - 56, 22, 38); c.save(); c.clip_preserve(); glow(c, x, f.yg - 56, 22, 38, "ffc56a", "8a2f0c"); c.restore()
            arch(c, x, f.yg - 56, 22, 38); stroke(c, rgb("d8c7a0"), 2)
            c.move_to(x + 11, f.yg - 56); c.line_to(x + 11, f.yg - 18); c.move_to(x, f.yg - 36); c.line_to(x + 22, f.yg - 36); stroke(c, rgb("2a1410"), 1.2)
    for x in (f.x0, f.x1 - 9):
        c.rectangle(x, f.yw, 9, f.wall_h); fill_stroke(c, rgb("6f372d"), rgb("3d1c14"), 1)
    # the yard: pigs of iron stacked, and a heap of slag
    c.rectangle(f.x0 - 6, f.yg, f.bw + 12, f.yard); fill(c, rgb("4a4038"), 0.85)
    for r in range(3):
        for k in range(5 - r):
            c.rectangle(f.x0 + 8 + r * 7 + k * 15, f.yg + 12 - r * 6, 14, 5); fill_stroke(c, rgb("8f939b"), rgb("2e2f34"), 0.8)
    c.move_to(f.x1 - 70, f.yd - 2); c.curve_to(f.x1 - 56, f.yg - 14, f.x1 - 24, f.yg - 14, f.x1 - 4, f.yd - 2); c.close_path()
    fill_stroke(c, rgb("3a3432"), rgb("17110f"), 1.2)
    return f.done()


def row_house():
    f = Frame("row-house", "Row houses", 4, 2, 64, 43)
    c = f.c
    ry = roof_ew(f, "4b4a52", "slate")
    for x in (f.x0 + 30, f.x1 - 48):
        stack(c, f.rnd, x, ry + 4, 18, 30, "8a4a38")
    wall(f, "8f4f3f", "brick")
    c.rectangle(f.cx - 2, f.yw, 4, f.wall_h); fill(c, rgb("3a3839"))
    for i, col in enumerate(("2f4a3a", "3f4f6f")):
        hx = f.x0 + i * f.bw / 2
        door(c, hx + 18, f.yg - 42, 22, 42, rgb(col))
        c.rectangle(hx + 12, f.yg - 2, 34, 5); fill_stroke(c, rgb("b9b3a4"), rgb("6f6a5e"), 1)
        window(c, hx + 58, f.yg - 44, 24, 26); window(c, hx + 90, f.yg - 44, 22, 26)
    return f.done()


def still_house():
    f = Frame("still-house", "Distillery", 4, 3, 84, 44, yard=18, top=30)
    c = f.c
    ry = roof_ew(f, "55473c", "shingle")
    stack(c, f.rnd, f.x0 + 24, ry + 20, 24, 118, "8a4a38")
    wall(f, "8a857a", "stone")
    sign(c, "DISTILLERY", f.cx, f.yw + 14, 130, 20, "2b2622", "e9cf7a")
    door(c, f.x0 + 16, f.yg - 44, 26, 44, rgb("4f3018"))
    # the still, seen through the open front
    ax, aw, ah = f.x0 + 70, 132, 56
    arch(c, ax, f.yg - ah, aw, ah); fill(c, rgb("17110c"))
    c.save(); arch(c, ax, f.yg - ah, aw, ah); c.clip()
    px, py = ax + 46, f.yg - 22
    c.rectangle(px - 24, f.yg - 12, 48, 12); glow(c, px - 24, f.yg - 14, 48, 14)
    cu = rgb("b8733a")
    ell(c, px, py, 26, 18); fill_stroke(c, cu, shade(cu, 0.4), 1.5)
    poly(c, [(px - 12, py - 14), (px + 12, py - 14), (px + 5, py - 34), (px - 5, py - 34)]); fill_stroke(c, cu, shade(cu, 0.4), 1.5)
    c.move_to(px, py - 34); c.curve_to(px + 6, py - 50, px + 50, py - 46, px + 62, py - 16); stroke(c, shade(cu, 0.4), 6)
    c.move_to(px, py - 34); c.curve_to(px + 6, py - 50, px + 50, py - 46, px + 62, py - 16); stroke(c, cu, 3.5)
    ell(c, px - 9, py - 5, 7, 5); fill(c, rgb("f0b888"), 0.7)
    barrel(c, px + 50, f.yg - 30, 26, 30, rgb("6a4a2c"))
    c.restore()
    arch(c, ax, f.yg - ah, aw, ah); stroke(c, rgb("d8c7a0"), 3)
    # barrels waiting in the yard
    c.rectangle(f.x0 - 6, f.yg, f.bw + 12, f.yard); fill(c, rgb("6b5334"), 0.7)
    for i, x in enumerate((f.x0 + 10, f.x0 + 32, f.x1 - 52, f.x1 - 30)):
        barrel(c, x, f.yg - 12 + (i % 2) * 3, 20, 28, rgb("8a5a30"))
    return f.done()


def draw_all():
    made = {}
    made["hotel"] = two_storey("hotel", "Hotel", 4, 3, "HOTEL", "c9b58a", "f0e8d2", "6a4a36", 50)
    made["grand-hotel"] = two_storey("grand-hotel", "Grand hotel", 5, 3, "GRAND HOTEL", "a2543f", "eadfc6", "4b4a52", 51, style="brick",
                                     sign_bg="2c3a2a", sign_fg="e9cf7a")
    for key, title, tw, td, text, wall_col, trim, roof, kw in (
        ("assay-office", "Assay office", 3, 2, "ASSAY OFFICE", "8c8f6a", "eee6cf", "5c4634", {}),
        ("telegraph", "Telegraph office", 3, 2, "TELEGRAPH", "6f7f8f", "eee6cf", "4b4a52", {}),
        ("gazette", "Newspaper office", 3, 2, "GAZETTE", "b5a27a", "3b2a1c", "5c4634", {}),
        ("doctor", "Doctor's office", 3, 2, "DOCTOR", "e3ded0", "5f7a5a", "5a4636", {}),
        ("barber", "Barber's shop", 3, 2, "BARBER", "a8b4c0", "f4f0e4", "70503a", {}),
        ("bakery", "Bakery", 3, 2, "BAKERY", "c98f5a", "f0e2c0", "6a4a36", {}),
        ("dry-goods", "Dry goods store", 3, 3, "DRY GOODS", "5f7a6a", "eee6cf", "5c4634", {"wall_h": 84, "parapet": 34}),
        ("cooper", "Cooper's shop", 3, 2, "COOPER", "8a6a45", "e8dcc0", "55473c", {}),
        ("chandler", "Ship chandler", 3, 2, "CHANDLER", "4f6f8a", "f0e8d2", "4b4a52", {}),
        ("miners-supply", "Miners' supply", 3, 3, "MINERS' SUPPLY", "9a7a4a", "e8dcc0", "70503a", {"wall_h": 84, "parapet": 34}),
        ("company-store", "Company store", 4, 3, "COMPANY STORE", "7a4a3c", "d8c7a0", "4b4a52", {"wall_h": 84, "parapet": 34, "style": "brick"}),
        ("boarding-house", "Boarding house", 4, 2, "BOARDING HOUSE", "9a8f7a", "f0e8d2", "5a4636", {}),
    ):
        made[key] = false_front(key, title, tw, td, text, wall_col, trim, roof, zlib.crc32(key.encode()) % 1000, **kw)
    for fn in (church, stable, sheriff, station_house, tent, shack, adobe_house, mission, town_pump, windmill, wagon, crates,
               lumber_stack, barrels, coal_heap, lighthouse, warehouse, engine_house, headframe, bunkhouse, tipple, foundry,
               row_house, still_house):
        fn()
    return made


def write_sprites():
    lines = ["-- Generated by art/make_towns.py. Do not edit by hand.",
             "-- The towns' buildings: how many tiles each stands on, what the game calls it, and its pictures.", "return {"]
    for key in sorted(SIZES):
        def pic(name):
            sp = M.SPRITES[name]
            return (f'{{filename = "__GoldRush__/graphics/{sp["file"]}", width = {sp["width"]}, height = {sp["height"]}, '
                    f'shift = {{{sp["shift"][0]:.4f}, {sp["shift"][1]:.4f}}}, scale = {sp.get("scale", 0.5):g}}}')
        w, d = SIZES[key]
        lines.append(f'  ["{key}"] = {{w = {w}, d = {d}, title = "{TITLES[key]}",')
        lines.append(f'    picture = {pic(key)},')
        if key + "-glow" in M.SPRITES:
            lines.append(f'    glow = {pic(key + "-glow")},')
        life = M.town_life(M.SPRITES[key])
        if life:
            lines.append(f'    {life[2:]},')
        lines.append(f'    shadow = {pic(key + "-shadow")}}},')
    lines.append("}")
    with open(os.path.join(ROOT, "graphics", "towns.lua"), "w") as f:
        f.write("\n".join(lines) + "\n")


# ---------------------------------------------------------------------------- the plans

# Buildings make_art.py draws, which the towns also use.
OLD = {"saloon": (4, 3), "bank": (3, 3), "land-office": (3, 2), "cabin": (2, 2)}

# What a kind of town is made of. landmarks: its own buildings, the first being the big one.
# shops and homes fill the streets (n of them for a town of size 1); props stand about the depot.
KINDS = {
    "boomtown": dict(landmarks=["grand-hotel", "assay-office"], n=19, paving="full",
                     shops=["hotel", "dry-goods", "gazette", "telegraph", "barber", "doctor", "bakery", "stable", "sheriff", "church", "boarding-house"],
                     homes=["cabin", "cabin", "shack", "tent"], props=["wagon", "crates", "wagon"]),
    "port": dict(landmarks=["warehouse", "lighthouse", "chandler", "warehouse"], n=19, paving="full",
                 shops=["hotel", "dry-goods", "telegraph", "gazette", "doctor", "bakery", "sheriff", "church", "boarding-house", "barber"],
                 homes=["row-house", "cabin", "row-house"], props=["crates", "crates", "barrels", "wagon"]),
    "rail": dict(landmarks=["engine-house", "telegraph", "boarding-house"], n=17, paving="full",
                 shops=["hotel", "stable", "dry-goods", "sheriff", "church", "bakery", "barber", "doctor"],
                 homes=["cabin", "row-house", "shack"], props=["crates", "wagon", "crates"]),
    "camp": dict(landmarks=["headframe", "assay-office", "miners-supply"], n=20, paving="streets", ground="dirt-3",
                 shops=["boarding-house", "sheriff", "stable", "doctor", "bakery"],
                 homes=["tent", "tent", "tent", "shack", "cabin"], props=["wagon", "crates"]),
    "lumber": dict(landmarks=["bunkhouse", "lumber-stack", "lumber-stack"], n=17, paving="streets", ground="dirt-5",
                   shops=["dry-goods", "stable", "church", "sheriff", "boarding-house", "bakery"],
                   homes=["cabin", "cabin", "shack"], props=["lumber-stack", "wagon", "crates"]),
    "coal": dict(landmarks=["tipple", "company-store", "coal-heap"], n=18, paving="streets", ground="dirt-7",
                 shops=["church", "doctor", "sheriff", "boarding-house", "stable"],
                 homes=["shack", "shack", "row-house", "cabin"], props=["coal-heap", "wagon", "crates"]),
    "forge": dict(landmarks=["foundry", "company-store", "coal-heap"], n=19, paving="full",
                  shops=["hotel", "sheriff", "church", "doctor", "telegraph", "bakery", "barber", "dry-goods"],
                  homes=["row-house", "row-house", "cabin"], props=["coal-heap", "crates", "wagon"]),
    "distillery": dict(landmarks=["still-house", "cooper", "barrels"], n=17, paving="streets", ground="dirt-2",
                       shops=["hotel", "stable", "church", "sheriff", "dry-goods", "bakery", "doctor", "gazette"],
                       homes=["cabin", "cabin", "shack"], props=["barrels", "barrels", "wagon", "crates"]),
}
ADOBE = {"los-angeles", "santa-fe", "monterrey", "mexico-city"}       # built of mud brick, with a mission for a church
SEAPORTS = {"san-francisco", "new-york", "new-orleans", "montreal"}   # the ports with a light
# Streets: the y of the building fronts, how far east and west they may reach, the deepest building.
# These keep every building three tiles clear of the station loop and its corners.
ROWS = {"A": (-14, 15, 3), "B": (-6, 18, 4), "C": (2, 19, 4), "D": (10, 18, 4)}


def footprint(key):
    return SIZES.get(key) or OLD[key]


def clear_of_track(x, y):
    ax, ay = abs(x), abs(y)
    if ax > 19 or ay > 19:
        return False
    return not (ax > 9 and ay > 9 and math.hypot(ax - 9, ay - 9) > 10)


def read_towns():
    text = open(os.path.join(ROOT, "scripts", "config.lua"), encoding="utf-8").read()
    towns = []
    for m in re.finditer(r'\{id = "([a-z-]+)", name = "([^"]+)", kind = "([a-z]+)", lat = [-\d.]+, lon = [-\d.]+([^}]*)\}', text):
        size = re.search(r"size = ([\d.]+)", m.group(4))
        towns.append(dict(id=m.group(1), name=m.group(2), kind=m.group(3), size=float(size.group(1)) if size else 1.0,
                          bank="bank = true" in m.group(4)))
    return towns


def lay_row(rnd, keys, x_from, x_to, anchor=None):
    """Set buildings side by side between two x's. Returns [(key, left x)]. anchor: the end they start from."""
    widths = [footprint(k)[0] for k in keys]
    gaps = [1] * max(0, len(keys) - 1)
    slack = (x_to - x_from) - sum(widths) - sum(gaps)
    assert slack >= 0, (keys, x_from, x_to)
    for _ in range(slack):
        if gaps and rnd.random() < 0.5:
            i = rnd.randrange(len(gaps))
            if gaps[i] < 3:
                gaps[i] += 1
                slack -= 1
    if anchor == "west":
        x = x_from
    elif anchor == "east":
        x = x_to - sum(widths) - sum(gaps)
    else:
        x = x_from + rnd.randint(slack // 3, slack - slack // 3)
    out = []
    for i, k in enumerate(keys):
        out.append((k, x))
        x += widths[i] + (gaps[i] if i < len(gaps) else 0)
    return out


def take(pool, room, deepest, first=()):
    """The buildings from the front of the pool that fit in a street `room` tiles long."""
    got, used = [], 0
    for k in list(first) + [k for k in pool if k not in first]:
        w, d = footprint(k)
        if d <= deepest and used + w + (1 if got else 0) <= room:
            used += w + (1 if got else 0)
            got.append(k)
    for k in got:
        if k in pool:
            pool.remove(k)
    return got


def plan_town(t):
    rnd = random.Random(zlib.crc32(t["id"].encode()))
    kind = KINDS[t["kind"]]
    n = round(kind["n"] * t["size"])
    shops = rnd.sample(kind["shops"], min(len(kind["shops"]), round(n * 0.5)))
    if t["size"] > 1:                             # a big town has two of some trades
        twice = [k for k in kind["shops"] if k in ("hotel", "dry-goods", "bakery", "boarding-house", "barber")]
        shops += rnd.sample(twice, min(len(twice), 4, round(n * 0.12)))
    homes = [rnd.choice(kind["homes"]) for _ in range(n - len(shops))]
    landmarks = [k for k in kind["landmarks"] if k != "lighthouse" or t["id"] in SEAPORTS]
    if kind["paving"] == "streets" or rnd.random() < 0.3:
        homes.append("windmill")
    if t["id"] in ADOBE:
        swap = {"cabin": "adobe", "shack": "adobe", "row-house": "adobe", "church": "mission"}
        shops = [swap.get(k, k) for k in shops]
        homes = [swap.get(k, k) for k in homes]
        if "mission" not in shops:
            shops.append("mission")
    rest = shops + homes
    rnd.shuffle(rest)
    pool = landmarks[1:] + rest
    placed = [("trading-post", -1, 2)]           # (key, left x, front y); the store stands in the middle of town
    rows = dict(ROWS)                             # no two towns' streets are quite the same distance apart
    for row in ("B", "D"):
        rows[row] = (ROWS[row][0] + rnd.choice([-1, 0, 0, 1]),) + ROWS[row][1:]

    def put(row, items):
        for key, x in items:
            placed.append((key, x, rows[row][0]))

    # Main street: the saloon one side of the store, the bank and land office (or the next shop) the other.
    front, reach, deepest = rows["C"]
    west, east = ["saloon"], (["bank", "land-office"] if t["bank"] else [])
    if rnd.random() < 0.5:
        west, east = east, west
    put("C", lay_row(rnd, take(pool, reach - 2, deepest, west), -reach, -2, "east"))
    put("C", lay_row(rnd, take(pool, reach - 3, deepest, east), 3, reach, "west"))
    used = {"C"}
    # The landmark gets a street of its own to stand in, north or south of main street; then the rest.
    order = rnd.sample(["B", "D"], 2) + ["A"]
    for i, row in enumerate(order):
        front, reach, deepest = rows[row]
        items = take(pool, 2 * reach, deepest, [landmarks[0]] if i == 0 else ())
        if not items:
            continue
        if i == 0:                                # somewhere in the middle of its street, not at the end
            items.remove(landmarks[0])
            items.insert(rnd.randint(len(items) // 3, len(items) - len(items) // 3), landmarks[0])
        else:
            rnd.shuffle(items)
        put(row, lay_row(rnd, items, -reach, reach))
        used.add(row)
    # The depot by the platform, freight and wagons in the street behind it, the pump on main street.
    sx = rnd.randint(-4, 1)
    placed.append(("station-house", sx, 18))
    if rnd.random() < 0.7:
        placed.append(("crates", sx + 6 if rnd.random() < 0.5 else sx - 3, 18))
    taken = []
    for key in rnd.sample(kind["props"], min(len(kind["props"]), 2 + (t["size"] > 1))):
        w = footprint(key)[0]
        for _ in range(20):
            x = rnd.randint(-17, 17 - w)
            if all(x + w + 2 <= a or x >= b + 2 for a, b in taken):
                taken.append((x, x + w))
                placed.append((key, x, 14))
                break
    placed.append(("town-pump", rnd.choice([-13, -10, -8, 6, 9, 12]), 5))

    for key, x, front in placed:
        w, d = footprint(key) if key != "trading-post" else (3, 3)
        for cx, cy in ((x, front), (x + w, front), (x, front - d), (x + w, front - d)):
            assert clear_of_track(cx, cy), (t["id"], key, cx, cy)
    streets = []
    if kind["paving"] == "streets":
        for row in sorted(used):
            front, reach = rows[row][0], rows[row][1]
            streets.append((-reach, front, reach - 1, front + (3 if row == "C" else 1)))
        north = min(rows[row][0] for row in used)
        streets.append((-1, north, 0, 17))        # a lane across town to the depot (the buildings stand on it)
        streets.append((-13, 12, 12, 13))
        streets.append((-13, 18, 12, 20))         # the platform
    return dict(paving=kind["paving"], ground=kind.get("ground"), streets=streets, placed=placed, left_over=pool)


def write_plans(towns, plans):
    lines = ["-- Generated by art/make_towns.py. Do not edit by hand.",
             "-- Every town's plan: {name, x, y} for each building, from the town's centre; and, where the square",
             "-- is not paved all over, the ground it stands on and the tiles to pave ({x1, y1, x2, y2}, both ends counted).", "return {"]
    for t in towns:
        p = plans[t["id"]]
        lines.append(f'  ["{t["id"]}"] = {{' + (f'ground = "{p["ground"]}",' if p["ground"] else ""))
        lines.append("    streets = {" + ", ".join("{%d, %d, %d, %d}" % s for s in p["streets"]) + "},")
        lines.append("    buildings = {")
        for key, x, front in p["placed"]:
            if key == "trading-post":
                continue
            w, d = footprint(key)
            lines.append(f'      {{"gr-{key}", {x + w / 2:g}, {front - d / 2:g}}},')
        lines.append("    }},")
    lines.append("}")
    with open(os.path.join(ROOT, "scripts", "townplans.lua"), "w") as f:
        f.write("\n".join(lines) + "\n")


def picture(t, plan, scale=0.5):
    """The town from above, as the game will lay it out: 32 pixels to the tile before `scale`."""
    from PIL import Image, ImageDraw
    px, half = 32, 25
    size = 2 * half * px
    im = Image.new("RGBA", (size, size), (96, 88, 52, 255))
    d = ImageDraw.Draw(im)
    def at(x, y): return ((x + half) * px, (y + half) * px)
    paved = (118, 114, 106)
    dirt = {"dirt-2": (132, 108, 70), "dirt-3": (120, 96, 62), "dirt-5": (100, 80, 52), "dirt-7": (78, 64, 46)}
    d.rectangle([at(-20, -20), at(21, 21)], fill=dirt[plan["ground"]] if plan["ground"] else paved)
    for x1, y1, x2, y2 in plan["streets"]:
        d.rectangle([at(x1, y1), at(x2 + 1, y2 + 1)], fill=paved)
    # the station loop, its ways in and out, and the platform's stop
    rail = (70, 56, 40)
    for a in (-22, 22):
        d.line([at(-half, a), at(half, a)], fill=rail, width=14)
        d.line([at(a, -half), at(a, half)], fill=rail, width=14)
    for sx in (-1, 1):
        for sy in (-1, 1):
            box = [at(sx * 9 - 13, sy * 9 - 13), at(sx * 9 + 13, sy * 9 + 13)]
            start = {(1, -1): 270, (1, 1): 0, (-1, 1): 90, (-1, -1): 180}[(sx, sy)]
            d.arc(box, start, start + 90, fill=rail, width=14)
    # the second way in and way out of each side: curves that leave it five tiles either side of
    # its middle and run out of town four tiles inside the lines (scripts/station.lua)
    for ux, uy, lx, ly in ((1, 0, 0, -1), (0, 1, 1, 0), (-1, 0, 0, 1), (0, -1, -1, 0)):
        for sign in (-1, 1):
            cx, cy = ux * 5 * sign + lx * 35, uy * 5 * sign + ly * 35
            turn = [(cx - lx * 13 * math.cos(a) + ux * 13 * sign * math.sin(a), cy - ly * 13 * math.cos(a) + uy * 13 * sign * math.sin(a))
                    for a in (math.radians(g) for g in range(0, 91, 3))]
            d.line([at(x, y) for x, y in turn], fill=rail, width=14, joint="curve")
    d.rectangle([at(1, 23), at(3, 25)], fill=(170, 40, 30))    # trains keep to the right: the stop is on the far side of the track
    def sprite(name):
        path = os.path.join(ROOT, "graphics", M.SPRITES[name]["file"]) if name in M.SPRITES else None
        if path is None:
            path = os.path.join(ROOT, "graphics", "entity", name + ".png")
        return Image.open(path).convert("RGBA")
    def paste(name, cx, cy, shift_from, k):
        sp = shift_from
        pic = sprite(name)
        pic = pic.resize((max(1, round(pic.width * k)), max(1, round(pic.height * k))), Image.LANCZOS)   # 32 px to the tile
        x, y = at(cx + sp[0], cy + sp[1])
        im.alpha_composite(pic, (int(x - pic.width / 2), int(y - pic.height / 2)))
    items = []
    for key, x, front in plan["placed"]:
        w, dd = (3, 3) if key == "trading-post" else footprint(key)
        art = "general-store" if key == "trading-post" else key
        items.append((front, art, x + w / 2, front - dd / 2))
    items.sort()
    shifts = old_shifts()
    for kind in ("-shadow", ""):
        for _, art, cx, cy in items:
            name = art + kind
            sh, k = (M.SPRITES[name]["shift"], M.SPRITES[name].get("scale", 0.5)) if name in M.SPRITES else shifts[name]
            paste(name, cx, cy, sh, k)
    if scale != 1:
        im = im.resize((int(size * scale), int(size * scale)), Image.LANCZOS)
    return im.convert("RGB")


def old_shifts():
    """The shift and scale of each picture make_art.py drew, from graphics/sprites.lua."""
    out = {}
    for line in open(os.path.join(ROOT, "graphics", "sprites.lua"), encoding="utf-8"):
        m = re.match(r'\s*\["([a-z-]+)"\] = .*shift = \{([-\d.]+), ([-\d.]+)\}, scale = ([\d.]+)', line)
        if m:
            out[m.group(1)] = ((float(m.group(2)), float(m.group(3))), float(m.group(4)))
    return out


def contact_sheets(folder):
    from PIL import Image
    os.makedirs(folder, exist_ok=True)
    keys = sorted(SIZES, key=lambda k: (SIZES[k][0] * SIZES[k][1], k))
    for n, part in enumerate([keys[i:i + 9] for i in range(0, len(keys), 9)]):
        ims = [Image.open(os.path.join(ROOT, "graphics", "entity", k + ".png")).convert("RGBA") for k in part]
        w = sum(i.width for i in ims) + 12 * (len(ims) + 1)
        h = max(i.height for i in ims) + 20
        sheet = Image.new("RGBA", (w, h), (104, 92, 58, 255))
        x = 12
        for im in ims:
            sheet.alpha_composite(im, (x, h - 10 - im.height))
            x += im.width + 12
        sheet.save(os.path.join(folder, f"buildings-{n + 1}.png"))


if __name__ == "__main__":
    draw_all()
    write_sprites()
    towns = read_towns()
    plans = {t["id"]: plan_town(t) for t in towns}
    write_plans(towns, plans)
    print(f"drew {len(SIZES)} buildings, planned {len(towns)} towns")
    for t in towns:
        p = plans[t["id"]]
        print(f'  {t["name"]:15} {t["kind"]:10} {len(p["placed"]):3} buildings' + (f', no room for {", ".join(p["left_over"])}' if p["left_over"] else ""))
    if len(sys.argv) > 2 and sys.argv[1] == "look":
        contact_sheets(sys.argv[2])
        import json
        listing = []
        for t in towns:
            picture(t, plans[t["id"]]).save(os.path.join(sys.argv[2], "town-" + t["id"] + ".jpg"), quality=88)
            listing.append(dict(id=t["id"], name=t["name"], kind=t["kind"], bank=t["bank"], buildings=len(plans[t["id"]]["placed"])))
        with open(os.path.join(sys.argv[2], "towns.json"), "w") as f:
            json.dump(dict(towns=listing, titles=TITLES, landmarks={k: v["landmarks"] for k, v in KINDS.items()}), f)
