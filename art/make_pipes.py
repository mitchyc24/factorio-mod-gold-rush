#!/usr/bin/env python3
"""Water: the pipe, the pipe that goes underground, the caps on an open pipe end, and the pump.

Usage: python3 art/make_pipes.py            writes graphics/entity/pipes/, three icons and graphics/pipes.lua
       python3 art/make_pipes.py look DIR   also lays a pipe run and the four pumps out in DIR

The pipe is riveted sheet iron with a bolted flange at each end of a length, lying on timber
sleepers: what a hydraulic mine or a water stop of the 1860s ran its water through. Where it
goes underground it turns down into a hole curbed with timber. The pump is a wind pump: a timber
tower on a staging over the water, a wheel of many blades that always faces the same wind, a
tail vane, and an iron pump at its foot with a pipe to the shore.

The pipe, its caps and the underground pipe are pictures of the base game's own sizes and
names (128 pixels square, the tile in the middle; the pipe that joins nothing is 160), so
`prototypes/redraw.lua` only changes file names and every pipe in the game is redrawn. Their
shadows are part of the pictures, as the base game's are. The base game's pipe has a glass
window in every straight length; these have none, so the two window pictures are the plain
straight ones. The pump is four rows (north, east, south, west: the side its water is on) of
eight pictures, with its shadow apart.

Built with the baron's kit of tubes and blocks, like the drill and the furnace
(make_scenery.py). Model units are tiles: x east, y south, z up.
"""
import math, os, random, sys

from PIL import Image

import make_scenery as ms
from baron import Mesh, Fr, draw, turn

ROOT = ms.ROOT
OUT = os.path.join(ROOT, "graphics")
DIR = os.path.join(OUT, "entity", "pipes")
TILE = 64
PI = math.pi
rgb, shade, mix = ms.rgb, ms.shade, ms.mix

R = 0.150                           # the pipe's radius
FLANGE = 0.215                      # and its flanges'
AXIS = 0.235                        # how high its middle lies
BEND = 0.27                         # the radius of an elbow

IRON = rgb("57504a")                # sheet iron gone brown
SEAM = rgb("3a3531")
RUST = rgb("7a4c34")
FLANGE_IRON = rgb("2f2b29")
BOLT = rgb("8a8078")
TIMBER = rgb("8a6540")              # the drill's derrick
OLD_TIMBER = rgb("7d684f")
TIN = rgb("b9b4a6")                 # the wheel's blades
VANE = rgb("9a3a2a")

WAY = {"N": (0, -1), "E": (1, 0), "S": (0, 1), "W": (-1, 0)}
UP = (0, 0, 1)


def skin(seed):
    """Sheet iron: each sheet its own brown, a rusty one now and then."""
    rnd = random.Random(seed)
    tones = {}

    def col(j, a, r0, r1):
        key = (j, int(a / (2 * PI) * 4))
        if key not in tones:
            tones[key] = mix(shade(IRON, 0.9 + 0.22 * rnd.random()), RUST, 0.55 if rnd.random() < 0.22 else 0.08 * rnd.random())
        return tones[key]
    return col


def length(m, p0, p1, seed, flange0=False, flange1=False, blind0=False, blind1=False):
    """A length of pipe from p0 to p1 with a riveted seam round its middle. flange: a flange at
    that end. blind: the flange is a plate that shuts the pipe."""
    m.rod(p0, p1, R, R, skin(seed), n=14, parts=4, front=UP)
    d = [p1[i] - p0[i] for i in range(3)]
    l = math.sqrt(sum(v * v for v in d))
    u = [v / l for v in d]
    at = lambda s: tuple(p0[i] + u[i] * s for i in range(3))
    if l > 0.3:
        m.rod(at(l / 2 - 0.018), at(l / 2 + 0.018), R + 0.012, R + 0.012, SEAM, n=14, parts=1, front=UP, bias=0.004)
    for want, blind, s0, s1 in ((flange0, blind0, 0.0, 0.055), (flange1, blind1, l - 0.055, l)):
        if want or blind:
            m.rod(at(s0), at(s1), FLANGE, FLANGE, FLANGE_IRON, n=14, parts=1, front=UP, bias=0.006)
            if blind:                                   # a boss in the middle of the plate
                e0, e1 = (s0 - 0.03, s0) if s0 == 0.0 else (s1, s1 + 0.03)
                m.rod(at(e0), at(e1), 0.07, 0.07, shade(FLANGE_IRON, 1.5), n=8, parts=1, front=UP, bias=0.008)


def sleeper(m, along, seed):
    """A timber the pipe lies on, across it. along: the way the pipe runs, "x" or "y"."""
    rnd = random.Random(seed)
    col = shade(OLD_TIMBER, 0.85 + 0.25 * rnd.random())
    a, b = 0.30, 0.075
    x0, x1, y0, y1 = (-b, b, -a, a) if along == "x" else (-a, a, -b, b)
    m.block(Fr(), x0, x1, y0, y1, 0, AXIS - R + 0.03, col, top=shade(col, 1.15))


def pad(m, seed):
    """A flat stone under a joint."""
    rnd = random.Random(seed)
    col = shade(rgb("6f675b"), 0.9 + 0.2 * rnd.random())
    m.block(Fr(), -0.21, 0.21, -0.21, 0.21, 0, 0.05, col, top=shade(col, 1.12))


def edge(d, k=0.5): return (WAY[d][0] * k, WAY[d][1] * k, AXIS)


def pipe(ways, seed=1):
    """A tile of pipe that joins on the sides named, as "NS", "E", "NESW" or ""."""
    m = Mesh()
    mid = (0, 0, AXIS)
    if ways == "":                                      # a length that joins nothing
        sleeper(m, "y", seed)
        length(m, (0, -0.30, AXIS), (0, 0.30, AXIS), seed, blind0=True, blind1=True)
    elif len(ways) == 1:                                # the end of a run
        sleeper(m, "x" if ways in "EW" else "y", seed)
        back = edge(ways, -0.16)
        length(m, back, edge(ways), seed, blind0=True, flange1=True)
    elif ways in ("NS", "EW"):
        sleeper(m, "x" if ways == "EW" else "y", seed)
        length(m, edge(ways[0]), edge(ways[1]), seed, flange0=True, flange1=True)
    elif len(ways) == 2:                                # an elbow
        pad(m, seed)
        a, b = ways
        (ax, ay), (bx, by) = WAY[a], WAY[b]
        cx, cy = (ax + bx) * BEND, (ay + by) * BEND
        length(m, edge(a), edge(a, BEND), seed, flange0=True)
        length(m, edge(b, BEND), edge(b), seed + 1, flange1=True)
        pts = []
        for k in range(9):
            t = k / 8 * PI / 2
            pts.append((cx - bx * BEND * math.cos(t) - ax * BEND * math.sin(t), cy - by * BEND * math.cos(t) - ay * BEND * math.sin(t), AXIS))
        col = skin(seed + 2)
        for k in range(8):
            m.rod(pts[k], pts[k + 1], R, R, col(k // 3, 1.0, None, None), n=14, parts=1, front=UP)
        for k in (0, 8):
            q = pts[k]
            w = (ax, ay) if k == 8 else (bx, by)
            m.rod((q[0] - w[0] * 0.02, q[1] - w[1] * 0.02, AXIS), (q[0] + w[0] * 0.02, q[1] + w[1] * 0.02, AXIS), R + 0.012, R + 0.012, SEAM, n=14, parts=1, front=UP, bias=0.004)
    else:                                               # a tee or a cross: a cast piece
        pad(m, seed)
        for i, d in enumerate(ways):
            length(m, edge(d, 0.20), edge(d), seed + i, flange1=True)
            m.rod(edge(d, 0.02), edge(d, 0.22), R + 0.022, R + 0.022, shade(FLANGE_IRON, 1.25), n=14, parts=1, front=UP, bias=0.002)
        m.ball(Fr(mid), R + 0.04, R + 0.04, R + 0.04, shade(FLANGE_IRON, 1.3), n=14, m=7, bias=0.003)
    return m


def to_ground(d, seed=3):
    """The pipe that goes underground: it comes in from side d and turns down into a hole curbed
    with timber."""
    rnd = random.Random(seed)
    m = Mesh()
    o = Fr()
    c, w = 0.30, 0.07
    m.block(o, -c + w, c - w, -c + w, c - w, 0, 0.012, rgb("231a13"))                    # the hole
    for x0, x1, y0, y1 in ((-c, c, -c, -c + w), (-c, c, c - w, c), (-c, -c + w, -c + w, c - w), (c - w, c, -c + w, c - w)):
        col = shade(OLD_TIMBER, 0.85 + 0.25 * rnd.random())
        m.block(o, x0, x1, y0, y1, 0, 0.10, col, top=shade(col, 1.15))
    length(m, edge(d), edge(d, 0.0), seed, flange0=True)
    m.rod((0, 0, AXIS + 0.02), (0, 0, 0.012), R, R, skin(seed + 1), n=14, parts=2)
    m.ball(Fr((0, 0, AXIS)), R + 0.02, R + 0.02, R + 0.02, shade(IRON, 0.9), n=14, m=7, bias=0.003)
    m.rod((0, 0, 0.10), (0, 0, 0.14), R + 0.03, R + 0.03, SEAM, n=14, parts=1, bias=0.004)
    return m


def cover(d):
    """The plate that shuts an open pipe end. The game draws it on the tile beyond the end, so
    it lies against that tile's near edge."""
    m = Mesh()
    back = {"N": "S", "S": "N", "E": "W", "W": "E"}[d]
    p1 = edge(back)
    p0 = edge(back, 0.5 - 0.05)
    m.rod(p0, p1, FLANGE, FLANGE, FLANGE_IRON, n=14, parts=1, front=UP)
    q = edge(back, 0.5 - 0.08)
    m.rod(q, p0, 0.07, 0.07, shade(FLANGE_IRON, 1.5), n=8, parts=1, front=UP, bias=0.004)
    return m


# ---------------------------------------------------------------------------- the wind pump

TOWER = (0.0, -0.62)                # where the tower stands, with the water to the north
HEAD = 2.25                         # how high the wheel's axle is
WIND = (0.60, 0.80, 0.0)            # the way the wheel faces: towards whoever is looking, and a little east
BLADES = 12
PUMP_FRAMES = 8


def staging():
    """All of the pump that turns with the way it faces: the staging on its piles, the tower, the
    pump and the pipe to the shore."""
    rnd = random.Random(21)
    m = Mesh()
    o = Fr()
    tx, ty = TOWER
    for px in (-0.36, 0.36):                            # piles
        for py in (-1.22, -0.72, -0.22):
            m.rod((px, py, 0.0), (px, py, 0.15), 0.05, 0.05, shade(OLD_TIMBER, 0.7), n=6, parts=1)
    y = -1.30
    while y < -0.14:                                    # the deck, plank by plank
        col = shade(OLD_TIMBER, 0.88 + 0.26 * rnd.random())
        m.block(o, -0.44, 0.44, y, y + 0.125, 0.10, 0.15, col, top=shade(col, 1.14))
        y += 0.13
    foot, top, z0 = 0.34, 0.07, 0.15
    legs = [(sx, sy) for sx in (-1, 1) for sy in (-1, 1)]

    def at(sx, sy, z):
        k = (z - z0) / (HEAD - 0.15 - z0)
        r = foot + (top - foot) * k
        return (tx + sx * r, ty + sy * r, z)
    for sx, sy in legs:
        m.rod(at(sx, sy, z0), at(sx, sy, HEAD - 0.15), 0.036, 0.028, TIMBER, n=6, parts=4)
    levels = (0.62, 1.12, 1.62)
    for z in levels:
        for (ax, ay), (bx, by) in (((-1, -1), (1, -1)), ((1, -1), (1, 1)), ((1, 1), (-1, 1)), ((-1, 1), (-1, -1))):
            m.rod(at(ax, ay, z), at(bx, by, z), 0.020, 0.020, shade(TIMBER, 0.9), n=4, parts=1)
    for za, zb in zip((z0 + 0.03,) + levels, levels + (HEAD - 0.2,)):                 # cross-braces, turn about
        for (ax, ay), (bx, by) in (((-1, 1), (1, 1)), ((1, -1), (1, 1))):
            m.rod(at(ax, ay, za), at(bx, by, zb), 0.014, 0.014, shade(TIMBER, 0.8), n=4, parts=1)
            m.rod(at(bx, by, za), at(ax, ay, zb), 0.014, 0.014, shade(TIMBER, 0.8), n=4, parts=1)
    m.block(Fr((tx, ty, 0)), -0.11, 0.11, -0.11, 0.11, HEAD - 0.17, HEAD - 0.11, shade(TIMBER, 1.05))
    # the pump at the tower's foot, and the rod that works it
    m.rod((tx, ty, 0.15), (tx, ty, 0.62), 0.095, 0.095, shade(IRON, 0.8), n=10, parts=2)
    for z in (0.15, 0.56):
        m.rod((tx, ty, z), (tx, ty, z + 0.05), 0.125, 0.125, FLANGE_IRON, n=10, parts=1, bias=0.004)
    m.rod((tx, ty, 0.62), (tx, ty, HEAD - 0.17), 0.011, 0.011, rgb("2a2622"), n=4, parts=1)
    # the pipe to the shore
    length(m, (tx, ty + 0.06, AXIS + 0.07), (0, -0.16, AXIS + 0.07), 31)
    length(m, (0, -0.16, AXIS), (0, 0.5, AXIS), 32, flange1=True)
    m.ball(Fr((0, -0.16, AXIS + 0.03)), R + 0.02, R + 0.02, R + 0.06, shade(IRON, 0.9), n=12, m=6, bias=0.003)
    return m


def head(at, t):
    """The wheel and its tail vane, at the top of a tower standing at `at`. They face the wind,
    whichever way the pump is turned. t runs 0 to 1 from one blade to the next."""
    m = Mesh()
    wx, wy, _ = WIND
    hub = (at[0], at[1], HEAD)
    axle = Fr(hub, x=(wy, -wx, 0), y=(0, 0, 1), z=(wx, wy, 0))          # z runs out along the axle
    m.rod(axle.at((0, 0, -0.10)), axle.at((0, 0, 0.20)), 0.035, 0.035, IRON, n=6, parts=1)
    m.rod(hub, (hub[0], hub[1], HEAD - 0.12), 0.05, 0.05, IRON, n=6, parts=1)
    face = axle.moved((0, 0, 0.19))
    r0, r1 = 0.10, 0.60
    for k in range(BLADES):
        a = 2 * PI * (k + t) / BLADES
        half = PI / BLADES * 0.70
        pts = []
        for r, s, lift in ((r0, -0.35, 0.0), (r1, -1.0, -0.035), (r1, 1.0, 0.035), (r0, 0.35, 0.0)):    # each blade is set at a slant
            pts.append(face.at((r * math.cos(a + half * s), r * math.sin(a + half * s), lift)))
        col = shade(TIN, 0.86 + 0.14 * ((k * 5) % 3) / 2)
        m.face(pts, col, face.at((0, 0, -1)), 0.02, inside=shade(col, 0.7))
    m.ring(face, -0.012, 0.012, 0.40, 0.43, shade(TIMBER, 0.85), n=24, bias=0.03)
    m.ball(face.moved((0, 0, 0.02)), 0.06, 0.06, 0.04, FLANGE_IRON, n=8, m=4, bias=0.04)
    # the tail: a boom behind the wheel and a board on the end of it
    m.rod(axle.at((0, 0, -0.08)), axle.at((0, 0, -0.78)), 0.016, 0.016, TIMBER, n=4, parts=1)
    board = [axle.at((0, 0.17, -0.50)), axle.at((0, 0.21, -0.90)), axle.at((0, -0.21, -0.90)), axle.at((0, -0.17, -0.50))]
    m.face(board, VANE, axle.at((1, 0, -0.7)), 0.02, inside=shade(VANE, 0.85))
    return m


def pump(d, t):
    """The whole pump with its water on side d (0 north, 1 east, 2 south, 3 west)."""
    a = PI / 2 * d
    tx, ty = TOWER
    at = (tx * math.cos(a) - ty * math.sin(a), tx * math.sin(a) + ty * math.cos(a), 0)
    return turn(staging().faces, d / 4) + head(at, t).faces


# ---------------------------------------------------------------------------- sheets

LUA = []


def with_shadow(faces, size):
    """One picture, its shadow under it, the tile in the middle."""
    o = size // 2
    body = draw(faces, size, size, o, o, "full")
    shadow = draw(faces, size, size, o, o, "shadow")
    shadow.alpha_composite(body)
    return shadow


def save(name, image):
    os.makedirs(DIR, exist_ok=True)
    image.save(os.path.join(DIR, name + ".png"), optimize=True)


def pack(name, images, ox, oy, cols):
    boxes = [im.getbbox() or (ox, oy, ox + 2, oy + 2) for im in images]
    x0, y0 = min(b[0] for b in boxes), min(b[1] for b in boxes)
    x1, y1 = max(b[2] for b in boxes), max(b[3] for b in boxes)
    fw, fh = x1 - x0 + (x1 - x0) % 2, y1 - y0 + (y1 - y0) % 2
    rows = (len(images) + cols - 1) // cols
    sheet = Image.new("RGBA", (fw * cols, fh * rows), (0, 0, 0, 0))
    for i, im in enumerate(images):
        sheet.paste(im.crop((x0, y0, x0 + fw, y0 + fh)), ((i % cols) * fw, (i // cols) * fh))
    save(name, sheet)
    sx, sy = (x0 + fw / 2 - ox) / TILE, (y0 + fh / 2 - oy) / TILE
    LUA.append(f'  ["{name}"] = {{filename = "__GoldRush__/graphics/entity/pipes/{name}.png", width = {fw}, height = {fh}, '
               f'line_length = {cols}, shift = {{{sx:.4f}, {sy:.4f}}}, scale = 0.5}},')
    return sheet


# The base game's names for its pipe pictures, and the sides each joins on.
PIPES = {
    "pipe-straight-vertical": "NS", "pipe-straight-horizontal": "EW",
    "pipe-straight-vertical-window": "NS", "pipe-straight-horizontal-window": "EW",
    "pipe-corner-up-right": "NE", "pipe-corner-up-left": "NW", "pipe-corner-down-right": "SE", "pipe-corner-down-left": "SW",
    "pipe-t-up": "NEW", "pipe-t-down": "ESW", "pipe-t-right": "NES", "pipe-t-left": "NSW", "pipe-cross": "NESW",
    "pipe-ending-up": "N", "pipe-ending-down": "S", "pipe-ending-right": "E", "pipe-ending-left": "W",
}
TO_GROUND = {"pipe-to-ground-up": "N", "pipe-to-ground-down": "S", "pipe-to-ground-left": "W", "pipe-to-ground-right": "E"}
COVERS = {"pipe-cover-north": "N", "pipe-cover-east": "E", "pipe-cover-south": "S", "pipe-cover-west": "W"}


def main(look=None):
    made, files = {}, []
    for name, ways in PIPES.items():
        made[name] = with_shadow(pipe(ways, seed=sum(map(ord, ways))).faces, 128)
    made["pipe-straight-vertical-single"] = with_shadow(pipe("", seed=9).faces, 160)
    for name, d in TO_GROUND.items():
        made[name] = with_shadow(to_ground(d).faces, 128)
    for name, d in COVERS.items():
        faces = cover(d).faces
        made[name] = draw(faces, 128, 128, 64, 64, "full")
        made[name + "-shadow"] = draw(faces, 128, 128, 64, 64, "shadow")
    for name, image in made.items():
        save(name, image)
        files.append(name)
    LUA.append("  files = {" + ", ".join(f'["{n}.png"] = true' for n in sorted(files)) + "},")

    bodies, shadows = [], []
    for d in range(4):
        for f in range(PUMP_FRAMES):
            b, s, ox, oy = ms.cells_of(pump(d, f / PUMP_FRAMES), w=768, h=832, ox=384, oy=640)
            bodies.append(b); shadows.append(s)
    sheet = pack("wind-pump", bodies, ox, oy, PUMP_FRAMES)
    pack("wind-pump-shadow", shadows, ox, oy, PUMP_FRAMES)

    ms.icon("pipe", made["pipe-straight-horizontal"].crop((30, 30, 98, 98)))
    ms.icon("pipe-to-ground", made["pipe-to-ground-left"].crop((26, 26, 102, 102)))
    fw, fh = sheet.width // PUMP_FRAMES, sheet.height // 4
    ms.icon("wind-pump", sheet.crop((0, 2 * fh, fw, 3 * fh)))

    with open(os.path.join(OUT, "pipes.lua"), "w") as f:
        f.write("-- Written by art/make_pipes.py: the pipe pictures that stand in for the base game's own, and the wind pump.\nreturn {\n"
                + "\n".join(LUA) + "\n}\n")
    print(f"wrote {len(files)} pipe pictures and the wind pump")

    if look:
        os.makedirs(look, exist_ok=True)
        ground = (104, 92, 58, 255)
        # a run of pipe as the game would lay it, a tile to a picture
        rows = [r.split() for r in ["E EW EW SW . .", ". . . NS . .", "SE EW ESW NESW EW W", "NS . NS NS . S", "NE EW NEW NSW . N", ". . . N . ."]]
        by_ways = {"".join(sorted(v)): k for k, v in PIPES.items() if "window" not in k}
        bg = Image.new("RGBA", (64 * 8 + 128, 64 * 7 + 128), ground)
        for y, row in enumerate(rows):
            for x, ways in enumerate(row):
                if ways != ".":
                    bg.alpha_composite(made[by_ways["".join(sorted(ways))]], (x * 64 + 32, y * 64 + 32))
        bg.alpha_composite(made["pipe-straight-vertical-single"], (6 * 64 + 16, 0 * 64 + 16))
        for i, name in enumerate(TO_GROUND):
            bg.alpha_composite(made[name], (6 * 64 + 32 + (i % 2) * 64, 4 * 64 + 32 + (i // 2) * 64))
        bg = bg.resize((bg.width * 2, bg.height * 2), Image.LANCZOS)
        bg.save(os.path.join(look, "pipes.png"))
        water = (58, 96, 110, 255)
        bg = Image.new("RGBA", (4 * 300, 420), ground)
        for d in range(4):
            cell = Image.new("RGBA", (300, 420), ground)
            wx, wy = [(0, -1), (1, 0), (0, 1), (-1, 0)][d]
            cx, cy = 150, 300
            box = {(0, -1): (0, 0, 300, cy - 32), (0, 1): (0, cy + 32, 300, 420), (1, 0): (cx + 32, 0, 300, 420), (-1, 0): (0, 0, cx - 32, 420)}[(wx, wy)]
            cell.paste(water, box)
            s = shadows[d * PUMP_FRAMES]
            b = bodies[d * PUMP_FRAMES + 2]
            cell.alpha_composite(s.crop((ox - cx, oy - cy, ox - cx + 300, oy - cy + 420)))
            cell.alpha_composite(b.crop((ox - cx, oy - cy, ox - cx + 300, oy - cy + 420)))
            bg.alpha_composite(cell, (d * 300, 0))
        bg.save(os.path.join(look, "wind-pump.png"))


if __name__ == "__main__":
    main(sys.argv[2] if len(sys.argv) > 2 and sys.argv[1] == "look" else None)
