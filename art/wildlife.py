#!/usr/bin/env python3
"""The wildlife: buffalo and wild horses, grazing and running, and a hawk overhead.

Usage: python3 art/wildlife.py            writes graphics/entity/wildlife/ and graphics/wildlife.lua
       python3 art/wildlife.py look DIR   also puts review sheets into DIR

Built from the same kit as the baron (art/baron.py): each animal is a handful of tubes posed by
a few numbers, turned sixteen ways and drawn far to near with flat shading. An animal has two
sets of pictures: grazing (head down, a slow four-beat walk; standing still it simply looks
like it is eating) and running (head up, a gallop). scripts/wildlife.lua swaps one for the
other when a herd takes fright.

The hawk is seen from above, wings spread, and is turned by the game as it circles.
"""
import math, os, sys
from multiprocessing import Pool

import cairo
from PIL import Image

import baron
from baron import Mesh, Fr, aimed, reach, draw, turn, add, mul, sub, lerp

baron.CP = baron.SP = 1.0      # square tiles, as the scenery is drawn (see art/make_scenery.py)
baron.SIZE = 1.0

ROOT = baron.ROOT
OUT = os.path.join(ROOT, "graphics", "entity", "wildlife")
TILE = 64
PI = math.pi
WAYS, FRAMES = 16, 8
SHADOW_ROOM = 200


def rgb(h): return tuple(int(h[i:i + 2], 16) / 255 for i in (0, 2, 4))
def shade(c, f): return tuple(max(0.0, min(1.0, v * f)) for v in c)
def smooth(t): return t * t * (3 - 2 * t)


HOOF = rgb("15120f")

# An animal, in tiles. Along its back `s` runs from the rump (0) forward. Torso rings are
# (s, half width, half height, height of the middle).
BUFFALO = dict(
    torso=[(0.00, 0.10, 0.14, 1.00), (0.08, 0.24, 0.28, 0.98), (0.35, 0.31, 0.34, 0.95), (0.80, 0.34, 0.37, 0.93),
           (1.20, 0.36, 0.46, 1.02), (1.50, 0.36, 0.55, 1.11), (1.75, 0.33, 0.50, 1.08), (1.97, 0.25, 0.38, 1.00)],
    dark_from=3,                       # torso bands from here forward wear the shaggy cape
    hide=rgb("6b472b"), cape=rgb("33231a"), head=rgb("261a14"), leg=rgb("2c1f18"), hind=rgb("54371f"),
    hip=(0.32, 0.20, 0.88), shoulder=(1.52, 0.22, 0.84),
    hind_leg=(0.45, 0.46, 0.13, 0.065, 0.05), fore_leg=(0.43, 0.44, 0.14, 0.07, 0.05),
    neck_from=(1.85, 0.98), neck=((0.27, 0.40), (0.25, 0.29)),
    poll={"up": (2.02, 1.10), "down": (2.02, 0.80)}, nose={"up": (2.52, 0.66), "down": (2.34, 0.14)},
    skull=[(0.0, 0.25, 0.27), (0.3, 0.25, 0.26), (0.7, 0.17, 0.17), (1.0, 0.11, 0.10)],
    tail=[(0.02, 1.06, 0.035), (-0.10, 0.74, 0.028), (-0.12, 0.50, 0.022)], tuft=0.055,
    stride={"walk": 0.55, "run": 1.05},
)
HORSE = dict(
    torso=[(0.00, 0.10, 0.14, 1.20), (0.08, 0.23, 0.26, 1.17), (0.35, 0.28, 0.30, 1.14), (0.85, 0.27, 0.29, 1.10),
           (1.30, 0.26, 0.32, 1.13), (1.55, 0.23, 0.32, 1.15), (1.70, 0.14, 0.22, 1.14)],
    dark_from=99,
    hip=(0.32, 0.165, 1.06), shoulder=(1.45, 0.165, 1.02),
    hind_leg=(0.55, 0.56, 0.115, 0.055, 0.042), fore_leg=(0.50, 0.57, 0.10, 0.05, 0.04),
    neck_from=(1.50, 1.20), neck=((0.17, 0.27), (0.11, 0.15)),
    poll={"up": (2.00, 1.92), "down": (2.06, 0.66)}, nose={"up": (2.44, 1.60), "down": (2.34, 0.10)},
    skull=[(0.0, 0.115, 0.135), (0.5, 0.105, 0.12), (1.0, 0.07, 0.07)],
    tail=[(0.02, 1.27, 0.06), (-0.16, 0.85, 0.085), (-0.20, 0.38, 0.03)], tuft=0,
    stride={"walk": 0.62, "run": 1.25},
)
COATS = {
    "bay": dict(hide=rgb("7a4526"), cape=rgb("7a4526"), head=rgb("70401f"), leg=rgb("1e1612"), hind=rgb("1e1612"), hair=rgb("17110e")),
    "dun": dict(hide=rgb("c29a5e"), cape=rgb("c29a5e"), head=rgb("b88f55"), leg=rgb("3a2a1e"), hind=rgb("3a2a1e"), hair=rgb("2b1f17")),
}
# The horses share one set of pictures, drawn in a grey coat that the game tints to each coat's
# colour, so two coats cost the video memory of one. The hide is drawn in COAT_GREY and a coat's
# tint is its hide divided by that; every other part is drawn in the colour that, tinted, comes
# closest to that part in every coat. The light never takes the grey past white (it multiplies by
# at most 1.16, art/baron.py), so a tinted picture is the coat drawn in its own colours.
COAT_GREY = 0.85
TINTS = {coat: tuple(v / COAT_GREY for v in c["hide"]) for coat, c in COATS.items()}


def neutral(part):
    cols = [tuple(min(1.0, v / t) for v, t in zip(c.get(part, HOOF), TINTS[coat])) for coat, c in COATS.items()]
    return tuple(sum(col[i] for col in cols) / len(cols) for i in range(3))


ANIMALS = {
    "buffalo": BUFFALO,
    "horse": dict(HORSE, **{part: neutral(part) for part in ("hide", "cape", "head", "leg", "hind", "hair", "hoof")}),
}


def tinted(im, coat):
    """A picture of the grey horse as the game shows it in `coat`."""
    r, g, b, a = im.split()
    t = TINTS[coat]
    return Image.merge("RGBA", [ch.point(lambda v, k=k: round(v * k)) for ch, k in zip((r, g, b), t)] + [a])


def footfall(ph, duty, stride, lift):
    """Where a foot is, a fraction `ph` of the way through its step: how far ahead of its place
    of rest, and how high."""
    ph %= 1.0
    if ph < duty:
        return stride * (0.5 - ph / duty), 0.0
    t = (ph - duty) / (1 - duty)
    return stride * (-0.5 + smooth(t)), lift * math.sin(PI * t)


def pose(kind, gait, t):
    spec = ANIMALS[kind]
    w = 2 * PI * t
    if gait == "walk":
        # four beats: left hind, left fore, right hind, right fore
        phases = dict(lh=t, lf=t + 0.75, rh=t + 0.5, rf=t + 0.25)
        feet = {k: footfall(p, 0.66, spec["stride"]["walk"], 0.10) for k, p in phases.items()}
        return dict(feet=feet, rise=0.010 * math.cos(2 * w), pitch=0.0, head="down", nod=0.03 * math.sin(2 * w + 0.6),
                    tail=0.10 * math.sin(w), reach=0.0)
    # the gallop: hind feet nearly together, then the fore feet, then all four off the ground
    phases = dict(lh=t, rh=t + 0.90, lf=t + 0.58, rf=t + 0.48)
    feet = {k: footfall(p, 0.34, spec["stride"]["run"], 0.26) for k, p in phases.items()}
    return dict(feet=feet, rise=0.05 * math.sin(w + 2.2), pitch=0.085 * math.sin(w + 0.4), head="up", nod=0.05 * math.sin(w + 3.4),
                tail=0.05 * math.sin(2 * w), reach=0.10 + 0.06 * math.sin(w + 3.4))


def animal(kind, gait, t):
    spec, p = ANIMALS[kind], pose(kind, gait, t)
    m = Mesh()
    mid_s = (spec["hip"][0] + spec["shoulder"][0]) / 2
    running = p["head"] == "up"

    def at(s, side, h):
        """A point given along the back, to the animal's right, and above the ground."""
        return (side, mid_s - s, h + p["rise"] + p["pitch"] * (s - mid_s))

    # the torso
    rings = [(s, rx, ry, 0, -(c + p["pitch"] * (s - mid_s))) for s, rx, ry, c in spec["torso"]]
    spine = Fr((0, mid_s, p["rise"]), (1, 0, 0), (0, 0, -1), (0, -1, 0))
    hide, cape = spec["hide"], spec["cape"]

    def coat(j, a, r0, r1):
        base = cape if j >= spec["dark_from"] else hide
        if kind == "buffalo" and j == spec["dark_from"] - 1 and math.sin(a) < -0.2:
            base = shade(cape, 1.25)                    # the cape runs back along the top of the hump
        return shade(base, 0.9) if math.sin(a) > 0.55 else base       # the belly is in shade
    m.tube(spine, rings, coat, n=12)

    # neck and head
    key = p["head"]
    ns, nh = spec["neck_from"]
    ps, ph = spec["poll"][key]
    qs, qh = spec["nose"][key]
    if running:
        ps, qs = ps + p["reach"], qs + p["reach"] * 1.5          # the neck stretches out in the gallop
        ph, qh = ph - p["reach"] * (1.6 if kind != "buffalo" else 0.5), qh - p["reach"] * (1.2 if kind != "buffalo" else 0.3)
    ph, qh = ph + p["nod"], qh + p["nod"] * 1.3
    root, poll, nose = at(ns, 0, nh), at(ps, 0, ph), at(qs, 0, qh)
    (rx0, ry0), (rx1, ry1) = spec["neck"]
    neck = aimed(root, poll, front=(0, 0.25, 1))
    length = math.dist(root, poll)
    hair = spec.get("hair")

    def mane(j, a, r0, r1):
        if hair and math.sin(a) < -0.93:
            return hair
        return cape
    m.tube(neck, [(-0.06, rx0, ry0, 0, 0), (length * 0.5, (rx0 + rx1) / 2, (ry0 + ry1) / 2, 0, 0), (length + 0.03, rx1, ry1, 0, 0)], mane, n=10, bias=0.02)
    if hair:        # the mane itself stands a little proud of the neck
        for k in range(5):
            a, b = 0.12 + 0.17 * k, 0.12 + 0.17 * (k + 1)
            rr = lambda u: lerp(ry0, ry1, u) + 0.012
            m.rod(neck.at((0, -rr(a), length * a)), neck.at((0, -rr(b), length * b)), 0.030, 0.026, hair, n=5, parts=1, bias=0.03)
    skull = aimed(poll, nose, front=(0, -0.5, 1))
    hl = math.dist(poll, nose)
    m.tube(skull, [(-0.05 + u * (hl + 0.05), rx, ry, 0, 0.02) for u, rx, ry in spec["skull"]], spec["head"], n=10, bias=0.04,
           cap_cols=(None, shade(spec["head"], 0.6)))
    if kind == "buffalo":
        horn, tip = rgb("b9ad94"), rgb("3a332b")
        for sx in (-1, 1):
            a = skull.at((sx * 0.22, -0.10, 0.10))
            b = skull.at((sx * 0.37, -0.16, 0.08))
            c = skull.at((sx * 0.36, -0.33, 0.04))
            m.rod(a, b, 0.05, 0.04, horn, n=6, parts=1, bias=0.06)
            m.rod(b, c, 0.04, 0.012, tip, n=6, parts=1, bias=0.06)
        m.rod(skull.at((0, 0.20, hl * 0.45)), skull.at((0, 0.46, hl * 0.50)), 0.085, 0.02, spec["head"], n=6, parts=1, bias=0.03)     # the beard
        m.ball(Fr(skull.at((0, -0.22, 0.02))), 0.21, 0.16, 0.12, spec["head"], n=8, m=4, bias=0.05)                                   # the mop between the horns
    else:
        for sx in (-1, 1):
            m.rod(skull.at((sx * 0.07, -0.11, 0.0)), skull.at((sx * 0.10, -0.25, -0.03)), 0.04, 0.008, spec["head"], n=5, parts=1, bias=0.06)
        m.rod(skull.at((0, -0.14, 0.02)), skull.at((0, -0.10, hl * 0.4)), 0.05, 0.02, hair, n=5, parts=1, bias=0.06)                  # the forelock

    # the tail
    pts = [at(s, p["tail"] * i * (1.5 if running else 1), h) for i, (s, h, r) in enumerate(spec["tail"])]
    if running:
        # streaming out behind
        pts = [at(s - 0.25 * i, p["tail"] * i, h + 0.22 * i + (0.1 if i == 2 else 0)) for i, (s, h, r) in enumerate(spec["tail"])]
    tail_col = hair or spec["head"]
    for i in range(len(pts) - 1):
        m.rod(pts[i], pts[i + 1], spec["tail"][i][2], spec["tail"][i + 1][2], tail_col if hair else shade(hide, 0.8), n=6, parts=1)
    if spec["tuft"]:
        m.ball(Fr(pts[-1]), spec["tuft"], spec["tuft"], spec["tuft"] * 1.6, spec["head"], n=6, m=3)

    # the legs
    for name, joint, legs, col, pole in (("h", spec["hip"], spec["hind_leg"], spec["hind"], (0, 1, 0.15)),
                                         ("f", spec["shoulder"], spec["fore_leg"], spec["leg"], (0, -1, 0.1))):
        s, side, h = joint
        l1, l2, r0, r1, r2 = legs
        for sx, which in ((-1, "l"), (1, "r")):
            ahead, up = p["feet"][which + name]
            top = at(s, sx * side, h)
            rest = s - (0.06 if name == "h" else -0.02)
            foot = (sx * side * 0.92, mid_s - (rest + ahead), up + 0.05)
            knee, end = reach(top, foot, l1, l2, pole)
            m.rod(top, knee, r0, r1, col if kind == "buffalo" else spec["hide"], n=7, parts=2)
            m.rod(knee, end, r1, r2, col, n=6, parts=1)
            m.rod(end, (end[0], end[1] - 0.03, max(0.0, end[2] - 0.07)), r2 * 1.25, r2 * 1.45, spec.get("hoof", HOOF), n=6, parts=1)
    return m


# ---------------------------------------------------------------------------- sheets
ROOM = (384, 352, 192, 256)        # the canvas an animal is drawn on: w, h, and where its feet stand


def strip(job):
    kind, gait, d = job
    w, h, ox, oy = ROOM
    out = []
    for f in range(FRAMES):
        faces = turn(animal(kind, gait, f / FRAMES).faces, d / WAYS)
        body = draw(faces, w, h, ox, oy, "full")
        shadow = draw(faces, w + SHADOW_ROOM, h, ox, oy, "shadow")
        out.append((body, shadow))
    return kind, gait, d, out


def pack(name, rows, ox, oy, half=False):
    """One sheet of an animal's pictures, cut to the smallest frame that holds them all. With
    half, the sheet is saved at half the size for the game to draw at scale 1 (for the shadows:
    a soft shadow loses nothing, and takes a quarter of the memory)."""
    boxes = [im.getbbox() or (ox, oy, ox + 2, oy + 2) for row in rows for im in row]
    x0, y0 = min(b[0] for b in boxes), min(b[1] for b in boxes)
    x1, y1 = max(b[2] for b in boxes), max(b[3] for b in boxes)
    fw, fh = x1 - x0 + (x1 - x0) % 2, y1 - y0 + (y1 - y0) % 2
    sheet = Image.new("RGBA", (fw * len(rows[0]), fh * len(rows)), (0, 0, 0, 0))
    for r, row in enumerate(rows):
        for f, im in enumerate(row):
            sheet.paste(im.crop((x0, y0, x0 + fw, y0 + fh)), (f * fw, r * fh))
    rel = f"entity/wildlife/{name}.png"
    sx, sy = (x0 + fw / 2 - ox) / TILE, (y0 + fh / 2 - oy) / TILE
    k = 2 if half else 1
    (sheet.convert("RGBa").reduce(2).convert("RGBA") if half else sheet).save(os.path.join(ROOT, "graphics", rel), optimize=True)
    return sheet, (f'  ["{name}"] = {{filename = "__GoldRush__/graphics/{rel}", width = {fw // k}, height = {fh // k}, frame_count = {len(rows[0])}, '
                   f'direction_count = {len(rows)}, line_length = {len(rows[0])}, shift = {{{sx:.4f}, {sy:.4f}}}, scale = {0.5 * k:g}}},')


# ---------------------------------------------------------------------------- the hawk
def hawk(flap, shadow=False, size=128):
    """From above, flying up the page. `flap` from -1 (wings drawn in a little) to 1 (spread)."""
    s = cairo.ImageSurface(cairo.FORMAT_ARGB32, size * 3, size * 3)
    c = cairo.Context(s)
    c.scale(3, 3)
    c.translate(size / 2, size / 2)
    span = 50 + 4 * flap
    back, pale, dark, tailc = rgb("5a3d28"), rgb("8a6a48"), rgb("2e2018"), rgb("a8552e")

    def fill(col, a=1.0):
        if shadow:
            c.set_source_rgba(0, 0, 0, 1)
        else:
            c.set_source_rgba(col[0], col[1], col[2], a)
        c.fill()
    for sx in (-1, 1):
        # a wing: leading edge swept a little forward, five fingers at the tip
        pts = [(0, -9), (sx * span * 0.45, -15 - 2 * flap), (sx * span * 0.86, -11), (sx * span, -4)]
        for k in range(5):
            pts.append((sx * (span - 1 - k * 5.2), 3 + k * 2.6 + (4 if k % 2 == 0 else 0)))
            pts.append((sx * (span - 4 - k * 5.2), 3 + k * 2.2))
        pts += [(sx * span * 0.40, 9), (sx * 4, 8)]
        c.move_to(*pts[0])
        for q in pts[1:]:
            c.line_to(*q)
        c.close_path(); fill(back)
        if not shadow:
            c.move_to(sx * 4, -6); c.line_to(sx * span * 0.5, -11); c.line_to(sx * span * 0.82, -7); c.line_to(sx * span * 0.45, 0); c.line_to(sx * 4, 2)
            c.close_path(); fill(pale, 0.55)
            c.move_to(sx * span * 0.86, -11); c.line_to(sx * span, -4); c.line_to(sx * (span - 8), 6); c.line_to(sx * (span - 14), 0)
            c.close_path(); fill(dark, 0.8)
    # the tail, fanned
    c.move_to(-4, 6); c.line_to(-10, 26); c.line_to(-4, 29); c.line_to(0, 27); c.line_to(4, 29); c.line_to(10, 26); c.line_to(4, 6); c.close_path(); fill(tailc)
    # body and head
    c.save(); c.scale(1, 2.3); c.arc(0, 0, 5.4, 0, 2 * PI); c.restore(); fill(shade(back, 0.9))
    c.arc(0, -13, 4.2, 0, 2 * PI); fill(pale)
    if not shadow:
        c.move_to(-1.6, -16.5); c.line_to(0, -20); c.line_to(1.6, -16.5); c.close_path(); fill(rgb("d8b23a"))
    s.flush()
    im = Image.frombuffer("RGBa", (size * 3, size * 3), bytes(s.get_data()), "raw", "BGRa", s.get_stride(), 1).resize((size, size), Image.LANCZOS).convert("RGBA")
    if shadow:
        im.putalpha(im.getchannel("A").point(lambda a: a * 90 // 255))
    return im


def main(look=None):
    os.makedirs(OUT, exist_ok=True)
    jobs = [(kind, gait, d) for kind in ANIMALS for gait in ("walk", "run") for d in range(WAYS)]
    done = {}
    with Pool(os.cpu_count() or 2) as pool:
        for kind, gait, d, frames in pool.imap_unordered(strip, jobs):
            done[(kind, gait, d)] = frames
    lua, sheets = [], {}
    w, h, ox, oy = ROOM
    for kind in ANIMALS:
        for gait in ("walk", "run"):
            rows = [[fr[0] for fr in done[(kind, gait, d)]] for d in range(WAYS)]
            shadows = [[fr[1] for fr in done[(kind, gait, d)]] for d in range(WAYS)]
            name = f"{kind}-{'grazing' if gait == 'walk' else 'running'}"
            sheets[name], line = pack(name, rows, ox, oy)
            lua.append(line)
            _, line = pack(name + "-shadow", shadows, ox, oy, half=True)
            lua.append(line)
            # how far the animal travels in one picture of its stride, in tiles
            spec = ANIMALS[kind]
            per = spec["stride"][gait] / (0.66 if gait == "walk" else 0.34) / FRAMES
            lua.append(f'  ["{name}-step"] = {per:.4f},')

    # the hawk: a strip of wing positions, and its shadow
    flaps = [math.sin(2 * PI * i / 8) for i in range(8)]
    strip_ = Image.new("RGBA", (128 * 8, 128))
    for i, f in enumerate(flaps):
        strip_.paste(hawk(f), (i * 128, 0))
    strip_.save(os.path.join(OUT, "hawk.png"), optimize=True)
    hawk(0, shadow=True).save(os.path.join(OUT, "hawk-shadow.png"), optimize=True)
    lua.append('  ["hawk"] = {filename = "__GoldRush__/graphics/entity/wildlife/hawk.png", width = 128, height = 128, frame_count = 8, line_length = 8, scale = 0.5},')
    lua.append('  ["hawk-shadow"] = {filename = "__GoldRush__/graphics/entity/wildlife/hawk-shadow.png", width = 128, height = 128, scale = 0.5},')
    for coat, (r, g, b) in TINTS.items():
        lua.append(f'  ["horse-{coat}-tint"] = {{r = {r:.4f}, g = {g:.4f}, b = {b:.4f}, a = 1}},')

    # icons: each animal standing, seen from the side
    os.makedirs(os.path.join(ROOT, "graphics", "icons"), exist_ok=True)
    for kind, name in (("buffalo", "buffalo"), ("horse", "wild-horse")):
        im = draw(turn(animal(kind, "run", 0.3).faces, 0.75), w, h, ox, oy, "full")
        if kind == "horse":
            im = tinted(im, "bay")
        im = im.crop(im.getbbox())
        k = 60 / max(im.width, im.height)
        im = im.resize((max(1, round(im.width * k)), max(1, round(im.height * k))), Image.LANCZOS)
        icon = Image.new("RGBA", (64, 64), (0, 0, 0, 0))
        icon.alpha_composite(im, ((64 - im.width) // 2, (64 - im.height) // 2))
        icon.save(os.path.join(ROOT, "graphics", "icons", name + ".png"))

    with open(os.path.join(ROOT, "graphics", "wildlife.lua"), "w") as f:
        f.write("-- Generated by art/wildlife.py. Do not edit by hand.\nreturn {\n" + "\n".join(lua) + "\n}\n")
    print(f"wrote {len(lua)} entries")

    if look:
        os.makedirs(look, exist_ok=True)
        ground = (128, 112, 74, 255)
        for kind in ANIMALS:
            board = Image.new("RGBA", (8 * 250, 4 * 230), ground)
            for r, (gait, d) in enumerate((("walk", 4), ("walk", 14), ("run", 4), ("run", 7))):
                for f in range(FRAMES):
                    body, shadow = done[(kind, gait, d)][f]
                    board.alpha_composite(shadow.crop((60, 60, 310, 290)), (f * 250, r * 230))
                    board.alpha_composite((tinted(body, "bay") if kind == "horse" else body).crop((60, 60, 310, 290)), (f * 250, r * 230))
            board.save(os.path.join(look, f"wild-{kind}.png"))
        ring = Image.new("RGBA", (16 * 200, 400), ground)
        for d in range(WAYS):
            for r, (kind, gait) in enumerate((("buffalo", "walk"), ("horse", "run"))):
                body, shadow = done[(kind, gait, d)][2]
                body = tinted(body, "dun") if kind == "horse" else body
                ring.alpha_composite(shadow.crop((80, 80, 280, 280)), (d * 200, r * 200))
                ring.alpha_composite(body.crop((80, 80, 280, 280)), (d * 200, r * 200))
        ring.save(os.path.join(look, "wild-ways.png"))
        hk = Image.new("RGBA", (128 * 8, 128), ground)
        hk.alpha_composite(strip_)
        hk.alpha_composite(hawk(0, shadow=True), (40, 30))
        hk.save(os.path.join(look, "wild-hawk.png"))


if __name__ == "__main__":
    main(sys.argv[2] if len(sys.argv) > 2 and sys.argv[1] == "look" else None)
