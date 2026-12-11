#!/usr/bin/env python3
"""Draws the steam locomotives, the tender and the boxcar from every angle.

A tiny painter's-algorithm 3D renderer: each vehicle is built from boxes, cylinders and cones,
turned through DIRECTIONS angles and projected the way Factorio projects rolling stock.
Usage: python3 art/train3d.py [name ...]   (no names: everything)
Writes the sprite sheets, the icons and graphics/rolling-stock.lua (sizes used by data.lua).
Model units are tiles: x to the right, y towards the rear (the front is at -y), z up.

Every vehicle is drawn three times: the body, its ground shadow, and a paint mask (the last two
kept at half the size and drawn at twice the scale). The mask holds only the painted parts
(cab, wheels, tank sides), in shades of white, and the game multiplies it by the colour the
player picks for that engine or car. In the body sheet the painted parts are black, so the
paint looks the same whether the game lays it on solid or half see-through (it does both,
depending on where the colour came from).
"""
import math, os
import cairo
from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "graphics", "entity")
TILE = 64
DIRECTIONS = 64
PITCH = math.radians(45)
CP, SP = math.cos(PITCH), math.sin(PITCH)
VIEW = (0.0, -CP, -SP)                      # camera looks north and down
_l = (-0.50, 0.38, 0.78)
_n = math.sqrt(sum(v * v for v in _l))
LIGHT = tuple(v / _n for v in _l)           # sun from the west, a little from the south
SHADOW = (0.95, 0.30)                       # ground shadow offset per tile of height


def sub(a, b): return (a[0] - b[0], a[1] - b[1], a[2] - b[2])
def cross(a, b): return (a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0])
def dot(a, b): return a[0] * b[0] + a[1] * b[1] + a[2] * b[2]


def normal(pts):
    n = cross(sub(pts[1], pts[0]), sub(pts[2], pts[0]))
    l = math.sqrt(dot(n, n)) or 1.0
    return (n[0] / l, n[1] / l, n[2] / l)


class Solid:
    """A convex lump: faces are lists of points wound so the normal points outwards."""
    def __init__(self, bias=0.0):
        self.faces = []    # (points, colour, flat)
        self.bias = bias

    def face(self, pts, col, flat=False):
        self.faces.append((pts, col, flat))
        return self


def box(x0, x1, y0, y1, z0, z1, col, top=None, bias=0.0):
    s = Solid(bias)
    a, b, c, d = (x0, y0, z0), (x1, y0, z0), (x1, y1, z0), (x0, y1, z0)
    e, f, g, h = (x0, y0, z1), (x1, y0, z1), (x1, y1, z1), (x0, y1, z1)
    s.face([e, f, g, h], top or col)   # top
    s.face([a, b, f, e], col)          # front (-y)
    s.face([d, c, g, h], col)          # rear (+y)
    s.face([a, d, h, e], col)          # left (-x)
    s.face([b, c, g, f], col)          # right (+x)
    return fix(s)


def fix(s):
    """Re-wind every face so its normal points away from the solid's centre."""
    pts = [p for f in s.faces for p in f[0]]
    c = tuple(sum(p[i] for p in pts) / len(pts) for i in range(3))
    out = []
    for f, col, flat in s.faces:
        fc = tuple(sum(p[i] for p in f) / len(f) for i in range(3))
        if dot(normal(f), sub(fc, c)) < 0:
            f = f[::-1]
        out.append((f, col, flat))
    s.faces = out
    return s


def lathe(axis, c0, c1, r0, r1, col, cap0=None, cap1=None, n=20, bias=0.0, ends=True):
    """A cylinder or cone between two centres along one axis ('x', 'y' or 'z').
    ends=False leaves it open, for a band wrapped round something else."""
    s = Solid(bias)
    def ring(c, r):
        pts = []
        for i in range(n):
            a = 2 * math.pi * i / n
            u, v = math.cos(a) * r, math.sin(a) * r
            if axis == "y": pts.append((c[0] + u, c[1], c[2] + v))
            elif axis == "x": pts.append((c[0], c[1] + u, c[2] + v))
            else: pts.append((c[0] + u, c[1] + v, c[2]))
        return pts
    ra, rb = ring(c0, r0), ring(c1, r1)
    for i in range(n):
        j = (i + 1) % n
        s.face([ra[i], ra[j], rb[j], rb[i]], col)
    if ends:
        s.face(ra, cap0 or col)
        s.face(rb, cap1 or col)
    return fix(s)


def wedge(pts_bottom, pts_top, col, bias=0.0):
    """A prism between two matching polygons."""
    s = Solid(bias)
    n = len(pts_bottom)
    for i in range(n):
        j = (i + 1) % n
        s.face([pts_bottom[i], pts_bottom[j], pts_top[j], pts_top[i]], col)
    s.face(pts_bottom, col)
    s.face(pts_top, col)
    return fix(s)


def decal(solid, pts, col):
    """A flat patch (window, stripe) drawn on top of a solid, a hair proud of its face."""
    solid.face(pts, col, True)


def wheel(x, y, r, col, tyre, z=None, width=0.10):
    z = r if z is None else z
    side = 1 if x > 0 else -1
    s = lathe("x", (x - side * width, y, z), (x, y, z), r, r, tyre, n=18, bias=-0.3)
    out = x + side * 0.004
    def disc(rad, c, k=18):
        pts = [(out, y + math.cos(2 * math.pi * i / k) * rad, z + math.sin(2 * math.pi * i / k) * rad) for i in range(k)]
        decal(s, pts if side > 0 else pts[::-1], c)
    disc(r * 0.84, col)
    disc(r * 0.30, tyre)
    out += side * 0.004
    for i in range(6):   # spokes
        a = math.pi * i / 6
        dy, dz = math.cos(a) * r * 0.8, math.sin(a) * r * 0.8
        py, pz = -math.sin(a) * 0.022, math.cos(a) * 0.022
        pts = [(out, y - dy - py, z - dz - pz), (out, y + dy - py, z + dz - pz), (out, y + dy + py, z + dz + pz), (out, y - dy + py, z - dz + pz)]
        decal(s, pts, tyre)
    return fix_decals(s)


def fix_decals(s):
    """Decals keep the winding of the face they sit on: recompute it from the solid's centre."""
    body = [p for f in s.faces if not f[2] for p in f[0]]
    c = tuple(sum(p[i] for p in body) / len(body) for i in range(3))
    out = []
    for f, col, flat in s.faces:
        if flat:
            fc = tuple(sum(p[i] for p in f) / len(f) for i in range(3))
            if dot(normal(f), sub(fc, c)) < 0:
                f = f[::-1]
        out.append((f, col, flat))
    s.faces = out
    return s


# ---------------------------------------------------------------------------- models

IRON = (0.17, 0.18, 0.21)
SOOT = (0.09, 0.09, 0.10)
BRASS = (0.86, 0.66, 0.22)
ROOF = (0.20, 0.15, 0.12)
GLASS = (0.62, 0.78, 0.85)
COAL = (0.07, 0.07, 0.08)
STEEL = (0.45, 0.46, 0.48)
WOOD = (0.55, 0.38, 0.22)


class Paint(tuple):
    """A colour the player can change. Drawn in the body as given; drawn in the mask as white
    times `level`, so darker trim stays darker whatever the paint."""
    level = 1.0


def P(col, level=1.0):
    c = Paint(col)
    c.level = level
    return c


def paints(col):
    """The painted colours of a vehicle whose default paint is `col`."""
    return P(col), P(tuple(v * 0.8 for v in col), 0.8), P(tuple(v * 0.62 for v in col), 0.62)


def stack(m, kind, y, z0):
    if kind == "diamond":      # spark arrester, for wood and soft coal
        m.append(lathe("z", (0, y, z0), (0, y, z0 + 0.40), 0.15, 0.17, SOOT, n=16, bias=0.3))
        m.append(lathe("z", (0, y, z0 + 0.40), (0, y, z0 + 0.67), 0.17, 0.34, SOOT, n=16, bias=0.5))
        m.append(lathe("z", (0, y, z0 + 0.67), (0, y, z0 + 0.79), 0.34, 0.24, SOOT, cap1=(0.02, 0.02, 0.02), n=16, bias=0.7))
    elif kind == "balloon":    # the big funnel
        m.append(lathe("z", (0, y, z0), (0, y, z0 + 0.25), 0.16, 0.18, SOOT, n=16, bias=0.3))
        m.append(lathe("z", (0, y, z0 + 0.25), (0, y, z0 + 0.80), 0.18, 0.42, SOOT, cap1=(0.02, 0.02, 0.02), n=18, bias=0.6))
        m.append(lathe("z", (0, y, z0 + 0.80), (0, y, z0 + 0.84), 0.44, 0.44, BRASS, cap1=(0.02, 0.02, 0.02), n=18, bias=0.7))
    elif kind == "capped":     # a straight stack with a flared cap
        m.append(lathe("z", (0, y, z0), (0, y, z0 + 0.62), 0.15, 0.14, SOOT, n=16, bias=0.3))
        m.append(lathe("z", (0, y, z0 + 0.62), (0, y, z0 + 0.70), 0.14, 0.21, SOOT, n=16, bias=0.5))
        m.append(lathe("z", (0, y, z0 + 0.70), (0, y, z0 + 0.74), 0.21, 0.21, BRASS, cap1=(0.02, 0.02, 0.02), n=16, bias=0.7))
    else:                      # a short stovepipe
        m.append(lathe("z", (0, y, z0), (0, y, z0 + 0.42), 0.14, 0.14, SOOT, cap1=(0.02, 0.02, 0.02), n=14, bias=0.4))
        m.append(lathe("z", (0, y, z0 + 0.38), (0, y, z0 + 0.44), 0.17, 0.17, SOOT, cap1=(0.02, 0.02, 0.02), n=14, bias=0.6))


def dome(m, y, z0, r, h=0.27, col=BRASS):
    m.append(lathe("z", (0, y, z0), (0, y, z0 + h), r, r, col, n=16, bias=0.3))
    m.append(lathe("z", (0, y, z0 + h), (0, y, z0 + h + 0.10), r, r * 0.55, col, n=16, bias=0.5))


def cab(m, y0, y1, z1, paint, half=0.62, open_back=False):
    body, trim, _ = paint
    c = box(-half, half, y0, y1, 0.58, z1, body, bias=0.2)
    wz0, wz1 = z1 - 0.63, z1 - 0.16
    for side in (-1, 1):
        x = side * (half + 0.004)
        decal(c, [(x, y0 + 0.20, wz0), (x, y1 - 0.20, wz0), (x, y1 - 0.20, wz1), (x, y0 + 0.20, wz1)], GLASS)
        decal(c, [(x, y0 + 0.04, wz0 - 0.15), (x, y1 - 0.04, wz0 - 0.15), (x, y1 - 0.04, wz0 - 0.09), (x, y0 + 0.04, wz0 - 0.09)], BRASS)
    for x0, x1 in ((-half + 0.10, -0.16), (0.16, half - 0.10)):
        decal(c, [(x0, y0 - 0.004, z1 - 0.48), (x1, y0 - 0.004, z1 - 0.48), (x1, y0 - 0.004, z1 - 0.14), (x0, y0 - 0.004, z1 - 0.14)], GLASS)
    if open_back:
        decal(c, [(-half + 0.12, y1 + 0.004, 0.70), (half - 0.12, y1 + 0.004, 0.70), (half - 0.12, y1 + 0.004, z1 - 0.12), (-half + 0.12, y1 + 0.004, z1 - 0.12)], SOOT)
    m.append(fix_decals(c))
    m.append(box(-half - 0.10, half + 0.10, y0 - 0.18, y1 + 0.18, z1, z1 + 0.10, ROOF, top=(0.27, 0.21, 0.17), bias=0.6))


def engine(col, lead=(), lead_r=0.24, drivers=(-0.35, 0.75), drive_r=0.46, boiler_r=0.43, boiler_z=1.08, boiler_end=0.80,
           cab_y=(0.80, 2.00), cab_z=1.88, chimney="diamond", domes=((-1.25, 0.17), (-0.45, 0.20)), bell=0.25,
           pilot="cowcatcher", saddle=None, bunker=None, bands=(-1.7, -0.95, -0.2), firebox=None, jacket=IRON):
    """A steam engine. `col` is its default paint, used on the cab, the wheels and the pilot."""
    paint = paints(col)
    body, trim, dark = paint
    m = []
    # frame and running boards
    m.append(box(-0.50, 0.50, -2.55, 2.75, 0.42, 0.58, SOOT, bias=-0.2))
    m.append(box(-0.62, 0.62, -2.30, boiler_end, 0.58, 0.64, IRON, top=(0.24, 0.24, 0.27), bias=-0.1))
    if pilot == "cowcatcher":
        m.append(wedge([(-0.55, -2.55, 0.12), (0.55, -2.55, 0.12), (0.0, -3.0, 0.12)],
                       [(-0.50, -2.55, 0.60), (0.50, -2.55, 0.60), (0.0, -2.62, 0.60)], trim, bias=-0.2))
    else:   # a switchman's footboard
        m.append(box(-0.62, 0.62, -2.80, -2.55, 0.16, 0.24, WOOD, bias=-0.2))
        m.append(box(-0.56, 0.56, -2.62, -2.55, 0.24, 0.62, trim, bias=-0.2))
    for side in (-1, 1):
        x = side * 0.60
        for y in lead:
            m.append(wheel(x, y, lead_r, trim, SOOT))
        for y in drivers:
            m.append(wheel(x, y, drive_r, trim, SOOT))
        # steam cylinder and the rod along the drivers
        cy = (lead[0] + lead[-1]) / 2 if lead else drivers[0] - drive_r - 0.42
        m.append(lathe("y", (side * 0.66, cy - 0.30, 0.50), (side * 0.66, cy + 0.30, 0.50), 0.15, 0.15, IRON, cap0=BRASS, cap1=BRASS, n=12, bias=-0.1))
        m.append(box(side * 0.70 - 0.02, side * 0.70 + 0.02, cy + 0.30, drivers[-1] + 0.05, 0.42, 0.50, STEEL, bias=0.05))
    # boiler with its bands
    m.append(lathe("y", (0, -2.30, boiler_z), (0, boiler_end, boiler_z), boiler_r, boiler_r, jacket, n=24))
    for y in bands:
        m.append(lathe("y", (0, y, boiler_z), (0, y + 0.06, boiler_z), boiler_r + 0.015, boiler_r + 0.015, BRASS, n=24, bias=0.02, ends=False))
    if firebox:   # a wide firebox ahead of the cab
        m.append(box(-0.58, 0.58, firebox, boiler_end, 0.64, boiler_z + boiler_r * 0.75, jacket, top=(0.22, 0.22, 0.25), bias=0.1))
    # smokebox and its door
    m.append(lathe("y", (0, -2.56, boiler_z), (0, -2.30, boiler_z), boiler_r + 0.02, boiler_r + 0.02, SOOT, cap0=(0.22, 0.22, 0.24), n=24, bias=-0.02))
    m.append(lathe("y", (0, -2.60, boiler_z), (0, -2.56, boiler_z), boiler_r * 0.7, boiler_r * 0.7, (0.26, 0.26, 0.28), cap0=(0.30, 0.30, 0.33), n=18, bias=-0.03))
    top = boiler_z + boiler_r - 0.06
    # headlamp
    m.append(box(-0.15, 0.15, -2.62, -2.36, top + 0.10, top + 0.41, BRASS, bias=0.3))
    m.append(box(-0.11, 0.11, -2.66, -2.62, top + 0.14, top + 0.37, (1.0, 0.95, 0.75), bias=0.3))
    stack(m, chimney, -2.05, top)
    if saddle:    # a water tank that sits over the boiler like a saddle
        y0, y1 = saddle
        r = boiler_r + 0.12
        m.append(lathe("y", (0, y0, boiler_z), (0, y1, boiler_z), r, r, body, cap0=trim, cap1=trim, n=24, bias=0.05))
        m.append(box(-r, r, y0, y1, 0.64, boiler_z, body, bias=0.0))
        for y in (y0 + 0.06, y1 - 0.12):
            m.append(lathe("y", (0, y, boiler_z), (0, y + 0.06, boiler_z), r + 0.012, r + 0.012, BRASS, n=24, bias=0.07, ends=False))
        m.append(lathe("z", (0, (y0 + y1) / 2 + 0.45, boiler_z + r - 0.05), (0, (y0 + y1) / 2 + 0.45, boiler_z + r + 0.06), 0.16, 0.16, BRASS, n=12, bias=0.5))
        top = boiler_z + r - 0.06
    for y, r in domes:
        dome(m, y, top, r)
    if bell is not None:
        m.append(lathe("z", (0, bell, top + 0.05), (0, bell, top + 0.21), 0.10, 0.06, BRASS, n=10, bias=0.3))
    cab(m, cab_y[0], cab_y[1], cab_z, paint, open_back=bunker is not None)
    if bunker:    # coal carried on the engine itself
        y0, y1 = bunker
        m.append(box(-0.60, 0.60, y0, y1, 0.58, 1.30, body, top=COAL, bias=0.1))
        for i, (x, y) in enumerate(((-0.25, 0.3), (0.2, 0.55), (0.0, 0.42))):
            m.append(lathe("z", (x, y0 + (y1 - y0) * y, 1.28), (x, y0 + (y1 - y0) * y, 1.44), 0.26, 0.10, (0.10, 0.10, 0.11), n=7, bias=0.5))
    else:
        m.append(box(-0.55, 0.55, cab_y[1], 2.75, 0.58, 0.66, WOOD, bias=0.0))
    return m


def american():
    """4-4-0 American: the express engine. Tall drivers, a light boiler, a diamond stack."""
    return engine((0.62, 0.13, 0.10), lead=(-2.05, -1.55), drivers=(-0.35, 0.75), drive_r=0.46)


def switcher():
    """0-6-0 saddle tank: a small yard engine that carries its own water and coal."""
    return engine((0.16, 0.34, 0.20), drivers=(-1.25, -0.40, 0.45), drive_r=0.33, boiler_r=0.36, boiler_z=0.98,
                  cab_y=(0.80, 1.95), cab_z=1.78, chimney="stovepipe", domes=((-0.25, 0.15),), bell=None, pilot="footboard",
                  saddle=(-1.95, 0.55), bunker=(1.95, 2.70), bands=())


def consolidation():
    """2-8-0 Consolidation: the freight engine. Eight small drivers under a fat boiler."""
    return engine((0.14, 0.22, 0.42), lead=(-2.05,), lead_r=0.21, drivers=(-1.30, -0.58, 0.14, 0.86), drive_r=0.34,
                  boiler_r=0.49, boiler_z=1.14, boiler_end=1.00, cab_y=(1.00, 2.15), cab_z=1.98, chimney="capped",
                  domes=((-1.15, 0.19), (-0.15, 0.22)), bell=0.45, bands=(-1.75, -0.70, 0.35))


def mastodon():
    """4-8-0 Mastodon: the mountain engine. Big in every way, with a wide firebox and a balloon stack."""
    return engine((0.50, 0.33, 0.08), lead=(-2.12, -1.68), lead_r=0.20, drivers=(-1.00, -0.24, 0.52, 1.28), drive_r=0.37,
                  boiler_r=0.52, boiler_z=1.18, boiler_end=1.25, cab_y=(1.25, 2.35), cab_z=2.06, chimney="balloon",
                  domes=((-1.30, 0.19), (-0.55, 0.19), (0.20, 0.23)), bell=None, bands=(-1.80, -0.95, -0.10),
                  firebox=0.70, jacket=(0.15, 0.17, 0.22))


def trucks(m, col):
    """Two four-wheel trucks under a car."""
    for side in (-1, 1):
        for y in (-1.95, -1.25, 1.25, 1.95):
            m.append(wheel(side * 0.60, y, 0.27, col, SOOT))
        m.append(box(side * 0.56 - 0.03, side * 0.56 + 0.03, -2.30, -0.90, 0.30, 0.44, IRON, bias=-0.25))
        m.append(box(side * 0.56 - 0.03, side * 0.56 + 0.03, 0.90, 2.30, 0.30, 0.44, IRON, bias=-0.25))


def tender():
    body, trim, dark = paints((0.13, 0.25, 0.19))
    m = []
    m.append(box(-0.50, 0.50, -2.70, 2.70, 0.42, 0.58, SOOT, bias=-0.2))
    trucks(m, (0.62, 0.13, 0.10))
    tank = box(-0.62, 0.62, -2.45, 2.45, 0.58, 1.42, body, top=dark, bias=0.0)
    for side in (-1, 1):
        x = side * 0.624
        decal(tank, [(x, -2.35, 1.22), (x, 2.35, 1.22), (x, 2.35, 1.28), (x, -2.35, 1.28)], BRASS)
        decal(tank, [(x, -2.35, 0.70), (x, 2.35, 0.70), (x, 2.35, 0.74), (x, -2.35, 0.74)], BRASS)
        decal(tank, [(x, -0.55, 0.86), (x, 0.55, 0.86), (x, 0.55, 1.12), (x, -0.55, 1.12)], (0.80, 0.62, 0.22))
        decal(tank, [(x + side * 0.002, -0.50, 0.89), (x + side * 0.002, 0.50, 0.89), (x + side * 0.002, 0.50, 1.09), (x + side * 0.002, -0.50, 1.09)], body)
    m.append(fix_decals(tank))
    # coal bunker rim and the heap
    m.append(box(-0.66, 0.66, -2.45, 0.60, 1.42, 1.60, body, top=COAL, bias=0.3))
    heap = [(-0.30, -1.90, 0.20), (0.25, -1.55, 0.26), (-0.20, -1.05, 0.30), (0.28, -0.75, 0.22), (-0.28, -0.35, 0.24),
            (0.20, -0.10, 0.18), (0.0, -1.35, 0.34), (-0.36, -1.45, 0.16), (0.36, -1.15, 0.14), (0.05, 0.25, 0.12)]
    for i, (x, y, h) in enumerate(heap):
        r = 0.30 + 0.05 * (i % 3)
        m.append(lathe("z", (x, y, 1.58), (x, y, 1.58 + h), r, r * 0.35, (0.10 + 0.02 * (i % 2), 0.10, 0.11), cap1=(0.16, 0.16, 0.18), n=7, bias=0.5))
    # water tank deck and filler hatch
    m.append(box(-0.60, 0.60, 0.60, 2.45, 1.42, 1.50, body, top=trim, bias=0.3))
    m.append(lathe("z", (0, 1.55, 1.50), (0, 1.55, 1.62), 0.22, 0.22, BRASS, n=14, bias=0.6))
    return m


def boxcar():
    """A wooden boxcar: plank sides, a sliding door each side, a roof walk and a brake wheel."""
    body, trim, dark = paints((0.48, 0.20, 0.13))
    m = []
    m.append(box(-0.50, 0.50, -2.70, 2.70, 0.42, 0.58, SOOT, bias=-0.2))
    trucks(m, IRON)
    car = box(-0.64, 0.64, -2.50, 2.50, 0.58, 1.78, body, bias=0.0)
    for side in (-1, 1):
        x = side * 0.644
        for i in range(1, 20):     # the gaps between the planks
            y = -2.50 + i * 0.25
            decal(car, [(x, y - 0.012, 0.62), (x, y + 0.012, 0.62), (x, y + 0.012, 1.74), (x, y - 0.012, 1.74)], dark)
        x2 = side * 0.648
        decal(car, [(x2, -0.62, 0.62), (x2, 0.62, 0.62), (x2, 0.62, 1.70), (x2, -0.62, 1.70)], trim)     # the door
        x3 = side * 0.652
        for y0, y1 in ((-0.62, -0.56), (0.56, 0.62), (-0.03, 0.03)):
            decal(car, [(x3, y0, 0.62), (x3, y1, 0.62), (x3, y1, 1.70), (x3, y0, 1.70)], dark)
        decal(car, [(x3, -0.70, 1.70), (x3, 1.90, 1.70), (x3, 1.90, 1.75), (x3, -0.70, 1.75)], STEEL)   # door rail
        decal(car, [(x3, -0.10, 1.05), (x3, 0.10, 1.05), (x3, 0.10, 1.11), (x3, -0.10, 1.11)], STEEL)   # hasp
    for y in (-2.504, 2.504):      # end boards
        for i in range(1, 5):
            xx = -0.64 + i * 0.256
            decal(car, [(xx - 0.012, y, 0.62), (xx + 0.012, y, 0.62), (xx + 0.012, y, 1.74), (xx - 0.012, y, 1.74)], dark)
    m.append(fix_decals(car))
    # a low peaked roof, the walk along its ridge and the brake wheel
    m.append(wedge([(-0.70, -2.58, 1.78), (0.70, -2.58, 1.78), (0.70, 2.58, 1.78), (-0.70, 2.58, 1.78)],
                   [(-0.06, -2.58, 1.96), (0.06, -2.58, 1.96), (0.06, 2.58, 1.96), (-0.06, 2.58, 1.96)], ROOF, bias=0.5))
    m.append(box(-0.14, 0.14, -2.45, 2.45, 1.96, 2.00, WOOD, top=(0.62, 0.45, 0.28), bias=0.8))
    m.append(lathe("z", (0.40, 2.38, 1.96), (0.40, 2.38, 2.18), 0.02, 0.02, IRON, n=6, bias=0.8))
    m.append(lathe("z", (0.40, 2.38, 2.18), (0.40, 2.38, 2.21), 0.14, 0.14, IRON, n=12, bias=0.9))
    return m


def ore_car():
    """A gondola for ore and coal: low plank sides braced with iron, open on top, heaped full."""
    body, trim, dark = paints((0.25, 0.27, 0.31))
    m = []
    m.append(box(-0.50, 0.50, -2.70, 2.70, 0.42, 0.58, SOOT, bias=-0.2))
    trucks(m, IRON)
    ore = (0.36, 0.27, 0.21)
    tub = box(-0.66, 0.66, -2.50, 2.50, 0.58, 1.26, body, top=ore, bias=0.0)
    for side in (-1, 1):
        x = side * 0.664
        for z in (0.80, 1.02):            # the gaps between the three planks
            decal(tub, [(x, -2.50, z - 0.012), (x, 2.50, z - 0.012), (x, 2.50, z + 0.012), (x, -2.50, z + 0.012)], dark)
        x2 = side * 0.668
        for i in range(9):                # iron stakes
            y = -2.40 + i * 0.60
            decal(tub, [(x2, y - 0.04, 0.60), (x2, y + 0.04, 0.60), (x2, y + 0.04, 1.26), (x2, y - 0.04, 1.26)], trim)
        decal(tub, [(x2, -2.50, 1.20), (x2, 2.50, 1.20), (x2, 2.50, 1.26), (x2, -2.50, 1.26)], STEEL)    # the top rail
    for y in (-2.504, 2.504):
        for xx in (-0.40, 0.0, 0.40):
            decal(tub, [(xx - 0.04, y, 0.60), (xx + 0.04, y, 0.60), (xx + 0.04, y, 1.26), (xx - 0.04, y, 1.26)], trim)
    m.append(fix_decals(tub))
    # the rim of the tub, so the load sits inside it
    for x0, x1 in ((-0.66, -0.60), (0.60, 0.66)):
        m.append(box(x0, x1, -2.50, 2.50, 1.26, 1.32, body, bias=0.2))
    for y0, y1 in ((-2.50, -2.44), (2.44, 2.50)):
        m.append(box(-0.60, 0.60, y0, y1, 1.26, 1.32, body, bias=0.2))
    # the load: a ridge of lumps, rust and grey
    lumps = [(-0.28, -2.05, 0.26), (0.24, -1.80, 0.30), (-0.10, -1.45, 0.38), (0.30, -1.15, 0.28), (-0.30, -0.85, 0.30),
             (0.10, -0.55, 0.40), (-0.22, -0.20, 0.34), (0.28, 0.10, 0.30), (-0.05, 0.42, 0.42), (-0.32, 0.75, 0.28),
             (0.26, 1.00, 0.32), (-0.12, 1.32, 0.38), (0.30, 1.62, 0.26), (-0.28, 1.90, 0.28), (0.12, 2.12, 0.22)]
    shades = ((0.40, 0.29, 0.22), (0.33, 0.30, 0.29), (0.46, 0.33, 0.22))
    for i, (x, y, h) in enumerate(lumps):
        r = 0.30 + 0.04 * (i % 3)
        col = shades[i % 3]
        m.append(lathe("z", (x, y, 1.24), (x, y, 1.24 + h), r, r * 0.35, col, cap1=tuple(v * 1.25 for v in col), n=7, bias=0.5))
    # brake staff and wheel
    m.append(lathe("z", (0.44, 2.58, 0.58), (0.44, 2.58, 1.60), 0.02, 0.02, IRON, n=6, bias=0.8))
    m.append(lathe("z", (0.44, 2.58, 1.60), (0.44, 2.58, 1.63), 0.14, 0.14, IRON, n=12, bias=0.9))
    return m


def express_car():
    """An express car: a light varnished car with windows, a baggage door and a clerestory roof."""
    body, trim, dark = paints((0.74, 0.53, 0.15))
    m = []
    m.append(box(-0.50, 0.50, -2.70, 2.70, 0.42, 0.58, SOOT, bias=-0.2))
    trucks(m, IRON)
    car = box(-0.62, 0.62, -2.40, 2.40, 0.58, 1.70, body, bias=0.0)
    for side in (-1, 1):
        x = side * 0.624
        decal(car, [(x, -2.40, 0.62), (x, 2.40, 0.62), (x, 2.40, 0.98), (x, -2.40, 0.98)], trim)           # the lower panel
        decal(car, [(x, -2.40, 0.98), (x, 2.40, 0.98), (x, 2.40, 1.03), (x, -2.40, 1.03)], dark)           # belt rail
        decal(car, [(x, -2.40, 1.52), (x, 2.40, 1.52), (x, 2.40, 1.66), (x, -2.40, 1.66)], dark)           # letterboard
        x2 = side * 0.628
        decal(car, [(x2, -1.20, 1.555), (x2, 1.20, 1.555), (x2, 1.20, 1.625), (x2, -1.20, 1.625)], BRASS)  # gilt lettering
        for y in (-2.05, -1.55, -1.05, 1.05, 1.55, 2.05):                                                 # windows
            decal(car, [(x2, y - 0.17, 1.10), (x2, y + 0.17, 1.10), (x2, y + 0.17, 1.46), (x2, y - 0.17, 1.46)], dark)
            x3 = side * 0.632
            decal(car, [(x3, y - 0.13, 1.14), (x3, y + 0.13, 1.14), (x3, y + 0.13, 1.42), (x3, y - 0.13, 1.42)], GLASS)
        decal(car, [(x2, -0.50, 0.64), (x2, 0.50, 0.64), (x2, 0.50, 1.48), (x2, -0.50, 1.48)], dark)       # baggage door
        x3 = side * 0.632
        decal(car, [(x3, -0.44, 0.68), (x3, -0.03, 0.68), (x3, -0.03, 1.44), (x3, -0.44, 1.44)], trim)
        decal(car, [(x3, 0.03, 0.68), (x3, 0.44, 0.68), (x3, 0.44, 1.44), (x3, 0.03, 1.44)], trim)
        decal(car, [(side * 0.636, -0.12, 1.02), (side * 0.636, 0.12, 1.02), (side * 0.636, 0.12, 1.07), (side * 0.636, -0.12, 1.07)], BRASS)
    for y in (-2.404, 2.404):      # an end door
        decal(car, [(-0.20, y, 0.62), (0.20, y, 0.62), (0.20, y, 1.50), (-0.20, y, 1.50)], dark)
        decal(car, [(-0.12, y * 1.001, 1.08), (0.12, y * 1.001, 1.08), (0.12, y * 1.001, 1.42), (-0.12, y * 1.001, 1.42)], GLASS)
    m.append(fix_decals(car))
    # open platforms at each end, with a railing
    for y0, y1, yr in ((-2.70, -2.40, -2.68), (2.40, 2.70, 2.68)):
        m.append(box(-0.56, 0.56, y0, y1, 0.58, 0.63, WOOD, bias=0.0))
        for x in (-0.54, 0.54):
            m.append(box(x - 0.015, x + 0.015, yr - 0.015, yr + 0.015, 0.63, 1.05, IRON, bias=0.1))
        m.append(box(-0.54, 0.54, yr - 0.015, yr + 0.015, 1.02, 1.05, BRASS, bias=0.15))
    # the roof: a low deck with a raised clerestory along the middle
    m.append(box(-0.70, 0.70, -2.72, 2.72, 1.70, 1.77, ROOF, top=(0.26, 0.20, 0.16), bias=0.5))
    lantern = box(-0.34, 0.34, -2.30, 2.30, 1.77, 1.93, trim, bias=0.6)
    for side in (-1, 1):
        x = side * 0.344
        for i in range(8):
            y = -1.96 + i * 0.56
            decal(lantern, [(x, y - 0.16, 1.81), (x, y + 0.16, 1.81), (x, y + 0.16, 1.90), (x, y - 0.16, 1.90)], GLASS)
    m.append(fix_decals(lantern))
    m.append(box(-0.40, 0.40, -2.38, 2.38, 1.93, 1.98, ROOF, top=(0.36, 0.29, 0.23), bias=0.8))
    return m


VEHICLES = {
    "steam-locomotive": american,
    "switcher": switcher,
    "consolidation": consolidation,
    "mastodon": mastodon,
    "tender": tender,
    "boxcar": boxcar,
    "ore-car": ore_car,
    "express-car": express_car,
}


# ---------------------------------------------------------------------------- rendering

def rotate(p, ca, sa):
    return (p[0] * ca - p[1] * sa, p[0] * sa + p[1] * ca, p[2])


def project(p, ox, oy):
    return (ox + p[0] * TILE, oy + (p[1] * CP - p[2] * SP) * TILE)


def draw_frame(c, model, orient, ox, oy, mode="full"):
    """mode: "full" (everything in its own colour, for icons), "body" (painted parts black) or
    "mask" (only the painted parts, in white)."""
    a = 2 * math.pi * orient
    ca, sa = math.cos(a), math.sin(a)
    solids = []
    for s in model:
        faces = [([rotate(p, ca, sa) for p in pts], col, flat) for pts, col, flat in s.faces]
        allp = [p for f in faces if not f[2] for p in f[0]]
        cy = sum(p[1] for p in allp) / len(allp)
        cz = sum(p[2] for p in allp) / len(allp)
        solids.append((cy * CP + cz * SP + s.bias, faces))
    solids.sort(key=lambda t: t[0])
    for _, faces in solids:
        vis = []
        for pts, col, flat in faces:
            n = normal(pts)
            if dot(n, VIEW) >= -1e-6:
                continue
            depth = sum(dot(p, VIEW) for p in pts) / len(pts)
            vis.append((flat, -depth, pts, col, n))
        vis.sort(key=lambda t: (t[0], t[1]))
        for flat, _, pts, col, n in vis:
            lit = 0.42 + 0.72 * max(0.0, dot(n, LIGHT))
            pp = [project(p, ox, oy) for p in pts]
            c.move_to(*pp[0])
            for q in pp[1:]:
                c.line_to(*q)
            c.close_path()
            if mode == "mask":
                # Painted faces in white; everything else rubs out whatever it covers.
                if isinstance(col, Paint):
                    g = min(1.0, col.level * lit)
                    c.set_operator(cairo.OPERATOR_OVER)
                    c.set_source_rgb(g, g, g)
                else:
                    c.set_operator(cairo.OPERATOR_CLEAR)
            elif mode == "body" and isinstance(col, Paint):
                c.set_source_rgb(0.02, 0.02, 0.02)
            else:
                c.set_source_rgb(*(min(1.0, v * lit) for v in col))
            c.fill_preserve()
            c.set_line_width(0.7)
            c.stroke()
    c.set_operator(cairo.OPERATOR_OVER)


def draw_shadow(c, model, orient, ox, oy):
    a = 2 * math.pi * orient
    ca, sa = math.cos(a), math.sin(a)
    c.push_group()
    c.set_source_rgb(0, 0, 0)
    for s in model:
        for pts, _, flat in s.faces:
            if flat:
                continue
            pp = []
            for p in pts:
                r = rotate(p, ca, sa)
                pp.append((ox + (r[0] + r[2] * SHADOW[0]) * TILE, oy + (r[1] + r[2] * SHADOW[1]) * CP * TILE))
            c.move_to(*pp[0])
            for q in pp[1:]:
                c.line_to(*q)
            c.close_path()
            c.fill()
    c.pop_group_to_source()
    c.paint_with_alpha(0.5)


def sheets(name, model, fw, fh, ox, oy, line, lines, kind="body", half=False):
    """With half, each file is drawn full size and saved at half the size (an exact 2x2 average),
    for the game to draw at scale 1: it takes a quarter of the memory. A soft shadow loses nothing;
    the paint mask only lays a colour over parts that are black in the body sheet, and drawn over
    the body at the game's zoom it can't be told from a full-size one (art/README.md)."""
    per_file = line * lines
    files = []
    for start in range(0, DIRECTIONS, per_file):
        surf = cairo.ImageSurface(cairo.FORMAT_ARGB32, fw * line, fh * lines)
        c = cairo.Context(surf)
        for i in range(start, min(start + per_file, DIRECTIONS)):
            k = i - start
            c.save()
            c.rectangle((k % line) * fw, (k // line) * fh, fw, fh)
            c.clip()
            c.translate((k % line) * fw, (k // line) * fh)
            if kind == "shadow":
                draw_shadow(c, model, i / DIRECTIONS, ox, oy)
            else:
                draw_frame(c, model, i / DIRECTIONS, ox, oy, mode=kind)
            c.restore()
        rel = f"entity/{name}-{len(files) + 1}.png"
        if half:
            surf.flush()
            im = Image.frombuffer("RGBa", (surf.get_width(), surf.get_height()), bytes(surf.get_data()), "raw", "BGRa",
                                  surf.get_stride(), 1)
            im.reduce(2).convert("RGBA").save(os.path.join(ROOT, "graphics", rel), optimize=True)
        else:
            surf.write_to_png(os.path.join(ROOT, "graphics", rel))
        files.append(rel)
    k = 2 if half else 1
    return dict(files=files, width=fw // k, height=fh // k, line_length=line, lines_per_file=lines, direction_count=DIRECTIONS,
                shift=((fw / 2 - ox) / TILE, (fh / 2 - oy) / TILE), scale=0.5 * k)


def icon(name, model):
    """A 64 px icon: the vehicle seen from the side."""
    big = cairo.ImageSurface(cairo.FORMAT_ARGB32, 480, 448)
    draw_frame(cairo.Context(big), model, 0.25, 240, 262)
    s = cairo.ImageSurface(cairo.FORMAT_ARGB32, 64, 64)
    c = cairo.Context(s)
    k = 62 / 400
    c.translate(32 - 240 * k, 34 - 215 * k)
    c.scale(k, k)
    c.set_source_surface(big, 0, 0)
    c.get_source().set_filter(cairo.FILTER_BEST)
    c.paint()
    s.write_to_png(os.path.join(ROOT, "graphics", "icons", name + ".png"))


def default_paint(model):
    for s in model:
        for _, col, _ in s.faces:
            if isinstance(col, Paint) and col.level == 1.0:
                return tuple(col)
    return (1.0, 1.0, 1.0)


def entry(key, m):
    files = ", ".join(f'"__GoldRush__/graphics/{f}"' for f in m["files"])
    return (f'  ["{key}"] = {{filenames = {{{files}}}, width = {m["width"]}, height = {m["height"]}, '
            f'line_length = {m["line_length"]}, lines_per_file = {m["lines_per_file"]}, direction_count = {m["direction_count"]}, '
            f'shift = {{{m["shift"][0]:.4f}, {m["shift"][1]:.4f}}}, scale = {m.get("scale", 0.5):g}}},')


def main():
    import sys
    os.makedirs(OUT, exist_ok=True)
    os.makedirs(os.path.join(ROOT, "graphics", "icons"), exist_ok=True)
    only = set(sys.argv[1:])
    lines = ["-- Generated by art/train3d.py. Do not edit by hand.", "return {"]
    for name, build in VEHICLES.items():
        model = build()
        if not only or name in only:
            body = sheets(name, model, 480, 448, 240, 262, 8, 4)
            mask = sheets(name + "-mask", model, 480, 448, 240, 262, 8, 8, kind="mask", half=True)
            shadow = sheets(name + "-shadow", model, 608, 384, 240, 192, 8, 8, kind="shadow", half=True)
            icon(name, model)
            print("rendered", name)
        else:   # sizes only; the files are already there
            body = dict(files=[f"entity/{name}-{i}.png" for i in (1, 2)], width=480, height=448, line_length=8, lines_per_file=4,
                        direction_count=DIRECTIONS, shift=((480 / 2 - 240) / TILE, (448 / 2 - 262) / TILE))
            mask = dict(body, files=[f"entity/{name}-mask-1.png"], width=240, height=224, lines_per_file=8, scale=1.0)
            shadow = dict(files=[f"entity/{name}-shadow-1.png"], width=304, height=192, line_length=8, lines_per_file=8,
                          direction_count=DIRECTIONS, shift=((608 / 2 - 240) / TILE, (384 / 2 - 192) / TILE), scale=1.0)
        lines.append(entry(name, body))
        lines.append(entry(name + "-mask", mask))
        lines.append(entry(name + "-shadow", shadow))
        r, g, b = default_paint(model)
        lines.append(f'  ["{name}-paint"] = {{r = {r:.2f}, g = {g:.2f}, b = {b:.2f}, a = 1}},')
    lines.append("}")
    with open(os.path.join(ROOT, "graphics", "rolling-stock.lua"), "w") as f:
        f.write("\n".join(lines) + "\n")


if __name__ == "__main__":
    main()
