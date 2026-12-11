#!/usr/bin/env python3
"""The conveyor: a canvas belt with leather edges, running between two timber stringers on
short posts, with a wooden drum and an end sill where a run starts and stops. It is the game's
transport belt, so it is one sheet of the game's own layout: 20 rows of 16 pictures, 128 pixels
square, each picture two tiles wide with the belt's own tile in the middle.

Usage: python3 art/make_belts.py            writes graphics/entity/conveyor/, the icon and graphics/conveyor.lua
       python3 art/make_belts.py look DIR   also lays a few runs out on bare ground in DIR

The rows, in the game's order: the four straight ways (east, west, north, south), the eight
bends (east to north means in at the east edge and out at the north one), and a start and an end
piece for each way. A start piece lies over the first quarter of a run's first tile; an end piece
is drawn on the tile after the last one, over its first quarter.

Everything is drawn in the belt's own measure and then bent to the piece: `s` runs along the
belt, 0 where it comes on to the tile and 64 where it leaves, and `t` across it, 0 at the middle.
A seam crosses the canvas every 32 pixels, which is the distance the game moves the belt in the
sheet's 16 pictures, so the last picture leads back into the first. A bend has two seams to its
quarter turn for the same reason, and every piece has a seam at its edges at the same moment, so
the seams of one tile run on into the next.
"""
import math, os, random, sys
from multiprocessing import Pool

import cairo
from PIL import Image, ImageFilter

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "graphics", "entity", "conveyor")
SIZE, TILE, FRAMES = 128, 64, 16
SS = 4                              # drawn this many times too big, then brought down
PERIOD = 32                         # pixels from one seam to the next
LIGHT = (-0.55, -0.83)              # towards the sun, on the screen
RAISED = 7                          # how far the frame stands off the ground, in pixels
SHADOW = (5, 10)

HALF = 31                           # half the conveyor's width
BELT = 23                           # half the canvas's width
BIND = 19.5                         # the leather edging starts here
DRUM = 7                            # the drums' radius
CAP = 15                            # how far an end piece reaches


def rgb(h): return tuple(int(h[i:i + 2], 16) / 255 for i in (0, 2, 4))
def shade(c, f): return tuple(max(0.0, min(1.0, v * f)) for v in c)
def mix(a, b, k): return tuple(a[i] * (1 - k) + b[i] * k for i in range(3))


CANVAS = rgb("c6b791")
CANVAS_WORN = rgb("ddd2b4")
GRIME = rgb("5a4a38")
LEATHER = rgb("6a4528")
THREAD = rgb("e4d6b0")
WOOD = rgb("805a38")                # near the timber of the drill's derrick and the crate
SILL = rgb("7a5636")
WOOD_SIDE = shade(WOOD, 0.60)
UNDER = rgb("241a12")
IRON = rgb("3a3a40")
IRON_LIT = rgb("8a8a90")
RIVET = rgb("7a4a2c")

EDGE = {"E": (96, 64), "W": (32, 64), "N": (64, 32), "S": (64, 96)}
WAY = {"E": (1, 0), "W": (-1, 0), "N": (0, -1), "S": (0, 1)}
# The rows of the sheet, in the game's order.
ROWS = [("straight", "E"), ("straight", "W"), ("straight", "N"), ("straight", "S"),
        ("bend", "E", "N"), ("bend", "N", "E"), ("bend", "W", "N"), ("bend", "N", "W"),
        ("bend", "S", "E"), ("bend", "E", "S"), ("bend", "S", "W"), ("bend", "W", "S"),
        ("start", "S"), ("end", "S"), ("start", "W"), ("end", "W"),
        ("start", "N"), ("end", "N"), ("start", "E"), ("end", "E")]


# Where a point of the belt lies on the picture --------------------------------------------------
def straight_map(way):
    ux, uy = WAY[way]
    vx, vy = -uy, ux
    return lambda s, t: (64 + (s - 32) * ux + t * vx, 64 + (s - 32) * uy + t * vy)


def bend_map(a, b):
    (ax, ay), (bx, by) = EDGE[a], EDGE[b]
    kx, ky = (ax if ax != 64 else bx), (ay if ay != 64 else by)      # the corner the belt turns about
    th0, th1 = math.atan2(ay - ky, ax - kx), math.atan2(by - ky, bx - kx)
    d = (th1 - th0 + math.pi) % (2 * math.pi) - math.pi              # the short way round
    def at(s, t):
        th = th0 + d * s / 64
        r = 32 + t
        return kx + r * math.cos(th), ky + r * math.sin(th)
    return at


# Drawing in the belt's measure ------------------------------------------------------------------
class Piece:
    def __init__(self, c, at, bent):
        self.c, self.at = c, at
        self.step = 1.0 if bent else 64.0

    def along(self, s0, s1, t, first=True):
        n = max(1, int(math.ceil(abs(s1 - s0) / self.step)))
        for i in range(n + 1):
            x, y = self.at(s0 + (s1 - s0) * i / n, t)
            if i == 0 and first:
                self.c.move_to(x, y)
            else:
                self.c.line_to(x, y)

    def quad(self, s0, s1, t0, t1):
        self.along(s0, s1, t0)
        self.along(s1, s0, t1, first=False)
        self.c.close_path()

    def fill(self, s0, s1, t0, t1, col, a=1.0, dx=0, dy=0):
        c = self.c
        c.save(); c.translate(dx, dy)
        self.quad(s0, s1, t0, t1)
        c.set_source_rgba(col[0], col[1], col[2], a); c.fill()
        c.restore()

    def across(self, s, t0, t1, col, a, width):
        c = self.c
        c.move_to(*self.at(s, t0)); c.line_to(*self.at(s, t1))
        c.set_source_rgba(col[0], col[1], col[2], a); c.set_line_width(width); c.stroke()

    def line(self, s0, s1, t, col, a, width):
        c = self.c
        self.along(s0, s1, t)
        c.set_source_rgba(col[0], col[1], col[2], a); c.set_line_width(width); c.stroke()

    def dot(self, s, t, r, col, a=1.0):
        c = self.c
        x, y = self.at(s, t)
        c.arc(x, y, r, 0, 7); c.set_source_rgba(col[0], col[1], col[2], a); c.fill()

    def lit(self, s, t, ds, dt):
        """How squarely the edge at (s, t) that faces (ds, dt) is turned to the sun: -1 to 1."""
        x0, y0 = self.at(s, t)
        x1, y1 = self.at(s + ds, t + dt)
        n = math.hypot(x1 - x0, y1 - y0) or 1
        return ((x1 - x0) * LIGHT[0] + (y1 - y0) * LIGHT[1]) / n

    def edge_along(self, s0, s1, t, out, width=1.1, strength=0.5):
        """The edge of something raised, running along the belt: lit where it faces the sun."""
        n = max(1, int(math.ceil(abs(s1 - s0) / min(self.step, 8))))
        for i in range(n):
            a, b = s0 + (s1 - s0) * i / n, s0 + (s1 - s0) * (i + 1) / n
            k = self.lit((a + b) / 2, t, 0, out)
            col = (1.0, 0.93, 0.78) if k > 0 else (0.08, 0.05, 0.03)
            self.line(a, b, t, col, strength * abs(k), width)

    def edge_across(self, s, t0, t1, out, width=1.1, strength=0.5):
        k = self.lit(s, (t0 + t1) / 2, out, 0)
        col = (1.0, 0.93, 0.78) if k > 0 else (0.08, 0.05, 0.03)
        self.across(s, t0, t1, col, strength * abs(k), width)


def stringers(p, s0, s1, rnd_seed, ends=True):
    """The two timbers the belt runs between, with their iron straps."""
    rnd = random.Random(rnd_seed)
    for side in (-1, 1):
        t0, t1 = side * BELT, side * HALF
        p.fill(s0, s1, t0, t1, WOOD)
        for _ in range(3):                                            # the grain
            t = side * rnd.uniform(BELT + 1.5, HALF - 1.5)
            a = rnd.uniform(s0, s1 - 18)
            p.line(max(s0, a), min(s1, a + rnd.uniform(14, 34)), t, shade(WOOD, 0.72), 0.55, 0.8)
        t = side * rnd.uniform(BELT + 2, HALF - 2)
        p.line(s0, s1, t, shade(WOOD, 1.16), 0.35, 0.8)
        joint = 20 if side < 0 else 44                                # where two lengths butt
        if s0 < joint < s1:
            p.across(joint, t0, t1, shade(WOOD, 0.45), 0.8, 1.0)
        p.edge_along(s0, s1, side * (HALF - 0.5), side)
        p.edge_along(s0, s1, side * (BELT + 0.5), -side, strength=0.4)
    for side in (-1, 1):
        t0, t1 = side * (BELT - 0.5), side * (HALF + 0.3)
        for a, b, bolt in ((0, 2.2, False), (29.8, 34.2, True), (61.8, 64, False)):
            a, b = max(a, s0), min(b, s1)
            if b <= a:
                continue
            p.fill(a, b, t0, t1, IRON)
            if bolt:
                p.edge_across(a + 0.4, t0, t1, -1, width=0.8, strength=0.45)
                p.edge_across(b - 0.4, t0, t1, 1, width=0.8, strength=0.45)
                p.dot(32, side * (BELT + HALF) / 2, 1.5, IRON_LIT)
                p.dot(32.3, side * (BELT + HALF) / 2 + 0.3, 0.8, shade(IRON, 0.7))


def seam(p, s, k=1.0, t0=-BELT, t1=BELT):
    """A laced joint across the canvas: the lap, its lip, and the lacing that holds it.
    k is how bright the canvas is there (1 on the flat, less as it goes over a drum)."""
    p.across(s, t0, t1, shade(GRIME, 0.9 * k), 0.62, 1.2)
    p.across(s + 1.4, t0, t1, shade(CANVAS_WORN, k), 0.6, 0.9)
    t = t0 + 3.5
    while t < t1 - 3:
        p.c.move_to(*p.at(s - 1.9, t)); p.c.line_to(*p.at(s + 1.9, t + 1.2))
        p.c.set_source_rgba(*shade(LEATHER, 0.8 * k), 0.9); p.c.set_line_width(0.9); p.c.stroke()
        t += 3.6


def canvas_flat(p, s0, s1, phase):
    """The canvas where it runs flat, between s0 and s1, with everything that moves on it."""
    c = p.c
    c.save()
    p.quad(s0, s1, -BELT, BELT); c.clip()
    n = 16                                                            # it sags a little towards the middle
    for i in range(n):
        ta, tb = -BELT + 2 * BELT * i / n, -BELT + 2 * BELT * (i + 1) / n
        tm = abs((ta + tb) / 2) / BELT
        p.fill(s0 - 1, s1 + 1, ta - 0.3, tb + 0.3, shade(CANVAS, 1.0 - 0.15 * tm * tm))
    for t, w, a in ((-11, 10, 0.10), (11, 10, 0.10), (-11, 5, 0.08), (11, 5, 0.08)):   # where the ore rides
        p.line(s0 - 1, s1 + 1, t, GRIME, a, w)
    first = math.floor((s0 - PERIOD - phase) / PERIOD)
    last = math.ceil((s1 + PERIOD - phase) / PERIOD)
    for k in range(first, last + 1):
        o = phase + k * PERIOD
        for w in range(0, PERIOD, 4):                                 # the weft
            p.across(o + w + 2, -BELT, BELT, GRIME, 0.055, 0.7)
        # wear and dirt, the same on every length so that the pictures join end to end
        for ds, t, rs, rt, col, a in ((19, 6, 6.5, 5.0, GRIME, 0.16), (9, -12, 4.0, 3.2, GRIME, 0.13),
                                      (25, -3, 5.0, 3.5, CANVAS_WORN, 0.35), (13, 15, 3.0, 2.2, CANVAS_WORN, 0.28)):
            for j in range(3):
                f = 1 - j * 0.28
                m = 14
                for i in range(m + 1):
                    ang = 2 * math.pi * i / m
                    x, y = p.at(o + ds + rs * f * math.cos(ang), t + rt * f * math.sin(ang))
                    c.move_to(x, y) if i == 0 else c.line_to(x, y)
                c.close_path(); c.set_source_rgba(col[0], col[1], col[2], a / 2); c.fill()
        seam(p, o)
    for side in (-1, 1):                                              # the leather edging and its stitches
        p.fill(s0 - 1, s1 + 1, side * BIND, side * (BELT + 1), LEATHER)
        p.line(s0 - 1, s1 + 1, side * (BIND + 0.4), shade(LEATHER, 0.6), 0.7, 0.8)
        for k in range(first * 4, (last + 1) * 4 + 1):
            p.dot(phase + k * 8 + 3, side * (BIND + 1.9), 0.7, THREAD, 0.75)
    # the stringer towards the sun throws its shadow on the canvas
    for side in (-1, 1):
        n = max(1, int(math.ceil((s1 - s0) / min(p.step, 8))))
        for i in range(n):
            a, b = s0 + (s1 - s0) * i / n, s0 + (s1 - s0) * (i + 1) / n
            k = p.lit((a + b) / 2, side * BELT, 0, -side)
            if k < 0:
                p.line(a, b, side * (BELT - 1.6), (0.05, 0.03, 0.02), 0.34 * -k, 3.6)
    c.restore()


def canvas_drum(p, top, away, phase):
    """The canvas going over a drum. `top` is where it leaves the flat, and it goes down out of
    sight DRUM pixels further on (away = 1) or back (away = -1)."""
    c = p.c
    c.save()
    p.quad(top, top + away * DRUM, -BELT, BELT); c.clip()
    n = 14
    for i in range(n):
        a, b = DRUM * i / n, DRUM * (i + 1) / n
        k = math.sqrt(max(0.0, 1 - ((a + b) / 2 / DRUM) ** 2))        # the cosine of how far round it is
        k = 0.30 + 0.70 * k
        p.fill(top + away * (a - 0.2), top + away * (b + 0.2), -BELT, BELT, shade(CANVAS, k))
        p.fill(top + away * (a - 0.2), top + away * (b + 0.2), -BELT - 1, -BIND, shade(LEATHER, k))
        p.fill(top + away * (a - 0.2), top + away * (b + 0.2), BIND, BELT + 1, shade(LEATHER, k))
    # a seam q pixels of canvas past the top of the drum is seen DRUM * sin(q / DRUM) from it
    for k in range(-3, 4):
        q = away * (phase + k * PERIOD - top)
        if 0 <= q < DRUM * math.pi / 2:
            d = DRUM * math.sin(q / DRUM)
            seam(p, top + away * d, 0.30 + 0.70 * math.cos(q / DRUM))
    c.restore()


def sill(p, s0, s1):
    """The timber across the end of the frame."""
    rnd = random.Random(int(s0 * 7 + s1))
    p.fill(s0, s1, -HALF, HALF, SILL)
    for _ in range(4):
        s = rnd.uniform(s0 + 1, s1 - 1)
        t = rnd.uniform(-HALF, HALF - 24)
        p.c.move_to(*p.at(s, t)); p.c.line_to(*p.at(s, t + rnd.uniform(12, 24)))
        p.c.set_source_rgba(*shade(SILL, 0.7), 0.55); p.c.set_line_width(0.8); p.c.stroke()
    p.edge_across(s0 + 0.5, -HALF, HALF, -1)
    p.edge_across(s1 - 0.5, -HALF, HALF, 1)
    p.edge_along(s0, s1, -HALF + 0.5, -1)
    p.edge_along(s0, s1, HALF - 0.5, 1)
    for side in (-1, 1):
        t = side * (BELT + HALF) / 2
        p.fill(s0 + 0.8, s1 - 0.8, t - 2.6, t + 2.6, IRON)
        p.dot((s0 + s1) / 2, t, 1.4, IRON_LIT)


def frame_side(p, s0, s1, sills=()):
    """What shows of the frame's side from in front: the stringers' faces on short posts, with
    the dark under the belt between them."""
    for k in range(RAISED, 4, -1):
        p.fill(s0, s1, -HALF, HALF, UNDER, 0.92, dy=k)
    for k in range(RAISED, 4, -1):
        for side in (-1, 1):
            for a, b in ((-2, 3), (29.5, 34.5), (61, 66)):
                a, b = max(a, s0), min(b, s1)
                if b > a:
                    p.fill(a, b, side * BELT, side * HALF, shade(WOOD_SIDE, 0.85), dy=k)
        for a, b in sills:
            p.fill(a, b, -HALF, HALF, shade(WOOD_SIDE, 0.8), dy=k)
    for k in range(4, 0, -1):
        f = 1.0 - 0.07 * k
        for side in (-1, 1):
            p.fill(s0, s1, side * BELT, side * HALF, shade(WOOD_SIDE, f), dy=k)
        for a, b in sills:
            p.fill(a, b, -HALF, HALF, shade(WOOD_SIDE, f), dy=k)


# One picture --------------------------------------------------------------------------------------
def surface():
    s = cairo.ImageSurface(cairo.FORMAT_ARGB32, SIZE * SS, SIZE * SS)
    c = cairo.Context(s)
    c.set_antialias(cairo.ANTIALIAS_BEST)
    c.scale(SS, SS)
    return s, c


def image_of(s):
    s.flush()
    return Image.frombuffer("RGBa", (s.get_width(), s.get_height()), bytes(s.get_data()), "raw", "BGRa", s.get_stride(), 1)


def picture(job, on_ground=True):
    row, frame = job
    kind = ROWS[row][0]
    phase = frame * PERIOD / FRAMES
    bent = kind == "bend"
    at = bend_map(ROWS[row][1], ROWS[row][2]) if bent else straight_map(ROWS[row][1])
    body_s, c = surface()
    shadow_s, sc = surface()
    p, sp = Piece(c, at, bent), Piece(sc, at, bent)
    if kind in ("straight", "bend"):
        sp.fill(0, 64, -HALF, HALF, (0, 0, 0), 1.0, dx=SHADOW[0], dy=SHADOW[1])
        frame_side(p, 0, 64)
        canvas_flat(p, 0, 64, phase)
        stringers(p, 0, 64, 11 + row)
    elif kind == "start":
        # over the first of the run's own tile: the sill, a gap, and the canvas coming up over the drum
        top = 6 + DRUM
        p.fill(0, top, -BELT - 1, BELT + 1, UNDER)
        canvas_drum(p, top, -1, phase)
        p.across(top - DRUM + 0.4, -BELT, BELT, (0.03, 0.02, 0.01), 0.8, 1.4)
        sill(p, 0, 6)
    else:
        # on the tile after the run's last: the stringers run on, the canvas goes down over the
        # drum, and a sill ties the stringers' ends
        sp.fill(0, CAP, -HALF, HALF, (0, 0, 0), 1.0, dx=SHADOW[0], dy=SHADOW[1])
        frame_side(p, 0, CAP, sills=((CAP - 6, CAP),))
        p.fill(0, CAP, -BELT - 1, BELT + 1, UNDER)
        canvas_drum(p, 0, 1, phase)
        p.across(DRUM - 0.4, -BELT, BELT, (0.03, 0.02, 0.01), 0.8, 1.4)
        stringers(p, 0, CAP - 6, 11 + row)
        sill(p, CAP - 6, CAP)
    body = image_of(body_s).resize((SIZE, SIZE), Image.LANCZOS).convert("RGBA")
    shadow = image_of(shadow_s).convert("RGBA").getchannel("A").filter(ImageFilter.GaussianBlur(1.6 * SS))
    shadow = shadow.resize((SIZE, SIZE), Image.LANCZOS).point(lambda v: int(v * 0.42))
    out = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
    if on_ground:
        out.putalpha(shadow)
    out.alpha_composite(body)
    return row, frame, out.tobytes()


# Putting pieces together, as the game does ---------------------------------------------------------
def tile_of(sheet, row, frame):
    return sheet.crop((frame * SIZE, row * SIZE, (frame + 1) * SIZE, (row + 1) * SIZE))


def row_of(*what):
    return ROWS.index(what)


def lay(sheet, belts, frame, w, h, ground=(151, 128, 92)):
    """belts: {(x, y): way}. Works out bends, starts and ends as the game does and draws them."""
    out = Image.new("RGBA", (w * TILE + TILE, h * TILE + TILE), ground + (255,))
    back = {"E": "W", "W": "E", "N": "S", "S": "N"}
    step = {"E": (1, 0), "W": (-1, 0), "N": (0, -1), "S": (0, 1)}
    def feeds(x, y):                 # the edges of this tile that a neighbour sends its goods in by
        got = []
        for edge, (dx, dy) in step.items():
            if belts.get((x + dx, y + dy)) == back[edge]:
                got.append(edge)
        return got
    order = sorted(belts, key=lambda q: (q[1], q[0]))
    caps = []
    for (x, y) in order:
        way = belts[(x, y)]
        ins = feeds(x, y)
        behind = back[way]
        if behind in ins or len(ins) != 1:
            out.alpha_composite(tile_of(sheet, row_of("straight", way), frame), (x * TILE, y * TILE))
            if behind not in ins:
                caps.append((x, y, row_of("start", way)))
        else:
            out.alpha_composite(tile_of(sheet, row_of("bend", ins[0], way), frame), (x * TILE, y * TILE))
        dx, dy = step[way]
        if (x + dx, y + dy) not in belts:
            caps.append((x + dx, y + dy, row_of("end", way)))
    for x, y, row in caps:
        if 0 <= x <= w and 0 <= y <= h:
            out.alpha_composite(tile_of(sheet, row, frame), (x * TILE, y * TILE))
    return out


def icon():
    """Two lengths of conveyor with both ends, seen at a slant, and no shadow on the ground."""
    def one(row):
        return Image.frombytes("RGBA", (SIZE, SIZE), picture((row, 5), on_ground=False)[2])
    bare = Image.new("RGBA", (5 * TILE, 3 * TILE), (0, 0, 0, 0))
    for row, x in ((row_of("straight", "E"), 1), (row_of("straight", "E"), 2), (row_of("start", "E"), 1), (row_of("end", "E"), 3)):
        bare.alpha_composite(one(row), (x * TILE, TILE))
    im = bare.rotate(27, Image.BICUBIC, expand=True)
    im = im.crop(im.getbbox())
    k = 62 / max(im.width, im.height)
    im = im.resize((max(1, round(im.width * k)), max(1, round(im.height * k))), Image.LANCZOS)
    out = Image.new("RGBA", (64, 64), (0, 0, 0, 0))
    out.alpha_composite(im, ((64 - im.width) // 2, (64 - im.height) // 2))
    out.save(os.path.join(ROOT, "graphics", "icons", "conveyor.png"))


def main(look=None):
    os.makedirs(OUT, exist_ok=True)
    sheet = Image.new("RGBA", (SIZE * FRAMES, SIZE * len(ROWS)), (0, 0, 0, 0))
    with Pool() as pool:
        for row, frame, data in pool.imap_unordered(picture, [(r, f) for r in range(len(ROWS)) for f in range(FRAMES)], chunksize=8):
            sheet.paste(Image.frombytes("RGBA", (SIZE, SIZE), data), (frame * SIZE, row * SIZE))
    sheet.save(os.path.join(OUT, "conveyor.png"), optimize=True)
    icon()
    with open(os.path.join(ROOT, "graphics", "conveyor.lua"), "w", encoding="utf-8") as f:
        f.write("-- Generated by art/make_belts.py. Do not edit by hand.\n")
        f.write("-- The conveyor: the game's transport belt sheet, a row for each way and each bend, start and end.\n")
        f.write("return {\n")
        f.write(f'  ["conveyor"] = {{filename = "__GoldRush__/graphics/entity/conveyor/conveyor.png", width = {SIZE}, height = {SIZE}, '
                f"frame_count = {FRAMES}, direction_count = {len(ROWS)}, line_length = {FRAMES}, scale = 0.5}},\n")
        f.write("}\n")
    print(f"conveyor: {len(ROWS)} rows of {FRAMES} pictures")
    if look:
        os.makedirs(look, exist_ok=True)
        yard = {}
        for x in range(1, 6): yard[(x, 1)] = "E"                      # a run east, down, and back west
        yard[(6, 1)] = "S"; yard[(6, 2)] = "S"; yard[(6, 3)] = "W"
        for x in range(2, 6): yard[(x, 3)] = "W"
        yard[(1, 3)] = "S"; yard[(1, 4)] = "S"; yard[(1, 5)] = "E"    # down again and east
        yard[(2, 5)] = "E"; yard[(3, 5)] = "N"                        # a stub north that stops
        for y in range(1, 6): yard[(8, y)] = "N"                      # a run north on its own
        yard[(10, 2)] = "W"; yard[(10, 3)] = "S"; yard[(10, 4)] = "E"; yard[(10, 5)] = "N"   # one of each, alone
        yard[(12, 1)] = "S"; yard[(12, 2)] = "E"; yard[(13, 2)] = "N"; yard[(13, 1)] = "W"   # a ring
        yard[(12, 4)] = "E"; yard[(13, 4)] = "S"; yard[(13, 5)] = "W"; yard[(12, 5)] = "N"   # and one the other way
        for f in (0, 5, 10):
            lay(sheet, yard, f, 14, 6).save(os.path.join(look, f"conveyor-{f:02d}.png"))
        big = lay(sheet, yard, 3, 14, 6).crop((0, 0, 7 * TILE + 32, 4 * TILE + 32))
        big.resize((big.width * 2, big.height * 2), Image.LANCZOS).save(os.path.join(look, "conveyor-close.png"))
        Image.open(os.path.join(ROOT, "graphics", "icons", "conveyor.png")).resize((256, 256), Image.NEAREST).save(os.path.join(look, "conveyor-icon.png"))


if __name__ == "__main__":
    main(sys.argv[2] if len(sys.argv) > 2 and sys.argv[1] == "look" else None)
