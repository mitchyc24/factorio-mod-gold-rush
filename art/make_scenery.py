#!/usr/bin/env python3
"""Draws what stands about the country and the towns that is not a building or a train.

Usage: python3 art/make_scenery.py            every sheet, the icons and graphics/scenery.lua
       python3 art/make_scenery.py look DIR   also writes review pictures into DIR

Solid things are built from tubes, rods, balls and blocks with the baron's own kit (baron.py)
and drawn with the same light: the saguaros, prickly pears, dead trees, red rock pillars, the
wrecked wagon, skulls, the telegraph pole (four ways its arms can run), the street lamp (lit and
unlit), and three things a company works with: the steam drill (the game's burner mining drill),
the furnace (its stone furnace) and the crate (its wooden chest). Things that lie flat are
painted with cairo: sagebrush, prairie grass, flowers, stones, tumbleweeds, chimney smoke.

Unlike the rolling stock and the baron, these stand on the game's square tiles, so the ground
is not foreshortened: a tile north is 64 pixels up the picture and so is a tile of height.
Model units are tiles: x east, y south, z up.
"""
import math, os, random, sys

import cairo
from PIL import Image

import baron
from baron import Mesh, Fr, draw, turn

baron.CP = baron.SP = 1.0      # square tiles (see above); the view and the light stay as they were
baron.SIZE = 1.0

ROOT = baron.ROOT
OUT = os.path.join(ROOT, "graphics")
TILE = 64
SHADOW_ROOM = 360
LUA = []                        # lines of graphics/scenery.lua
PI = math.pi


def shade(c, f): return tuple(max(0.0, min(1.0, v * f)) for v in c)
def mix(a, b, t): return tuple(a[i] * (1 - t) + b[i] * t for i in range(3))
def rgb(h): return tuple(int(h[i:i + 2], 16) / 255 for i in (0, 2, 4))


WOOD = rgb("8a623c")
OLD_WOOD = rgb("7a6a58")
IRON = rgb("3a3a40")
RUST = rgb("6b4a3a")
BRASS = rgb("c9a23a")
BRICK = rgb("9a5140")
BONE = rgb("e6dfcc")


# ---------------------------------------------------------------------------- sheets

def cells_of(mesh_or_faces, w=640, h=768, ox=320, oy=600, shadow=True):
    faces = mesh_or_faces.faces if isinstance(mesh_or_faces, Mesh) else mesh_or_faces
    body = draw(faces, w, h, ox, oy, "full")
    sh = draw(faces, w + SHADOW_ROOM, h, ox, oy, "shadow") if shadow else None
    return body, sh, ox, oy


def pack(name, images, ox, oy, cols=None, extra=""):
    """Images that share an origin (ox, oy) into one sheet of equal cells; adds its Lua line."""
    boxes = [im.getbbox() or (ox, oy, ox + 2, oy + 2) for im in images]
    x0, y0 = min(b[0] for b in boxes), min(b[1] for b in boxes)
    x1, y1 = max(b[2] for b in boxes), max(b[3] for b in boxes)
    fw, fh = x1 - x0 + (x1 - x0) % 2, y1 - y0 + (y1 - y0) % 2
    cols = cols or len(images)
    rows = (len(images) + cols - 1) // cols
    sheet = Image.new("RGBA", (fw * cols, fh * rows), (0, 0, 0, 0))
    for i, im in enumerate(images):
        sheet.paste(im.crop((x0, y0, x0 + fw, y0 + fh)), ((i % cols) * fw, (i // cols) * fh))
    rel = f"entity/scenery/{name}.png"
    os.makedirs(os.path.join(OUT, "entity", "scenery"), exist_ok=True)
    sheet.save(os.path.join(OUT, rel), optimize=True)
    sx, sy = (x0 + fw / 2 - ox) / TILE, (y0 + fh / 2 - oy) / TILE
    LUA.append(f'  ["{name}"] = {{filename = "__GoldRush__/graphics/{rel}", width = {fw}, height = {fh}, count = {len(images)}, '
               f'line_length = {cols}, shift = {{{sx:.4f}, {sy:.4f}}}, scale = 0.5{extra}}},')
    return sheet


def solid(name, meshes, extra="", **room):
    """Variations of one solid thing: a sheet of bodies and a sheet of shadows."""
    done = [cells_of(m, **room) for m in meshes]
    ox, oy = done[0][2], done[0][3]
    sheet = pack(name, [d[0] for d in done], ox, oy, extra=extra)
    pack(name + "-shadow", [d[1] for d in done], ox, oy)
    return sheet, done


def icon(name, image):
    """A 64 pixel icon from a picture of the thing."""
    box = image.getbbox()
    im = image.crop(box)
    k = 60 / max(im.width, im.height)
    im = im.resize((max(1, round(im.width * k)), max(1, round(im.height * k))), Image.LANCZOS)
    out = Image.new("RGBA", (64, 64), (0, 0, 0, 0))
    out.alpha_composite(im, ((64 - im.width) // 2, (64 - im.height) // 2))
    out.save(os.path.join(OUT, "icons", name + ".png"))


def clad(m, fr, x0, x1, y0, y1, z0, z1, col, rnd, course=0.12, length=0.3, jitter=0.16, top=None, sides="nsew", bias=0.0):
    """A box whose walls are laid in courses (bricks, boards, stones), each a little different."""
    mid = fr.at(((x0 + x1) / 2, (y0 + y1) / 2, (z0 + z1) / 2))
    rows = max(1, round((z1 - z0) / course))

    def wall(a, b):
        l = math.hypot(b[0] - a[0], b[1] - a[1])
        n = max(1, round(l / length))
        for r in range(rows):
            za, zb = z0 + (z1 - z0) * r / rows, z0 + (z1 - z0) * (r + 1) / rows
            off = 0.5 if (r % 2 and n > 1) else 0.0
            edges = sorted(set([0.0, 1.0] + [min(1.0, max(0.0, (i + off) / n)) for i in range(n + 1)]))
            for e0, e1 in zip(edges, edges[1:]):
                if e1 - e0 < 1e-6:
                    continue
                p = lambda e, z: fr.at((a[0] + (b[0] - a[0]) * e, a[1] + (b[1] - a[1]) * e, z))
                m.face([p(e0, za), p(e1, za), p(e1, zb), p(e0, zb)], shade(col, 1 - jitter / 2 + jitter * rnd.random()), mid, bias)
    if "s" in sides: wall((x0, y1), (x1, y1))
    if "n" in sides: wall((x1, y0), (x0, y0))
    if "e" in sides: wall((x1, y1), (x1, y0))
    if "w" in sides: wall((x0, y0), (x0, y1))
    m.face([fr.at((x0, y0, z1)), fr.at((x1, y0, z1)), fr.at((x1, y1, z1)), fr.at((x0, y1, z1))], top or shade(col, 1.08), mid, bias)


# ---------------------------------------------------------------------------- the desert

def saguaro(seed):
    rnd = random.Random(seed)
    m = Mesh()
    g1, g2 = rgb("5c8a52"), rgb("3f6b40")
    ribs = lambda j, a, r0, r1: g1 if int(a / (2 * PI) * 12) % 2 == 0 else g2

    def column(base, h, r):
        rings = [(0, r * 0.82, r * 0.82, 0, 0), (h * 0.12, r, r, 0, 0), (h * 0.80, r, r, 0, 0),
                 (h * 0.92, r * 0.84, r * 0.84, 0, 0), (h, r * 0.42, r * 0.42, 0, 0)]
        m.tube(Fr(base), rings, ribs, n=12, caps=(False, True), cap_cols=(None, g1))
    height = rnd.uniform(2.5, 3.5)
    column((0, 0, 0), height, 0.20)
    for k in range(rnd.choice((1, 2, 2, 3))):
        a = rnd.choice((0.0, PI)) + rnd.uniform(-0.5, 0.5) if k < 2 else rnd.uniform(0, 2 * PI)
        if k == 1:
            a += PI
        z0 = height * rnd.uniform(0.28, 0.55)
        out, up = rnd.uniform(0.42, 0.62), height * rnd.uniform(0.25, 0.45)
        dx, dy = math.cos(a), math.sin(a) * 0.6
        p0, p1 = (dx * 0.12, dy * 0.12, z0), (dx * out, dy * out, z0 + 0.06)
        m.rod(p0, p1, 0.125, 0.125, g2, n=10, parts=2)
        m.ball(Fr(p1), 0.135, 0.135, 0.135, g2, n=10, m=5)
        column(p1, up, 0.125)
    for _ in range(rnd.randint(0, 3)):            # blossom on the crown
        a = rnd.uniform(0, 2 * PI)
        m.ball(Fr((0.07 * math.cos(a), 0.07 * math.sin(a), height + 0.01)), 0.035, 0.035, 0.03, rgb("f3efe0"), n=6, m=3, bias=0.02)
    return m


def prickly_pear(seed):
    rnd = random.Random(seed)
    m = Mesh()
    pads = [((rnd.uniform(-0.25, 0.25), rnd.uniform(-0.12, 0.12), 0.0), rnd.uniform(-0.5, 0.5)) for _ in range(rnd.randint(2, 3))]
    for base, yaw in pads:
        fr = Fr(base).turned("z", yaw)
        tops = [fr]
        for level in range(rnd.randint(1, 3)):
            nxt = []
            for parent in tops:
                for _ in range(rnd.randint(1, 2) if level else 1):
                    tilt = rnd.uniform(-0.55, 0.55) if level else rnd.uniform(-0.2, 0.2)
                    pad = parent.turned("y", tilt).turned("z", rnd.uniform(-0.6, 0.6))
                    s = 1.0 - 0.14 * level
                    col = mix(rgb("5f8f4f"), rgb("7fa95c"), rnd.random())
                    m.ball(pad.moved((0, 0, 0.21 * s)), 0.17 * s, 0.045, 0.22 * s, col, n=10, m=6)
                    top = pad.moved((0, 0, 0.40 * s))
                    nxt.append(top)
                    if rnd.random() < 0.5:
                        m.ball(top.moved((rnd.uniform(-0.08, 0.08), 0, 0.02)), 0.04, 0.04, 0.05, rgb("b3355a"), n=6, m=3, bias=0.02)
            tops = nxt
    return m


def snag(seed):
    """A dead tree, bleached by the sun."""
    rnd = random.Random(seed)
    m = Mesh()
    col = rgb("a79c8c")
    h = rnd.uniform(1.8, 2.6)
    lean = (rnd.uniform(-0.3, 0.3), rnd.uniform(-0.1, 0.1))
    top = (lean[0], lean[1], h)
    m.rod((0, 0, 0), (lean[0] * 0.5, lean[1] * 0.5, h * 0.55), 0.16, 0.10, shade(col, 0.9), n=8, parts=3)
    m.rod((lean[0] * 0.5, lean[1] * 0.5, h * 0.55), top, 0.10, 0.03, col, n=7, parts=3)
    for k in range(rnd.randint(2, 4)):
        t = rnd.uniform(0.35, 0.85)
        a = rnd.uniform(0, 2 * PI)
        p0 = (lean[0] * t * 0.9, lean[1] * t * 0.9, h * t)
        l = rnd.uniform(0.45, 0.9)
        p1 = (p0[0] + math.cos(a) * l, p0[1] + math.sin(a) * l * 0.6, p0[2] + l * rnd.uniform(0.3, 0.8))
        m.rod(p0, p1, 0.055, 0.02, shade(col, rnd.uniform(0.85, 1.05)), n=6, parts=2)
        if rnd.random() < 0.6:
            p2 = (p1[0] + math.cos(a + 0.8) * 0.3, p1[1] + math.sin(a + 0.8) * 0.2, p1[2] + 0.25)
            m.rod(p1, p2, 0.022, 0.01, col, n=5, parts=1)
    return m


def hoodoo(seed):
    """A pillar of red sandstone, banded, with a cap of harder rock."""
    rnd = random.Random(seed)
    m = Mesh()
    bands = [rgb("b85f3c"), rgb("cc7745"), rgb("a8523a"), rgb("d68c58"), rgb("c06a44")]
    for k in range(rnd.choice((1, 1, 2))):
        h = rnd.uniform(1.4, 2.8) * (1.0 if k == 0 else 0.6)
        r = rnd.uniform(0.42, 0.62) * (1.0 if k == 0 else 0.7)
        base = (0, 0, 0) if k == 0 else (rnd.choice((-1, 1)) * rnd.uniform(0.7, 1.0), rnd.uniform(-0.2, 0.3), 0)
        rings, z = [], 0.0
        while z < h:
            taper = 1 - 0.5 * (z / h) ** 1.4
            rr = r * taper * rnd.uniform(0.85, 1.15)
            rings.append((z, rr, rr * rnd.uniform(0.75, 0.95), rnd.uniform(-0.04, 0.04), rnd.uniform(-0.04, 0.04)))
            z += rnd.uniform(0.16, 0.34)
        neck = rings[-1][1]
        rings += [(h, neck * 0.9, neck * 0.8, 0, 0), (h + 0.02, neck * 1.9, neck * 1.6, 0.03, 0), (h + 0.26, neck * 1.7, neck * 1.4, 0.03, 0),
                  (h + 0.36, neck * 1.0, neck * 0.9, 0.02, 0)]
        tones = [shade(bands[rnd.randrange(len(bands))], rnd.uniform(0.92, 1.08)) for _ in rings]
        m.tube(Fr(base), rings, lambda j, a, r0, r1, tones=tones: shade(tones[j], 0.94 + 0.12 * math.sin(a * 3 + j)), n=11,
               caps=(False, True), cap_cols=(None, rgb("c98a5e")))
    for _ in range(rnd.randint(2, 5)):                # fallen blocks at its foot
        a, d = rnd.uniform(0, 2 * PI), rnd.uniform(0.6, 1.2)
        s = rnd.uniform(0.08, 0.2)
        m.ball(Fr((math.cos(a) * d, math.sin(a) * d * 0.7, s * 0.5)), s * 1.3, s, s * 0.7, shade(bands[rnd.randrange(5)], 0.95), n=7, m=4)
    return m


def skull(seed):
    """What the winter left of a buffalo."""
    rnd = random.Random(seed)
    m = Mesh()
    yaw = rnd.uniform(0, 2 * PI)
    fr = Fr((0, 0, 0)).turned("z", yaw)
    m.ball(fr.moved((0, 0.0, 0.09)), 0.13, 0.17, 0.09, BONE, n=10, m=5)                  # the brow
    m.ball(fr.moved((0, -0.22, 0.06)), 0.075, 0.16, 0.06, shade(BONE, 0.95), n=8, m=4)   # the muzzle
    for side in (-1, 1):
        a, b, c = fr.at((side * 0.11, 0.06, 0.11)), fr.at((side * 0.27, 0.05, 0.13)), fr.at((side * 0.33, -0.04, 0.24))
        m.rod(a, b, 0.04, 0.03, rgb("5c5046"), n=6, parts=1)
        m.rod(b, c, 0.03, 0.008, rgb("4a4038"), n=6, parts=1)
        m.ball(fr.moved((side * 0.06, -0.08, 0.10)), 0.028, 0.035, 0.02, rgb("3a332c"), n=6, m=3, bias=0.03)   # eye sockets
    if seed % 2 == 0:                                  # a few ribs lying by it
        for i in range(4):
            x = 0.42 + i * 0.10
            a, b, c = fr.at((x, 0.02, 0.02)), fr.at((x + 0.02, 0.16, 0.15)), fr.at((x + 0.04, 0.32, 0.02))
            m.rod(a, b, 0.016, 0.016, BONE, n=5, parts=1)
            m.rod(b, c, 0.016, 0.012, shade(BONE, 0.92), n=5, parts=1)
    return m


def wheel(m, fr, r, col, rim=IRON, spokes=10, missing=()):
    """A wagon wheel in the frame's own x-y plane."""
    m.ring(fr, -0.035, 0.035, r * 0.86, r, rim, n=18)
    m.tube(fr, [(-0.06, r * 0.16, r * 0.16, 0, 0), (0.06, r * 0.16, r * 0.16, 0, 0)], col, n=8)
    for k in range(spokes):
        if k in missing:
            continue
        a = 2 * PI * k / spokes
        m.rod(fr.at((math.cos(a) * r * 0.14, math.sin(a) * r * 0.14, 0)), fr.at((math.cos(a) * r * 0.87, math.sin(a) * r * 0.87, 0)),
              0.018, 0.016, col, n=4, parts=1)


def wagon_wreck(seed):
    """A prairie schooner that got no further: down on one axle, its cover gone from the hoops."""
    rnd = random.Random(seed)
    m = Mesh()
    yaw = rnd.uniform(-0.5, 0.5) + (PI if seed % 2 else 0)
    bed = Fr((0, 0, 0.42)).turned("z", yaw).turned("y", 0.20)
    wood = rgb("7d6248")
    clad(m, bed, -0.95, 0.95, -0.42, 0.42, 0.0, 0.34, wood, rnd, course=0.11, length=2.0, jitter=0.22, top=shade(wood, 0.55))
    for i in range(4):                                 # the bare hoops
        x = -0.8 + i * 0.53
        pts = [bed.at((x, 0.42 * math.cos(PI * k / 8), 0.34 + 0.62 * math.sin(PI * k / 8))) for k in range(9)]
        if i == 2 and seed % 2 == 0:
            pts = pts[:5]
        for a, b in zip(pts, pts[1:]):
            m.rod(a, b, 0.018, 0.018, rgb("b9a98c"), n=4, parts=1)
    tongue = (bed.at((0.95, 0, 0.05)), bed.at((1.9, 0.1, -0.33)))
    m.rod(tongue[0], tongue[1], 0.03, 0.025, shade(wood, 0.9), n=5, parts=2)
    upright = bed.moved((0.62, 0.5, -0.03)).turned("x", PI / 2)
    wheel(m, upright, 0.40, shade(wood, 1.1), missing=(2,))
    wheel(m, bed.moved((-0.60, 0.5, -0.03)).turned("x", PI / 2), 0.44, shade(wood, 1.1))
    wheel(m, bed.moved((0.62, -0.5, -0.03)).turned("x", PI / 2), 0.40, shade(wood, 1.1))
    flat = Fr((-0.9 * math.cos(yaw) - 0.9, 0.95, 0.05)).turned("z", rnd.uniform(0, 1))      # the fourth lies where it fell
    wheel(m, flat, 0.44, shade(wood, 1.0), missing=(1, 5, 6))
    return m


# ---------------------------------------------------------------------------- along the line and in town

POLE_H = 3.3


def telegraph_pole(way):
    """way 0: arms run east-west (for a line going north-south); 1: north-south; 2 and 3: the diagonals."""
    m = Mesh()
    col = rgb("6b5038")
    m.rod((0, 0, 0), (0, 0, POLE_H), 0.085, 0.062, col, n=8, parts=4)
    a = (0.0, PI / 2, PI / 4, -PI / 4)[way]
    dx, dy = math.cos(a), math.sin(a)
    for z, half in ((POLE_H - 0.28, 0.62), (POLE_H - 0.62, 0.46)):
        fr = Fr((0, 0, z)).turned("z", a)
        m.block(fr, -half, half, -0.035, 0.035, -0.04, 0.04, shade(col, 1.15))
        for s in (-1, -0.45, 0.45, 1):
            p = (dx * half * s * 0.92, dy * half * s * 0.92, z + 0.04)
            m.rod(p, (p[0], p[1], p[2] + 0.07), 0.012, 0.012, IRON, n=4, parts=1)
            m.ball(Fr((p[0], p[1], p[2] + 0.10)), 0.032, 0.032, 0.04, rgb("7fb8a8"), n=6, m=3, bias=0.01)
    m.rod((dx * 0.05, dy * 0.05, POLE_H - 0.9), (dx * 0.42, dy * 0.42, POLE_H - 0.62), 0.014, 0.014, IRON, n=4, parts=1)
    m.rod((-dx * 0.05, -dy * 0.05, POLE_H - 0.9), (-dx * 0.42, -dy * 0.42, POLE_H - 0.62), 0.014, 0.014, IRON, n=4, parts=1)
    return m


LAMP_H = 2.05


def street_lamp(lit):
    m = Mesh()
    post = rgb("2f3a33")
    m.tube(Fr((0, 0, 0)), [(0, 0.11, 0.11, 0, 0), (0.10, 0.10, 0.10, 0, 0), (0.22, 0.05, 0.05, 0, 0), (LAMP_H - 0.36, 0.035, 0.035, 0, 0),
                           (LAMP_H - 0.30, 0.07, 0.07, 0, 0)], post, n=8)
    m.rod((-0.2, 0, LAMP_H - 0.62), (0.2, 0, LAMP_H - 0.62), 0.016, 0.016, post, n=4, parts=1)      # the lamplighter's ladder rest
    glass = rgb("ffd77a") if lit else rgb("5d6a66")
    m.tube(Fr((0, 0, LAMP_H - 0.30)).turned("z", PI / 4), [(0, 0.075, 0.075, 0, 0), (0.24, 0.125, 0.125, 0, 0)],
           lambda j, a, r0, r1: glass if lit else shade(glass, 0.8 + 0.4 * (a < PI)), n=4, caps=(False, False))
    m.tube(Fr((0, 0, LAMP_H - 0.06)).turned("z", PI / 4), [(0, 0.15, 0.15, 0, 0), (0.09, 0.05, 0.05, 0, 0), (0.15, 0.02, 0.02, 0, 0)], post, n=4)
    for a in (PI / 4, 3 * PI / 4, 5 * PI / 4, 7 * PI / 4):
        m.rod((0.075 * math.cos(a), 0.075 * math.sin(a), LAMP_H - 0.30), (0.125 * math.cos(a), 0.125 * math.sin(a), LAMP_H - 0.06),
              0.008, 0.008, post, n=4, parts=1, bias=0.02)
    return m


# ---------------------------------------------------------------------------- a company's works

def steam_drill(t):
    """A churn drill under a timber derrick, driven by a small upright boiler. Its front (the side
    the ore comes out) is north. t runs 0 to 1 through one stroke of the bit and one spoke of
    the flywheel."""
    rnd = random.Random(7)
    m = Mesh()
    o = Fr((0, 0, 0))
    timber = rgb("8a6540")
    for x0, x1, y0, y1 in ((-0.82, 0.82, -0.82, -0.64), (-0.82, 0.82, 0.64, 0.82), (-0.82, -0.64, -0.64, 0.64), (0.64, 0.82, -0.64, 0.64)):
        m.block(o, x0, x1, y0, y1, 0, 0.13, shade(timber, 0.8 + 0.25 * rnd.random()), top=shade(timber, 1.1))
    m.block(o, -0.64, 0.64, -0.64, 0.64, 0, 0.03, rgb("5e4f3e"))                       # trodden earth and planks
    top, foot, zt = 0.13, 0.70, 2.0
    legs = [(sx * foot, sy * foot) for sx in (-1, 1) for sy in (-1, 1)]
    for lx, ly in legs:
        m.rod((lx, ly, 0.13), (lx / foot * top, ly / foot * top, zt), 0.058, 0.045, timber, n=6, parts=4)

    def at(lx, ly, z):
        k = (z - 0.13) / (zt - 0.13)
        return (lx + (lx / foot * top - lx) * k, ly + (ly / foot * top - ly) * k, z)
    for z in (0.85, 1.45):
        for (ax, ay), (bx, by) in (((-1, -1), (1, -1)), ((1, -1), (1, 1)), ((1, 1), (-1, 1)), ((-1, 1), (-1, -1))):
            m.rod(at(ax * foot, ay * foot, z), at(bx * foot, by * foot, z), 0.032, 0.032, shade(timber, 0.92), n=4, parts=1)
    for sx in (-1, 1):                                  # cross-braces on the two sides
        m.rod(at(sx * foot, -foot, 0.2), at(sx * foot, foot, 0.85), 0.024, 0.024, shade(timber, 0.85), n=4, parts=1)
        m.rod(at(sx * foot, foot, 0.2), at(sx * foot, -foot, 0.85), 0.024, 0.024, shade(timber, 0.85), n=4, parts=1)
    m.block(o, -0.19, 0.19, -0.19, 0.19, zt - 0.05, zt + 0.07, shade(timber, 1.05))
    crown = Fr((0, 0, zt + 0.2)).turned("y", PI / 2)
    m.ring(crown, -0.03, 0.03, 0.04, 0.13, IRON, n=12)
    # the string of tools: it is lifted slowly and dropped
    lift = (t / 0.72) if t < 0.72 else 1 - ((t - 0.72) / 0.28) ** 2
    bob = 0.34 * lift
    m.rod((0, 0, zt + 0.1), (0, 0, bob + 1.05), 0.012, 0.012, rgb("2a2622"), n=4, parts=1)
    m.rod((0, 0, bob + 1.05), (0, 0, bob + 0.38), 0.060, 0.060, IRON, n=7, parts=2)
    m.rod((0, 0, bob + 0.38), (0, 0, bob + 0.10), 0.075, 0.030, shade(IRON, 1.5), n=7, parts=1)
    m.tube(o, [(0.03, 0.15, 0.15, 0, 0), (0.20, 0.13, 0.13, 0, 0)], RUST, n=8, caps=(False, False), inside=rgb("1a1512"))
    # the boiler, in the south-east corner, and its stack
    bx, by = 0.40, 0.36
    boiler = Fr((bx, by, 0.13))
    m.tube(boiler, [(0, 0.27, 0.27, 0, 0), (0.80, 0.27, 0.27, 0, 0), (0.92, 0.22, 0.22, 0, 0), (0.98, 0.10, 0.10, 0, 0)],
           lambda j, a, r0, r1: BRASS if j == 0 and False else shade(IRON, 0.9 + 0.5 * (j == 1)), n=12)
    for z in (0.12, 0.70):
        m.tube(boiler, [(z, 0.278, 0.278, 0, 0), (z + 0.045, 0.278, 0.278, 0, 0)], BRASS, n=12, caps=(False, False), bias=0.01)
    m.rod((bx, by, 1.08), (bx, by, 1.66), 0.075, 0.075, shade(IRON, 0.8), n=8, parts=2)
    m.tube(Fr((bx, by, 1.66)), [(0, 0.075, 0.075, 0, 0), (0.09, 0.11, 0.11, 0, 0)], shade(IRON, 0.8), n=8, caps=(False, False), inside=rgb("120d0b"))
    m.block(Fr((bx, by + 0.27, 0.23)), -0.09, 0.09, -0.01, 0.02, 0, 0.15, rgb("ff9a3c"), bias=0.3)     # the fire door
    # the engine and its flywheel, in the south-west corner
    ex, ey = -0.42, 0.40
    m.block(o, ex - 0.17, ex + 0.17, ey - 0.16, ey + 0.10, 0.13, 0.52, shade(IRON, 1.25), top=shade(IRON, 1.6))
    fly = Fr((ex, ey + 0.17, 0.56)).turned("x", PI / 2)
    m.ring(fly, -0.03, 0.03, 0.25, 0.31, rgb("7a2f24"), n=18)
    for k in range(6):
        a = 2 * PI * (k + t) / 6
        m.rod(fly.at((0, 0, 0)), fly.at((math.cos(a) * 0.26, math.sin(a) * 0.26, 0)), 0.018, 0.016, rgb("7a2f24"), n=4, parts=1)
    m.ball(fly, 0.05, 0.05, 0.05, BRASS, n=6, m=3, bias=0.01)
    m.rod((bx - 0.2, by, 0.75), (ex + 0.1, ey, 0.48), 0.022, 0.022, rgb("9a6a3a"), n=5, parts=1)            # the steam pipe
    # the chute the ore comes down
    m.rod((-0.16, -0.30, 0.50), (-0.35, -1.02, 0.16), 0.15, 0.15, shade(timber, 1.1), n=4, parts=2, squash=0.35, front=(0, 0, 1))
    for s in (-1, 1):
        m.rod((-0.16 + s * 0.13, -0.30, 0.56), (-0.35 + s * 0.13, -1.02, 0.22), 0.022, 0.022, shade(timber, 0.8), n=4, parts=1)
    m.rod((-0.16, -0.30, 0.0), (-0.16, -0.30, 0.48), 0.03, 0.03, shade(timber, 0.9), n=4, parts=1)
    return m


DRILL_STACK = (0.40, 0.36, 1.78)       # the top of its smokestack, before turning


def furnace(rnd_seed=3):
    """A brick smelting furnace: a firebox under a brick crown, an arched mouth to the south, and
    a chimney behind."""
    rnd = random.Random(rnd_seed)
    m = Mesh()
    o = Fr((0, 0, 0))
    m.block(o, -0.86, 0.86, -0.80, 0.86, 0, 0.06, rgb("8d8474"), top=rgb("a39a88"))              # a stone footing
    clad(m, o, -0.76, 0.76, -0.72, 0.72, 0.06, 0.74, BRICK, rnd, course=0.115, length=0.26, top=rgb("6d5a50"))
    clad(m, o, -0.80, 0.80, -0.76, 0.76, 0.74, 0.82, shade(BRICK, 0.82), rnd, course=0.08, length=0.26, top=rgb("7a5e52"))
    # the crown: courses of brick drawn in to a flat top
    rings = [(0.82, 0.72, 0.68, 0, 0), (0.95, 0.66, 0.62, 0, 0), (1.07, 0.54, 0.51, 0, 0), (1.16, 0.38, 0.36, 0, 0), (1.20, 0.20, 0.19, 0, 0)]
    tones = [[shade(BRICK, 0.84 + 0.3 * rnd.random()) for _ in range(16)] for _ in rings]
    m.tube(o, rings, lambda j, a, r0, r1: tones[j][int(a / (2 * PI) * 16) % 16], n=16, caps=(False, True), cap_cols=(None, rgb("3a3634")))
    # the mouth: an arch on the south face
    arch = [(-0.27, 0.06)] + [(0.27 * math.cos(PI - PI * k / 8), 0.36 + 0.20 * math.sin(PI * k / 8)) for k in range(9)] + [(0.27, 0.06)]
    mid = (0, 0, 0.4)
    m.face([(x * 1.25, 0.722, 0.06 + (z - 0.06) * 1.16) for x, z in arch], shade(BRICK, 0.66), mid, 0.02)   # the arch's own bricks
    m.face([(x, 0.724, z) for x, z in arch], rgb("1c120c"), mid, 0.30)
    m.block(o, -0.36, 0.36, 0.72, 0.84, 0.06, 0.13, rgb("5a4a42"), top=rgb("77695c"))             # the hearth
    for z in (0.26, 0.62):                             # iron straps
        m.block(o, -0.775, 0.775, -0.735, 0.735, z, z + 0.035, IRON, bias=0.01)
    # the chimney at the north-east corner
    clad(m, o, 0.34, 0.68, -0.68, -0.34, 0.82, 1.96, shade(BRICK, 0.95), rnd, course=0.115, length=0.2, top=shade(BRICK, 0.7))
    clad(m, o, 0.30, 0.72, -0.72, -0.30, 1.96, 2.04, shade(BRICK, 0.8), rnd, course=0.08, length=0.22, top=shade(BRICK, 0.75))
    m.block(o, 0.40, 0.62, -0.62, -0.40, 2.04, 2.045, rgb("120d0b"), bias=0.05)
    return m


FURNACE_STACK = (0.51, -0.51, 2.08)
FURNACE_MOUTH = (0.0, 0.73, 0.30)


def furnace_fire(w, h, ox, oy, frames=8):
    """The fire in the furnace's mouth and its light on the ground, for the game to lay over the
    furnace while it burns."""
    rnd = random.Random(11)
    out = []
    px = lambda x, y, z: (ox + x * TILE, oy + (y - z) * TILE)
    for f in range(frames):
        s = cairo.ImageSurface(cairo.FORMAT_ARGB32, w, h)
        c = cairo.Context(s)
        # the light it throws on the hearth and the ground before it
        cx, cy = px(0, 1.0, 0)
        c.save(); c.translate(cx, cy); c.scale(1.0, 0.55)
        g = cairo.RadialGradient(0, 0, 4, 0, 0, 60)
        g.add_color_stop_rgba(0, 1.0, 0.62, 0.20, 0.42 + 0.08 * rnd.random()); g.add_color_stop_rgba(1, 1.0, 0.45, 0.10, 0.0)
        c.set_source(g); c.arc(0, 0, 60, 0, 7); c.fill(); c.restore()
        # the mouth itself
        pts = [(-0.25, 0.08)] + [(0.25 * math.cos(PI - PI * k / 8), 0.36 + 0.18 * math.sin(PI * k / 8)) for k in range(9)] + [(0.25, 0.08)]
        c.move_to(*px(pts[0][0], 0.724, pts[0][1]))
        for x, z in pts[1:]:
            c.line_to(*px(x, 0.724, z))
        c.close_path()
        mx, my = px(0, 0.724, 0.14)
        g = cairo.RadialGradient(mx, my, 2, mx, my - 6, 34)
        g.add_color_stop_rgba(0, 1.0, 0.95, 0.65, 1.0); g.add_color_stop_rgba(0.45, 1.0, 0.62, 0.18, 0.95); g.add_color_stop_rgba(1, 0.75, 0.2, 0.05, 0.85)
        c.set_source(g); c.fill_preserve(); c.clip()
        for _ in range(7):                             # tongues of flame
            fx = rnd.uniform(-0.2, 0.2)
            fh = rnd.uniform(0.12, 0.34)
            bx, by = px(fx, 0.724, 0.08)
            tx, ty = px(fx + rnd.uniform(-0.05, 0.05), 0.724, 0.08 + fh)
            c.move_to(bx - 5, by); c.curve_to(bx - 4, (by + ty) / 2, tx - 1, ty + 4, tx, ty)
            c.curve_to(tx + 1, ty + 4, bx + 4, (by + ty) / 2, bx + 5, by); c.close_path()
            c.set_source_rgba(1.0, 0.9, 0.5, 0.75); c.fill()
        s.flush()
        out.append(Image.frombuffer("RGBa", (w, h), bytes(s.get_data()), "raw", "BGRa", s.get_stride(), 1).convert("RGBA"))
    return out


def crate(seed=5):
    """The game's wooden chest: a packing crate, strapped with iron."""
    rnd = random.Random(seed)
    m = Mesh()
    o = Fr((0, 0, 0))
    wood = rgb("a47a4a")
    clad(m, o, -0.40, 0.40, -0.38, 0.38, 0.0, 0.60, wood, rnd, course=0.12, length=2.0, jitter=0.2, top=shade(wood, 1.12))
    for x in (-0.40, 0.33):                             # battens up the corners of the front
        m.block(o, x, x + 0.07, 0.38, 0.395, 0, 0.60, shade(wood, 0.72), bias=0.02)
    for y in (-0.38, 0.31):
        m.block(o, 0.40, 0.415, y, y + 0.07, 0, 0.60, shade(wood, 0.66), bias=0.02)
    for x in (-0.22, 0.22):                             # boards across the lid
        m.block(o, x - 0.04, x + 0.04, -0.38, 0.38, 0.60, 0.615, shade(wood, 0.8), bias=0.02)
    for z in (0.13, 0.45):
        m.block(o, -0.405, 0.405, -0.385, 0.385, z, z + 0.035, IRON, bias=0.03)
    m.block(o, -0.07, 0.07, 0.385, 0.40, 0.26, 0.36, BRASS, bias=0.04)                              # the hasp
    return m


# ---------------------------------------------------------------------------- things that lie flat

def canvas(w, h):
    s = cairo.ImageSurface(cairo.FORMAT_ARGB32, w, h)
    c = cairo.Context(s)
    c.set_antialias(cairo.ANTIALIAS_BEST)
    return s, c


def image_of(s):
    s.flush()
    return Image.frombuffer("RGBa", (s.get_width(), s.get_height()), bytes(s.get_data()), "raw", "BGRa", s.get_stride(), 1).convert("RGBA")


def ground_shadow(c, cx, cy, rx, ry, a=0.30):
    c.save(); c.translate(cx + rx * 0.35, cy); c.scale(rx, ry)
    g = cairo.RadialGradient(0, 0, 0.2, 0, 0, 1)
    g.add_color_stop_rgba(0, 0, 0, 0, a); g.add_color_stop_rgba(1, 0, 0, 0, 0)
    c.set_source(g); c.arc(0, 0, 1, 0, 7); c.fill(); c.restore()


def sagebrush(seed, w=112, h=96):
    rnd = random.Random(seed)
    s, c = canvas(w, h)
    cx, cy = w / 2, h - 26
    r = rnd.uniform(20, 30)
    ground_shadow(c, cx, cy + 4, r * 1.3, r * 0.45)
    for _ in range(9):                                 # stems
        a = rnd.uniform(-2.6, -0.5)
        c.move_to(cx + rnd.uniform(-4, 4), cy + 2)
        c.line_to(cx + math.cos(a) * r * 0.9, cy + math.sin(a) * r * 0.8)
        c.set_source_rgba(0.33, 0.27, 0.20, 0.9); c.set_line_width(1.6); c.stroke()
    clumps = []
    for _ in range(46):
        a, d = rnd.uniform(0, 2 * PI), rnd.random() ** 0.6
        x, y = cx + math.cos(a) * d * r, cy - r * 0.45 + math.sin(a) * d * r * 0.62
        clumps.append((y, x, rnd.uniform(3.5, 7.5)))
    for y, x, cr in sorted(clumps):
        lift = 1 - (y - (cy - r * 1.1)) / (r * 1.5)       # higher clumps catch more light
        col = mix((0.36, 0.42, 0.33), (0.66, 0.72, 0.60), max(0.0, min(1.0, lift)) * rnd.uniform(0.6, 1.0))
        c.save(); c.translate(x, y); c.rotate(rnd.uniform(0, PI)); c.scale(1.0, 0.7)
        c.arc(0, 0, cr, 0, 7); c.restore()
        c.set_source_rgba(col[0], col[1], col[2], 0.95); c.fill()
    return image_of(s), cx, cy


def tuft(seed, flowers=None, w=80, h=72):
    rnd = random.Random(seed)
    s, c = canvas(w, h)
    cx, cy = w / 2, h - 16
    ground_shadow(c, cx, cy + 1, 16, 5, 0.22)
    blades = []
    for _ in range(rnd.randint(22, 34)):
        a = rnd.gauss(-PI / 2, 0.55)
        l = rnd.uniform(12, 30)
        bx = cx + rnd.uniform(-7, 7)
        tx, ty = bx + math.cos(a) * l, cy + math.sin(a) * l
        blades.append((ty, bx, tx, a, l))
    for ty, bx, tx, a, l in sorted(blades):
        col = mix((0.52, 0.47, 0.24), (0.84, 0.76, 0.42), rnd.random())
        if flowers and rnd.random() < 0.3:
            col = mix(col, (0.45, 0.55, 0.28), 0.6)
        c.move_to(bx - 1.1, cy); c.curve_to(bx, cy - l * 0.5, tx - math.cos(a) * 3, ty + 4, tx, ty)
        c.curve_to(tx - math.cos(a) * 3, ty + 4, bx + 0.6, cy - l * 0.5, bx + 1.1, cy); c.close_path()
        c.set_source_rgba(col[0], col[1], col[2], 0.96); c.fill()
        if flowers and rnd.random() < 0.42:
            fc = flowers[rnd.randrange(len(flowers))]
            c.arc(tx, ty, rnd.uniform(1.8, 3.0), 0, 7); c.set_source_rgb(*fc); c.fill()
            c.arc(tx, ty, 0.9, 0, 7); c.set_source_rgb(*shade(fc, 1.4)); c.fill()
    return image_of(s), cx, cy


def stones(seed, w=112, h=80):
    rnd = random.Random(seed)
    s, c = canvas(w, h)
    cx, cy = w / 2, h / 2 + 6
    for _ in range(rnd.randint(3, 6)):
        x, y = cx + rnd.uniform(-34, 34), cy + rnd.uniform(-16, 16)
        r = rnd.uniform(4, 12)
        ground_shadow(c, x, y + r * 0.35, r * 1.2, r * 0.5, 0.35)
        col = mix((0.60, 0.42, 0.30), (0.78, 0.62, 0.46), rnd.random())
        pts = [(x + math.cos(2 * PI * k / 9) * r * rnd.uniform(0.75, 1.1), y + math.sin(2 * PI * k / 9) * r * 0.62 * rnd.uniform(0.75, 1.1)) for k in range(9)]
        c.move_to(*pts[0])
        for p in pts[1:]:
            c.line_to(*p)
        c.close_path()
        g = cairo.LinearGradient(x - r, y - r * 0.6, x + r, y + r * 0.6)
        g.add_color_stop_rgb(0, *shade(col, 1.2)); g.add_color_stop_rgb(1, *shade(col, 0.62))
        c.set_source(g); c.fill_preserve()
        c.set_source_rgba(0.2, 0.13, 0.1, 0.6); c.set_line_width(0.8); c.stroke()
    return image_of(s), cx, cy


def tumbleweed(turned, w=96, h=96, seed=4):
    """A ball of dry twigs. `turned` (0 to 1) rolls it over; every frame is the same weed."""
    rnd = random.Random(seed)
    s, c = canvas(w, h)
    cx, cy, r = w / 2, h / 2, 30
    c.translate(cx, cy); c.rotate(2 * PI * turned)
    for _ in range(70):
        a0, a1 = rnd.uniform(0, 2 * PI), rnd.uniform(0, 2 * PI)
        d0, d1 = rnd.uniform(0.2, 1.0) * r, rnd.uniform(0.5, 1.0) * r
        col = mix((0.48, 0.38, 0.24), (0.80, 0.70, 0.48), rnd.random())
        c.move_to(math.cos(a0) * d0, math.sin(a0) * d0)
        c.curve_to(math.cos(a0 + 0.9) * r * 0.9, math.sin(a0 + 0.9) * r * 0.9, math.cos(a1 - 0.9) * r * 0.9, math.sin(a1 - 0.9) * r * 0.9,
                   math.cos(a1) * d1, math.sin(a1) * d1)
        c.set_source_rgba(col[0], col[1], col[2], 0.9); c.set_line_width(rnd.uniform(0.8, 1.7)); c.stroke()
    return image_of(s)


def blob_shadow(w, h, rx, ry, a=0.42):
    s, c = canvas(w, h)
    ground_shadow(c, w / 2 - rx * 0.35, h / 2, rx, ry, a)
    return image_of(s)


def smoke_frames(frames=32, w=96, h=224):
    """A chimney's smoke, rising and thinning, as a loop: each puff takes the whole loop to climb
    and they follow one another, so the last picture runs into the first."""
    rnd = random.Random(21)
    puffs = [(k / 9 + rnd.uniform(-0.03, 0.03), rnd.uniform(-1, 1), rnd.uniform(0.8, 1.2)) for k in range(9)]
    out = []
    for f in range(frames):
        s, c = canvas(w, h)
        order = sorted(puffs, key=lambda p: -((f / frames + p[0]) % 1.0))
        for phase0, sway, size in order:
            ph = (f / frames + phase0) % 1.0
            y = h - 14 - ph ** 0.85 * (h - 46)
            x = w / 2 + 16 * ph + 9 * sway * ph + 3 * math.sin(2 * PI * (ph * 1.5 + sway))    # it leans with the wind
            r = (5 + 24 * ph ** 0.8) * size
            alpha = 0.55 * math.sin(PI * min(1.0, ph * 1.08) ** 0.45) ** 1.2 * (1 - ph) ** 0.6
            g = cairo.RadialGradient(x - r * 0.25, y - r * 0.25, r * 0.1, x, y, r)
            g.add_color_stop_rgba(0, 0.93, 0.92, 0.90, alpha); g.add_color_stop_rgba(0.65, 0.78, 0.77, 0.76, alpha * 0.7)
            g.add_color_stop_rgba(1, 0.70, 0.70, 0.70, 0.0)
            c.set_source(g); c.arc(x, y, r, 0, 7); c.fill()
        out.append(image_of(s))
    return out


# ---------------------------------------------------------------------------- making it all

def flat(name, drawn):
    """Variations of one flat thing: (image, x, y of the point that sits on the ground)."""
    w = max(d[0].width for d in drawn)
    h = max(d[0].height for d in drawn)
    cells = []
    for im, cx, cy in drawn:
        cell = Image.new("RGBA", (w * 2, h * 2), (0, 0, 0, 0))
        cell.alpha_composite(im, (round(w - cx), round(h - cy)))
        cells.append(cell)
    return pack(name, cells, w, h)


def main(look=None):
    os.makedirs(os.path.join(OUT, "icons"), exist_ok=True)
    made = {}
    made["saguaro"], _ = solid("saguaro", [saguaro(s) for s in (1, 2, 3, 5)], oy=640)
    made["prickly-pear"], _ = solid("prickly-pear", [prickly_pear(s) for s in (11, 12, 13)])
    made["snag"], _ = solid("snag", [snag(s) for s in (21, 22, 23)])
    made["hoodoo"], _ = solid("hoodoo", [hoodoo(s) for s in (31, 32, 33, 35)], oy=640)
    made["skull"], _ = solid("skull", [skull(s) for s in (41, 42, 43, 44)])
    made["wagon-wreck"], _ = solid("wagon-wreck", [wagon_wreck(s) for s in (51, 52)])
    made["telegraph-pole"], _ = solid("telegraph-pole", [telegraph_pole(way) for way in range(4)], oy=680)
    off, _ = solid("street-lamp", [street_lamp(False)])
    on, _ = solid("street-lamp-on", [street_lamp(True)])
    made["street-lamp"] = on
    made["crate"], _ = solid("crate", [crate()])

    # the steam drill: four ways it can face, eight pictures of each
    frames = 8
    bodies, shadows = [], []
    for d in range(4):
        for f in range(frames):
            b, s, ox, oy = cells_of(turn(steam_drill(f / frames).faces, d / 4), oy=640)
            bodies.append(b); shadows.append(s)
    made["steam-drill"] = pack("steam-drill", bodies, ox, oy, cols=frames)
    pack("steam-drill-shadow", shadows, ox, oy, cols=frames)
    stack = []
    for d in range(4):
        a = 2 * PI * d / 4
        x, y, z = DRILL_STACK
        stack.append((x * math.cos(a) - y * math.sin(a), x * math.sin(a) + y * math.cos(a) - z))
    LUA.append("  [\"steam-drill-smoke\"] = {" + ", ".join(f"{{{x:.3f}, {y:.3f}}}" for x, y in stack) + "},")

    body, shadow, ox, oy = cells_of(furnace(), oy=640)
    made["furnace"] = pack("furnace", [body], ox, oy)
    pack("furnace-shadow", [shadow], ox, oy)
    pack("furnace-fire", furnace_fire(640, 768, ox, oy), ox, oy, cols=8)
    LUA.append(f'  ["furnace-smoke"] = {{{FURNACE_STACK[0]:.3f}, {FURNACE_STACK[1] - FURNACE_STACK[2]:.3f}}},')
    LUA.append(f'  ["furnace-mouth"] = {{{FURNACE_MOUTH[0]:.3f}, {FURNACE_MOUTH[1] - FURNACE_MOUTH[2]:.3f}}},')

    made["sagebrush"] = flat("sagebrush", [sagebrush(s) for s in (61, 62, 63, 64)])
    made["grass-tuft"] = flat("grass-tuft", [tuft(s) for s in (71, 72, 73, 74)])
    lupine, poppy, sun = [rgb("5b63c9"), rgb("7d6fd6")], [rgb("f08a24"), rgb("f6a83a")], [rgb("f2d43a"), rgb("f7e27a")]
    made["flowers"] = flat("flowers", [tuft(81, lupine), tuft(82, poppy), tuft(83, sun), tuft(84, poppy + lupine)])
    made["stones"] = flat("stones", [stones(s) for s in (91, 92, 93)])
    weed = [tumbleweed(f / 8) for f in range(8)]
    made["tumbleweed"] = pack("tumbleweed", weed, 48, 48)
    pack("tumbleweed-shadow", [blob_shadow(128, 64, 30, 10)], 64, 32)
    smoke = smoke_frames()
    made["chimney-smoke"] = pack("chimney-smoke", smoke, 48, 224 - 14, cols=8)

    for name, key in (("saguaro", "saguaro"), ("telegraph-pole", "telegraph-pole"), ("street-lamp", "street-lamp")):
        sheet = made[key]
        n = {"saguaro": 4, "telegraph-pole": 4, "street-lamp": 1}[key]
        icon(name, sheet.crop((0, 0, sheet.width // n, sheet.height)))
    icon("steam-drill", made["steam-drill"].crop((0, made["steam-drill"].height // 4 * 2, made["steam-drill"].width // 8, made["steam-drill"].height // 4 * 3)))
    icon("furnace", made["furnace"])
    icon("crate", made["crate"])

    with open(os.path.join(OUT, "scenery.lua"), "w") as f:
        f.write("-- Generated by art/make_scenery.py. Do not edit by hand.\n-- count: how many pictures the sheet holds, line_length to a row.\nreturn {\n"
                + "\n".join(LUA) + "\n}\n")
    print(f"wrote {len(LUA)} entries")

    if look:
        os.makedirs(look, exist_ok=True)
        ground = (128, 112, 74, 255)
        for name, sheet in made.items():
            bg = Image.new("RGBA", sheet.size, ground)
            sh = os.path.join(OUT, "entity", "scenery", name + "-shadow.png")
            bg.alpha_composite(sheet)
            bg.save(os.path.join(look, name + ".png"))


if __name__ == "__main__":
    main(sys.argv[2] if len(sys.argv) > 2 and sys.argv[1] == "look" else None)
