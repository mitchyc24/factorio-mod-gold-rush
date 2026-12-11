#!/usr/bin/env python3
"""Draws the rail signals and the train stop, the way a western line had them.

The rail signal is a semaphore: a timber mast with a blade that stands out level for stop (red),
at forty-five degrees for caution (yellow) and straight up for clear (green), and a lamp beside
the mast that shows the same colour at night. The chain signal is the same mast with the
distant signal's yellow fishtail blade; its fourth state (blue: some ways on are clear) holds
the blade at caution. The train stop is a water-and-mail halt: a plank platform beside the
track with an open shelter whose roof takes the stop's colour, a water barrel, a mail crane and
two lanterns.

They are drawn with train3d.py's renderer, so the light, the angle of view and the shadows are
the trains'. Usage: python3 art/make_signals.py [look DIR]
Writes graphics/entity/signals/, three icons and graphics/signals.lua, which
prototypes/signals.lua puts in place of the base game's pictures.
"""
import math, os, sys
import cairo
from PIL import Image

import train3d as T
from train3d import box, lathe, decal, fix, fix_decals, Solid, P

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "graphics", "entity", "signals")
TILE = T.TILE                  # 64 pixels to the tile, drawn at scale 0.5
WAYS = 16                      # a rail signal can face sixteen ways

WOOD = (0.50, 0.36, 0.22)
GREY_WOOD = (0.58, 0.54, 0.47)
IRON = T.IRON
STONE = (0.55, 0.53, 0.49)
CANVAS = (0.78, 0.74, 0.62)
WHITE = (0.92, 0.90, 0.84)
RED = (0.74, 0.13, 0.10)
YELLOW = (0.88, 0.70, 0.16)
BLACK = (0.08, 0.08, 0.09)
GLASS_DARK = (0.16, 0.17, 0.16)

# The colours a lamp shows, and the blade's angle (degrees above level) for each state.
LAMP = {"red": (1.0, 0.16, 0.10), "yellow": (1.0, 0.78, 0.10), "green": (0.25, 1.0, 0.35), "blue": (0.30, 0.62, 1.0)}
STATES = {
    "rail-signal": [("none", 0), ("red", 0), ("yellow", 45), ("green", 90)],
    "rail-chain-signal": [("none", 0), ("red", 0), ("yellow", 45), ("green", 90), ("blue", 45)],
}
LAMP_AT = (-0.135, 0.128, 1.31)       # the lamp's lens, in front of the mast's left side
PIVOT = (0.06, 0.105, 1.56)          # where the blade turns


# ---------------------------------------------------------------------------- models

def turned(s, angle, pivot):
    """A solid turned `angle` degrees about the y axis through `pivot` (raising its +x end)."""
    a = math.radians(angle)
    ca, sa = math.cos(a), math.sin(a)
    def r(p):
        u, v = p[0] - pivot[0], p[2] - pivot[2]
        return (pivot[0] + u * ca - v * sa, p[1], pivot[2] + u * sa + v * ca)
    s.faces = [([r(p) for p in pts], col, flat) for pts, col, flat in s.faces]
    return s


def blade(kind, angle):
    """The semaphore blade, level, then turned. The home signal's is red with a white band and a
    square end; the distant (chain) signal's is yellow with a black chevron and a fishtail."""
    x0, y0, y1, z = PIVOT[0] - 0.10, PIVOT[1] - 0.012, PIVOT[1] + 0.018, PIVOT[2]
    length, w = 0.64, 0.060
    fish = kind == "rail-chain-signal"
    outline = [(x0, z - 0.035), (x0 + length, z - w)]
    if fish:
        outline += [(x0 + length - 0.09, z), (x0 + length, z + w)]
    else:
        outline += [(x0 + length, z + w)]
    outline += [(x0, z + 0.035)]
    s = Solid(0.4)
    col = YELLOW if fish else RED
    bottom = [(x, y0, zz) for x, zz in outline]
    top = [(x, y1, zz) for x, zz in outline]
    n = len(outline)
    for i in range(n):
        j = (i + 1) % n
        s.face([bottom[i], bottom[j], top[j], top[i]], col)
    s.face(bottom, col)
    s.face(top, col)
    fix(s)
    b0, b1 = x0 + length * 0.62, x0 + length * 0.74
    for y in (y0 - 0.003, y1 + 0.003):
        if fish:     # a chevron: a band that points back at the mast
            decal(s, [(b0, y, z - w * 0.9), (b0 + 0.05, y, z - w * 0.9), (b1 + 0.02, y, z), (b0 + 0.05, y, z + w * 0.9),
                      (b0, y, z + w * 0.9), (b1 - 0.03, y, z)], BLACK)
        else:
            decal(s, [(b0, y, z - w * 0.95), (b1, y, z - w * 0.95), (b1, y, z + w * 0.95), (b0, y, z + w * 0.95)], WHITE)
    fix_decals(s)
    # the counterweight and the spectacle arm on the mast's side of the pivot
    arm = box(PIVOT[0] - 0.24, PIVOT[0] - 0.08, PIVOT[1] - 0.010, PIVOT[1] + 0.012, z - 0.022, z + 0.022, IRON, bias=0.35)
    return [turned(s, angle, PIVOT), turned(arm, angle, PIVOT)]


def signal(kind, angle):
    m = [box(-0.15, 0.15, -0.15, 0.15, 0.0, 0.10, STONE, top=(0.62, 0.60, 0.56), bias=-0.5)]
    mast = box(-0.045, 0.045, -0.045, 0.045, 0.10, 1.82, WOOD, top=(0.60, 0.45, 0.28))
    for z in (0.45, 0.75, 1.05):       # ladder rungs on the back
        decal(mast, [(-0.04, -0.049, z), (0.04, -0.049, z), (0.04, -0.049, z + 0.025), (-0.04, -0.049, z + 0.025)], IRON)
    m.append(fix_decals(mast))
    m.append(T.wedge([(-0.06, -0.06, 1.82), (0.06, -0.06, 1.82), (0.06, 0.06, 1.82), (-0.06, 0.06, 1.82)],
                     [(-0.01, -0.01, 1.92), (0.01, -0.01, 1.92), (0.01, 0.01, 1.92), (-0.01, 0.01, 1.92)], BLACK, bias=0.2))
    # the lamp: a black lantern on a bracket, its lens towards the oncoming train
    lx, ly, lz = LAMP_AT
    lamp = box(lx - 0.075, lx + 0.075, ly - 0.105, ly - 0.004, lz - 0.10, lz + 0.09, BLACK, top=(0.15, 0.15, 0.16), bias=0.25)
    k = 12
    decal(lamp, [(lx + math.cos(2 * math.pi * i / k) * 0.055, ly, lz + math.sin(2 * math.pi * i / k) * 0.055) for i in range(k)], GLASS_DARK)
    m.append(fix_decals(lamp))
    m.append(box(lx - 0.09, lx + 0.09, ly - 0.12, ly + 0.01, lz + 0.09, lz + 0.12, BLACK, bias=0.3))
    m.append(box(lx + 0.07, -0.045, ly - 0.07, ly - 0.03, lz - 0.02, lz + 0.02, IRON, bias=0.2))
    m += blade(kind, angle)
    return m


def plank_top(s, x0, x1, y0, y1, z, step, along_y=True):
    """Dark seams across a plank floor."""
    if along_y:
        x = x0 + step
        while x < x1 - 0.02:
            decal(s, [(x - 0.008, y0 + 0.01, z + 0.002), (x + 0.008, y0 + 0.01, z + 0.002), (x + 0.008, y1 - 0.01, z + 0.002),
                      (x - 0.008, y1 - 0.01, z + 0.002)], (0.24, 0.17, 0.10))
            x += step


STOP_LAMPS = [(0.02, -0.84, 1.00), (-0.86, 0.70, 1.66)]     # light1 under the roof, light2 atop the mail crane


def train_stop(paint=(0.95, 0.0, 0.0)):
    """The halt, for a train going north: the track is two tiles to the west (x = -2)."""
    roof = T.paints(paint)
    m = []
    deck = box(-1.0, 0.96, -0.96, 0.96, 0.0, 0.16, (0.42, 0.30, 0.19), top=(0.62, 0.47, 0.30), bias=-1.0)
    plank_top(deck, -1.0, 0.96, -0.96, 0.96, 0.16, 0.17)
    m.append(fix_decals(deck))
    # the edge of the platform along the track, a step lower
    m.append(box(-1.0, -0.92, -0.96, 0.96, 0.0, 0.17, (0.36, 0.25, 0.15), bias=-0.9))
    # the shelter: four posts, a back wall of boards, a bench and a gable roof
    for x in (0.12, 0.84):
        for y in (-0.78, 0.78):
            m.append(box(x - 0.04, x + 0.04, y - 0.04, y + 0.04, 0.16, 1.18, WOOD, bias=0.05))
    wall = box(0.80, 0.86, -0.76, 0.76, 0.16, 1.06, (0.50, 0.37, 0.24), bias=0.0)
    for y in (-0.5, -0.25, 0.0, 0.25, 0.5):
        decal(wall, [(0.796, y - 0.007, 0.18), (0.796, y + 0.007, 0.18), (0.796, y + 0.007, 1.04), (0.796, y - 0.007, 1.04)], (0.27, 0.19, 0.11))
    m.append(fix_decals(wall))
    m.append(box(0.55, 0.78, -0.55, 0.55, 0.36, 0.42, (0.56, 0.41, 0.26), bias=0.1))
    for y in (-0.5, 0.5):
        m.append(box(0.60, 0.72, y - 0.03, y + 0.03, 0.16, 0.36, WOOD, bias=0.08))
    r = Solid(0.9)
    xa, xb, ridge, eave, apex = -0.06, 1.02, 0.48, 1.18, 1.52
    y0, y1 = -0.92, 0.92
    a, b, c = (xa, y0, eave), (xb, y0, eave), (ridge, y0, apex)
    d, e, f = (xa, y1, eave), (xb, y1, eave), (ridge, y1, apex)
    r.face([a, c, f, d], roof[0])            # the slope towards the track
    r.face([c, b, e, f], roof[1])            # the slope away from it
    r.face([a, b, e, d], (0.30, 0.22, 0.14))
    r.face([a, b, c], (0.52, 0.38, 0.24))
    r.face([d, e, f], (0.52, 0.38, 0.24))
    fix(r)
    seam = (0.10, 0.08, 0.07)
    for t in (0.33, 0.66):                   # rows of shingles
        for p, q in ((a, c), (b, c)):
            pz = p[2] + (q[2] - p[2]) * t
            px = p[0] + (q[0] - p[0]) * t
            decal(r, [(px - 0.01, y0 + 0.01, pz - 0.012), (px + 0.01, y0 + 0.01, pz - 0.012), (px + 0.01, y1 - 0.01, pz + 0.012),
                      (px - 0.01, y1 - 0.01, pz + 0.012)], seam)
    m.append(fix_decals(r))
    # a water barrel by the track
    m.append(lathe("z", (-0.60, -0.58, 0.16), (-0.60, -0.58, 0.58), 0.15, 0.15, (0.48, 0.33, 0.19), cap1=(0.20, 0.28, 0.36), n=16, bias=0.1))
    for z in (0.24, 0.50):
        m.append(lathe("z", (-0.60, -0.58, z), (-0.60, -0.58, z + 0.03), 0.157, 0.157, IRON, n=16, bias=0.12, ends=False))
    # the mail crane: a post with two arms over the track's edge and a sack between them
    m.append(box(-0.90, -0.82, 0.66, 0.74, 0.16, 1.58, WOOD, bias=0.2))
    for z in (0.98, 1.44):
        m.append(box(-1.10, -0.82, 0.68, 0.72, z, z + 0.04, IRON, bias=0.25))
    m.append(lathe("z", (-1.07, 0.70, 1.02), (-1.07, 0.70, 1.42), 0.07, 0.085, CANVAS, n=12, bias=0.3))
    # the lanterns
    for x, y, z in STOP_LAMPS:
        m.append(box(x - 0.05, x + 0.05, y - 0.05, y + 0.05, z - 0.07, z + 0.06, (0.78, 0.62, 0.28), top=BLACK, bias=0.6))
        m.append(box(x - 0.065, x + 0.065, y - 0.065, y + 0.065, z + 0.06, z + 0.09, BLACK, bias=0.65))
    return m


# ---------------------------------------------------------------------------- drawing

def to_pil(surf):
    surf.flush()
    return Image.frombuffer("RGBa", (surf.get_width(), surf.get_height()), bytes(surf.get_data()), "raw", "BGRa",
                            surf.get_stride(), 1).convert("RGBA")


def render(model, orient, mode, w, h, ox, oy):
    surf = cairo.ImageSurface(cairo.FORMAT_ARGB32, w, h)
    c = cairo.Context(surf)
    if mode == "shadow":
        T.draw_shadow(c, model, orient, ox, oy)
    else:
        T.draw_frame(c, model, orient, ox, oy, mode=mode)
    return to_pil(surf)


def spot(p, orient, ox, oy):
    """Where a point of the model lands in the picture when the model faces `orient`."""
    a = 2 * math.pi * orient
    return T.project(T.rotate(p, math.cos(a), math.sin(a)), ox, oy)


def glow(colour, at, w, h):
    """A lit lens: a bright disc in the lamp's colour with a soft halo, for the glow layer."""
    surf = cairo.ImageSurface(cairo.FORMAT_ARGB32, w, h)
    c = cairo.Context(surf)
    x, y = at
    halo = cairo.RadialGradient(x, y, 2, x, y, 15)
    halo.add_color_stop_rgba(0, *colour, 0.75)
    halo.add_color_stop_rgba(1, *colour, 0.0)
    c.set_source(halo)
    c.arc(x, y, 15, 0, 2 * math.pi)
    c.fill()
    c.set_source_rgb(*(0.55 + 0.45 * v for v in colour))
    c.arc(x, y, 5.6, 0, 2 * math.pi)
    c.fill()
    c.set_source_rgb(1, 1, 1)
    c.arc(x - 1.2, y - 1.2, 1.5, 0, 2 * math.pi)
    c.fill()
    return to_pil(surf)


def pack(name, rows, ox, oy, half=False):
    """Rows (one a direction) of pictures drawn about the same origin into one sheet whose cells
    are the box around everything drawn (an even number of pixels each way). With half, the sheet
    is kept at half the size and drawn at scale 1 (shadows). Returns the sheet's entry."""
    boxes = [im.getbbox() for row in rows for im in row if im.getbbox()]
    x0, y0 = min(b[0] for b in boxes), min(b[1] for b in boxes)
    x1, y1 = max(b[2] for b in boxes), max(b[3] for b in boxes)
    x1 += (x1 - x0) % 2
    y1 += (y1 - y0) % 2
    fw, fh = x1 - x0, y1 - y0
    sheet = Image.new("RGBA", (fw * len(rows[0]), fh * len(rows)), (0, 0, 0, 0))
    for r, row in enumerate(rows):
        for f, im in enumerate(row):
            sheet.paste(im.crop((x0, y0, x1, y1)), (f * fw, r * fh))
    k = 2 if half else 1
    if half:
        sheet = sheet.convert("RGBa").reduce(2).convert("RGBA")
    rel = f"entity/signals/{name}.png"
    sheet.save(os.path.join(ROOT, "graphics", rel), optimize=True)
    return dict(file=rel, width=fw // k, height=fh // k, frames=len(rows[0]), ways=len(rows),
                shift=(((x0 + x1) / 2 - ox) / TILE, ((y0 + y1) / 2 - oy) / TILE), scale=0.5 * k,
                box=((x0 - ox) / TILE, (y0 - oy) / TILE, (x1 - ox) / TILE, (y1 - oy) / TILE))


def icon(model, orient, name, lamp=None):
    """A 64 px icon: the thing drawn large, cut to what was drawn and fitted into the square."""
    W, H, OX, OY = 512, 512, 256, 400
    big = render(model, orient, "full", W, H, OX, OY)
    if lamp:
        big.alpha_composite(glow(LAMP[lamp], spot(LAMP_AT, orient, OX, OY), W, H))
    big = big.crop(big.getbbox())
    k = min(60 / big.width, 60 / big.height)
    small = big.resize((max(1, round(big.width * k)), max(1, round(big.height * k))), Image.LANCZOS)
    out = Image.new("RGBA", (64, 64), (0, 0, 0, 0))
    out.alpha_composite(small, ((64 - small.width) // 2, (64 - small.height) // 2))
    out.save(os.path.join(ROOT, "graphics", "icons", name + ".png"))


def entry(key, sp, extra=""):
    return (f'  ["{key}"] = {{filename = "__GoldRush__/graphics/{sp["file"]}", width = {sp["width"]}, height = {sp["height"]}, '
            f'frame_count = {sp["frames"]}, direction_count = {sp["ways"]}, line_length = {sp["frames"]}, '
            f'shift = {{{sp["shift"][0]:.4f}, {sp["shift"][1]:.4f}}}, scale = {sp["scale"]:g}{extra}}},')


def signals(lines):
    W, H, OX, OY = 256, 256, 128, 176
    for kind, states in STATES.items():
        models = {angle: signal(kind, angle) for angle in sorted({a for _, a in states})}
        body, lights, shadow = [], [], []
        for d in range(WAYS):
            o = d / WAYS
            body.append([render(models[a], o, "full", W, H, OX, OY) for _, a in states])
            shadow.append([render(models[a], o, "shadow", W + 128, H, OX, OY) for _, a in states])
            at = spot(LAMP_AT, o, OX, OY)
            lights.append([glow(LAMP[s], at, W, H) if s in LAMP else Image.new("RGBA", (W, H)) for s, _ in states])
        lines.append(entry(kind, pack(kind, body, OX, OY)))
        lines.append(entry(kind + "-lights", pack(kind + "-lights", lights, OX, OY)))
        lines.append(entry(kind + "-shadow", pack(kind + "-shadow", shadow, OX, OY, half=True)))
        frames = ", ".join(f"{s} = {i}" for i, (s, _) in enumerate(states))
        lines.append(f'  ["{kind}-frames"] = {{{frames}}},')
        icon(models[45] if kind == "rail-chain-signal" else models[0], 0.0, kind, "yellow" if kind == "rail-chain-signal" else "red")
        print("drew", kind)


def stop(lines):
    W, H, OX, OY = 384, 384, 192, 232
    model = train_stop()
    ways = ("north", "east", "south", "west")
    # The four ways side by side, each one a picture of its own (count 4, one row).
    body = [[render(model, i / 4, "body", W, H, OX, OY) for i in range(4)]]
    mask = [[render(model, i / 4, "mask", W, H, OX, OY) for i in range(4)]]
    shadow = [[render(model, i / 4, "shadow", W + 160, H, OX, OY) for i in range(4)]]
    b = pack("train-stop", body, OX, OY)
    lines.append(entry("train-stop", b))
    lines.append(entry("train-stop-mask", pack("train-stop-mask", mask, OX, OY)))
    lines.append(entry("train-stop-shadow", pack("train-stop-shadow", shadow, OX, OY, half=True)))
    # The lanterns: one small lit picture each (warm, and red), placed per way.
    for name, col in (("train-stop-lamp", (1.0, 0.80, 0.42)), ("train-stop-lamp-red", (1.0, 0.18, 0.10))):
        g = glow(col, (16, 16), 32, 32)
        g.save(os.path.join(OUT, name + ".png"), optimize=True)
        lines.append(f'  ["{name}"] = {{filename = "__GoldRush__/graphics/entity/signals/{name}.png", width = 32, height = 32, scale = 0.5}},')
    for n, p in enumerate(STOP_LAMPS):
        at = []
        for i, way in enumerate(ways):
            x, y = spot(p, i / 4, OX, OY)
            at.append(f"{way} = {{{(x - OX) / TILE:.4f}, {(y - OY) / TILE:.4f}}}")
        lines.append(f'  ["train-stop-light{n + 1}"] = {{{", ".join(at)}}},')
    # How far each way's picture reaches, for the game's drawing box.
    boxes = []
    for i, way in enumerate(ways):
        bb = body[0][i].getbbox()
        boxes.append(f"{way} = {{{{{(bb[0] - OX) / TILE:.3f}, {(bb[1] - OY) / TILE:.3f}}}, {{{(bb[2] - OX) / TILE:.3f}, {(bb[3] - OY) / TILE:.3f}}}}}")
    lines.append(f'  ["train-stop-drawing-boxes"] = {{{", ".join(boxes)}}},')
    icon(model, 0.125, "train-stop")
    print("drew train-stop")


def main():
    os.makedirs(OUT, exist_ok=True)
    lines = ["-- Generated by art/make_signals.py. Do not edit by hand.",
             "-- The rail signals (sixteen ways, a picture for each state) and the train stop (four ways).", "return {"]
    signals(lines)
    stop(lines)
    lines.append("}")
    with open(os.path.join(ROOT, "graphics", "signals.lua"), "w") as f:
        f.write("\n".join(lines) + "\n")


# ---------------------------------------------------------------------------- looking it over

def look(folder):
    """Every way of each signal in each state, and the stop four ways, as the game lays the
    layers over each other, on the ground colour (with a dark band for the track beside it)."""
    import re
    from PIL import ImageDraw
    os.makedirs(folder, exist_ok=True)
    text = open(os.path.join(ROOT, "graphics", "signals.lua")).read()
    def spec(key):
        line = re.search(r'\["' + key + r'"\] = \{(.*)\},\n', text).group(1)
        num = lambda k: float(re.search(k + r" = ([-\d.]+)", line).group(1))
        m = re.search(r"shift = \{([-\d.]+), ([-\d.]+)\}", line)
        sx, sy = map(float, m.groups()) if m else (0.0, 0.0)
        return dict(file=re.search(r'filename = "__GoldRush__/(.*?)"', line).group(1), w=int(num("width")),
                    h=int(num("height")), shift=(sx, sy), scale=num("scale"))
    def cell(sp, col, row):
        im = Image.open(os.path.join(ROOT, sp["file"])).convert("RGBA")
        im = im.crop((col * sp["w"], row * sp["h"], (col + 1) * sp["w"], (row + 1) * sp["h"]))
        k = sp["scale"] / 0.5
        if k != 1:
            im = im.convert("RGBa").resize((round(im.width * k), round(im.height * k)), Image.BILINEAR).convert("RGBA")
        return im, sp["shift"]
    def lay(canvas, ox, oy, im, shift, shadow=False):
        if shadow:
            im.putalpha(im.getchannel("A").point(lambda a: a // 2))
        canvas.alpha_composite(im, (round(ox + shift[0] * TILE - im.width / 2), round(oy + shift[1] * TILE - im.height / 2)))
    ground = (104, 92, 58, 255)
    for kind, states in STATES.items():
        cw, ch = 192, 200
        sheet = Image.new("RGBA", (cw * len(states), ch * WAYS), ground)
        for r in range(WAYS):
            for f in range(len(states)):
                ox, oy = f * cw + 64, r * ch + 150
                lay(sheet, ox, oy, *cell(spec(kind + "-shadow"), f, r), shadow=True)
                lay(sheet, ox, oy, *cell(spec(kind), f, r))
                lay(sheet, ox, oy, *cell(spec(kind + "-lights"), f, r))
        sheet.convert("RGB").save(os.path.join(folder, kind + ".png"))
    sheet = Image.new("RGBA", (4 * 320, 320), ground)
    for i in range(4):
        ox, oy = i * 320 + 160, 180
        rail = [(-2, 0), (0, -2), (2, 0), (0, 2)][i]       # where the track runs for each way
        dr = ImageDraw.Draw(sheet)
        if rail[0]:
            dr.rectangle([ox + (rail[0] - 0.8) * 64, 0, ox + (rail[0] + 0.8) * 64, 320], fill=(70, 56, 40, 255))
        else:
            dr.rectangle([i * 320, oy + (rail[1] - 0.8) * 64, i * 320 + 319, oy + (rail[1] + 0.8) * 64], fill=(70, 56, 40, 255))
        lay(sheet, ox, oy, *cell(spec("train-stop-shadow"), i, 0), shadow=True)
        lay(sheet, ox, oy, *cell(spec("train-stop"), i, 0))
        paint, sh = cell(spec("train-stop-mask"), i, 0)
        r, g, b, a = paint.split()
        tint = (0.80, 0.18, 0.12)
        paint = Image.merge("RGBA", [ch_.point(lambda v, t=t: round(v * t)) for ch_, t in zip((r, g, b), tint)] + [a])
        lay(sheet, ox, oy, paint, sh)
        lamp = spec("train-stop-lamp")
        for n in (1, 2):
            at = re.search(r'\["train-stop-light' + str(n) + r'"\] = \{(.*)\},', text).group(1)
            way = ("north", "east", "south", "west")[i]
            x, y = map(float, re.search(way + r" = \{([-\d.]+), ([-\d.]+)\}", at).groups())
            im = Image.open(os.path.join(ROOT, lamp["file"])).convert("RGBA")
            lay(sheet, ox, oy, im, (x, y))
    sheet.convert("RGB").save(os.path.join(folder, "train-stop.png"))


if __name__ == "__main__":
    if len(sys.argv) > 2 and sys.argv[1] == "look":
        look(sys.argv[2])
    else:
        main()
