#!/usr/bin/env python3
"""The track: an earth-and-gravel roadbed, dark hewn ties, iron rails, and a timber stop where
the line ends.

Usage: python3 art/make_rails.py            writes graphics/entity/rails/ and graphics/rails.lua
       python3 art/make_rails.py look DIR   also puts a few pieces together into DIR
       FACTORIO_DATA=/path/to/Factorio/data points it at the game, if it isn't where Steam puts it.

The base game keeps every piece of track (straight, diagonal, the curves, each in several
variations) in a handful of big sheets, one sheet per layer: the roadbed, the ties, the plates,
the rails. This script makes sheets of exactly the same layout, so prototypes/redraw.lua only
has to change the file names and every piece lines up as it always did.

It needs the game's own sheets to do that, and uses one thing from them: the outline of each
layer (which pixels the roadbed, a tie or a rail covers). None of the base game's colour or
texture is kept. Each outline is filled with this script's own material, and the relief (a lit
edge, a shaded edge) is worked out from the outline alone. The stops at the ends of the line
are not the base game's shapes at all: they are drawn here.

Elevated rails (the Elevated Rails mod) are separate sheets and are left as they are.
"""
import math, os, random, sys
from multiprocessing import Pool

import cairo
from PIL import Image, ImageChops, ImageFilter

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "graphics", "entity", "rails")
DATA = os.environ.get("FACTORIO_DATA") or os.path.expanduser("~/.local/share/Steam/steamapps/common/Factorio/data")
BASE = os.path.join(DATA, "base", "graphics", "entity", "rails", "rail")
Image.MAX_IMAGE_PIXELS = None


def rgb(h): return tuple(int(h[i:i + 2], 16) for i in (0, 2, 4))
def shade(c, k): return tuple(max(0, min(255, int(round(v * k)))) for v in c)


# Materials -------------------------------------------------------------------------------------
def gravel(seed, ground, tones, lo, hi, n, size=512):
    """A square of roadbed that repeats without a seam: stones scattered over packed earth."""
    rnd = random.Random(seed)
    s = cairo.ImageSurface(cairo.FORMAT_RGB24, size, size)
    c = cairo.Context(s)
    c.set_source_rgb(*[v / 255 for v in ground]); c.paint()
    for _ in range(n):
        x, y, r = rnd.random() * size, rnd.random() * size, lo + (hi - lo) * rnd.random() ** 2
        k = rnd.randint(5, 7)
        a0 = rnd.random() * 6.283
        pts = [(math.cos(a0 + 6.283 * i / k) * r * rnd.uniform(0.7, 1.1), math.sin(a0 + 6.283 * i / k) * r * rnd.uniform(0.6, 1.0)) for i in range(k)]
        col = shade(rnd.choice(tones), rnd.uniform(0.92, 1.08))
        for ox in (-size, 0, size):
            for oy in (-size, 0, size):
                if not (-hi < x + ox < size + hi and -hi < y + oy < size + hi):
                    continue
                # the stone's shaded underside, then the stone
                for dy, cc in ((1.6, shade(ground, 0.62)), (0, col)):
                    c.move_to(x + ox + pts[0][0], y + oy + pts[0][1] + dy)
                    for px, py in pts[1:]:
                        c.line_to(x + ox + px, y + oy + py + dy)
                    c.close_path()
                    c.set_source_rgb(*[v / 255 for v in cc]); c.fill()
    return Image.frombuffer("RGBA", (size, size), bytes(s.get_data()), "raw", "BGRA", 0, 1).convert("RGB")


def mottle(seed, colour, spread, n, lo, hi, size=512):
    """A flat material with soft patches: weathered timber, iron going to rust."""
    rnd = random.Random(seed)
    s = cairo.ImageSurface(cairo.FORMAT_RGB24, size, size)
    c = cairo.Context(s)
    c.set_source_rgb(*[v / 255 for v in colour]); c.paint()
    for _ in range(n):
        x, y, r = rnd.random() * size, rnd.random() * size, rnd.uniform(lo, hi)
        col = shade(colour, 1 + rnd.uniform(-spread, spread))
        for ox in (-size, 0, size):
            for oy in (-size, 0, size):
                c.save(); c.translate(x + ox, y + oy); c.rotate(rnd.random() * 3.14); c.scale(1, 0.45)
                c.arc(0, 0, r, 0, 6.2832); c.restore()
                c.set_source_rgba(col[0] / 255, col[1] / 255, col[2] / 255, 0.55); c.fill()
    return Image.frombuffer("RGBA", (size, size), bytes(s.get_data()), "raw", "BGRA", 0, 1).convert("RGB")


EARTH = rgb("5f5243")
STONES = [rgb("8a7c68"), rgb("9a8b74"), rgb("76695a"), rgb("a39680"), rgb("6c6257")]
MATERIALS = {
    # the bed: stones thrown over earth. The inside is trodden finer and darker between the ties.
    "bed": lambda: gravel(11, EARTH, STONES, 2.5, 6.5, 2600),
    "inside": lambda: gravel(12, shade(EARTH, 0.9), [shade(t, 0.88) for t in STONES], 2.0, 4.5, 3600),
    "tie": lambda: mottle(13, rgb("553a28"), 0.16, 900, 6, 22),
    "plate": lambda: mottle(14, rgb("4a3d38"), 0.14, 700, 4, 12),
    "rail": lambda: mottle(15, rgb("b9b4aa"), 0.05, 400, 6, 30),
    # what is left when track is torn up or wrecked
    "old-tie": lambda: mottle(16, rgb("5d4a3c"), 0.2, 900, 6, 22),
    "old-plate": lambda: mottle(17, rgb("59402f"), 0.2, 700, 4, 12),
    "old-rail": lambda: mottle(18, rgb("8a6248"), 0.14, 500, 5, 20),
}

# sheet -> (material, depth of the relief in pixels, how strong the lit and shaded edges are)
SHEETS = {
    "rail-stone-path.png": ("bed", 2, 0.10, 0.30),
    "rail-stone-path-inside.png": ("inside", 2, 0.0, 0.25),
    "rail-ties.png": ("tie", 2, 0.34, 0.45),
    "rail-backplates.png": ("plate", 1, 0.30, 0.40),
    "rail-metals.png": ("rail", 1, 0.0, 0.0),
    "remnants/rail-remnants-stone-path.png": ("bed", 2, 0.10, 0.30),
    "remnants/rail-remnants-stone-path-inside.png": ("inside", 2, 0.0, 0.25),
    "remnants/rail-remnants-ties.png": ("old-tie", 2, 0.30, 0.45),
    "remnants/rail-remnants-backplates.png": ("old-plate", 1, 0.25, 0.40),
    "remnants/rail-remnants-metals.png": ("old-rail", 1, 0.0, 0.0),
}
ENDINGS = ("rail-endings-background.png", "rail-endings-foreground.png")


def tiled(tex, size):
    out = Image.new("RGB", size)
    for y in range(0, size[1], tex.height):
        for x in range(0, size[0], tex.width):
            out.paste(tex, (x, y))
    return out


def grey3(im): return Image.merge("RGB", (im, im, im))


def cover(name):
    """One sheet: the base game's outline, this script's material."""
    material, depth, lit, dark = SHEETS[name]
    alpha = Image.open(os.path.join(BASE, name)).convert("RGBA").getchannel("A")
    out = tiled(MATERIALS[material](), alpha.size)
    solid = alpha.point(lambda a: 255 if a > 150 else 0)
    if material in ("rail", "old-rail"):
        # the worn top of the rail runs bright down the middle
        core = solid.filter(ImageFilter.MinFilter(3)).filter(ImageFilter.GaussianBlur(0.6))
        out = ImageChops.add(out, grey3(core.point(lambda a: a * 46 // 255)))
        edge = ImageChops.subtract(solid, solid.filter(ImageFilter.MinFilter(3)))
        out = ImageChops.subtract(out, grey3(edge.point(lambda a: a * 34 // 255)))
    else:
        # light comes from the upper left: edges facing it catch it, edges facing away are dark
        up = ImageChops.subtract(solid, ImageChops.offset(solid, depth, depth)).filter(ImageFilter.GaussianBlur(0.5))
        down = ImageChops.subtract(solid, ImageChops.offset(solid, -depth, -depth)).filter(ImageFilter.GaussianBlur(0.5))
        if lit:
            out = ImageChops.add(out, grey3(up.point(lambda a: int(a * lit * 0.5))))
        out = ImageChops.subtract(out, grey3(down.point(lambda a: int(a * dark * 0.5))))
    # the soft fringe of each outline is its shadow on the ground: darker as it thins
    out = ImageChops.multiply(out, grey3(alpha.point(lambda a: 90 + a * 165 // 255)))
    out.putalpha(alpha)
    path = os.path.join(OUT, name)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    small(out).save(path, optimize=True)
    return name


def small(im):
    """256 colours and their transparency: the sheets are big, and flat colour doesn't need more."""
    return im.quantize(colors=256, method=Image.Quantize.FASTOCTREE, dither=Image.Dither.NONE)


# The end of the line ---------------------------------------------------------------------------
# Sixteen pictures in a row, one for each way a line can end, turning clockwise from north. The
# end of the rails is at the middle of each; the ground is drawn a little flattened top to bottom,
# as the base game draws its track (the gauge is 76 pixels across the page and 64 up it).
CELL, WAYS, FLAT = 256, 16, 0.84
MIDDLE = (128.0, 135.0)
TIMBER, TIMBER_END = rgb("6d4a2c"), rgb("4a301b")


def ground_point(way, u, v):
    """u pixels past the end of the rails, v pixels to the right of the line, on the page."""
    a = way * 2 * math.pi / WAYS
    dx, dy = math.sin(a), -math.cos(a)
    return (MIDDLE[0] + u * dx - v * dy, MIDDLE[1] + (u * dy + v * dx) * FLAT)


def prism(c, way, u0, u1, v0, v1, z0, z1, colour):
    """A squared timber lying on (or standing from) the ground."""
    foot = [ground_point(way, u, v) for u, v in ((u0, v0), (u1, v0), (u1, v1), (u0, v1))]
    for i in range(4):                                  # the sides
        (ax, ay), (bx, by) = foot[i], foot[(i + 1) % 4]
        nx, ny = by - ay, -(bx - ax)                    # outward normal on the page (winding is clockwise)
        if ny <= 0:
            continue                                    # faces away from the viewer
        k = 0.62 if nx < 0 else 0.48                    # the side towards the light is the brighter
        c.move_to(ax, ay - z0); c.line_to(bx, by - z0); c.line_to(bx, by - z1); c.line_to(ax, ay - z1); c.close_path()
        c.set_source_rgb(*[v / 255 * k for v in colour]); c.fill_preserve()
        c.set_source_rgb(*[v / 255 * 0.3 for v in colour]); c.set_line_width(0.8); c.stroke()
    c.move_to(foot[0][0], foot[0][1] - z1)
    for x, y in foot[1:]:
        c.line_to(x, y - z1)
    c.close_path()
    c.set_source_rgb(*[v / 255 for v in colour]); c.fill_preserve()
    c.set_source_rgb(*[v / 255 * 0.4 for v in colour]); c.set_line_width(0.8); c.stroke()


def ending(way, front):
    s = cairo.ImageSurface(cairo.FORMAT_ARGB32, CELL, CELL)
    c = cairo.Context(s)
    rnd = random.Random(700 + way)
    if not front:
        # a bank of earth and stones heaped past the last tie
        heap = []
        for _ in range(230):
            u = rnd.uniform(-6, 40)
            reach = 50 * math.sqrt(max(0.0, 1 - ((u - 14) / 28) ** 2))
            v = rnd.uniform(-reach, reach)
            heap.append((u, v, rnd.uniform(3, 7.5)))
        heap.sort(key=lambda p: ground_point(way, p[0], p[1])[1])
        for u, v, r in heap:
            x, y = ground_point(way, u, v)
            rise = 9 * max(0.0, 1 - ((u - 16) / 24) ** 2) * max(0.0, 1 - (v / 52) ** 2)      # the heap is highest in the middle
            k = rnd.randint(5, 7)
            a0 = rnd.random() * 6.283
            pts = [(x + math.cos(a0 + 6.283 * i / k) * r * rnd.uniform(0.7, 1.1), y - rise + math.sin(a0 + 6.283 * i / k) * r * rnd.uniform(0.6, 1.0)) for i in range(k)]
            col = shade(rnd.choice(STONES + [EARTH, EARTH]), rnd.uniform(0.9, 1.1) * (0.86 + 0.03 * rise))
            for dy, cc in ((1.8, shade(EARTH, 0.55)), (0, col)):
                c.move_to(pts[0][0], pts[0][1] + dy)
                for px, py in pts[1:]:
                    c.line_to(px, py + dy)
                c.close_path()
                c.set_source_rgb(*[v / 255 for v in cc]); c.fill()
    else:
        # the stop: two posts set in the bank, a baulk bolted across them, and a sleeper laid over the rails
        parts = [
            (2, 13, -50, 50, 3, 12, TIMBER),            # the sleeper across the rail ends
            (15, 25, -43, -33, 0, 34, TIMBER_END),      # the posts
            (15, 25, 33, 43, 0, 34, TIMBER_END),
            (11, 16, -52, 52, 20, 31, shade(TIMBER, 1.08)),   # the baulk
        ]
        order = sorted(parts, key=lambda p: ground_point(way, (p[0] + p[1]) / 2, 0)[1] + 0.01 * p[4])
        for p in order:
            prism(c, way, *p)
        # iron straps where the baulk is bolted to the posts
        for v in (-38, 38):
            x, y = ground_point(way, 13.5, v)
            c.rectangle(x - 2.5, y - 30, 5, 9); c.set_source_rgb(0.16, 0.15, 0.15); c.fill()
    return Image.frombuffer("RGBa", (CELL, CELL), bytes(s.get_data()), "raw", "BGRa", 0, 1).convert("RGBA")


def endings(name):
    front = name.endswith("foreground.png")
    sheet = Image.new("RGBA", (CELL * WAYS, CELL))
    for way in range(WAYS):
        sheet.paste(ending(way, front), (way * CELL, 0))
    sheet.save(os.path.join(OUT, name), optimize=True)
    return name


def work(name):
    return endings(name) if name in ENDINGS else cover(name)


def write_lua(names):
    lines = ["-- Written by art/make_rails.py. The base game's track sheets that Gold Rush has its own copy of.", "return {"]
    for n in sorted(names):
        lines.append(f'  ["{n}"] = true,')
    lines.append("}")
    with open(os.path.join(ROOT, "graphics", "rails.lua"), "w") as f:
        f.write("\n".join(lines) + "\n")


def look(folder):
    """Put pieces together the way the game does, on grass and on sand."""
    os.makedirs(folder, exist_ok=True)
    order = ["rail-stone-path.png", "rail-stone-path-inside.png", "rail-ties.png", "rail-backplates.png", "rail-metals.png"]
    sheets = [Image.open(os.path.join(OUT, n)).convert("RGBA") for n in order]
    wreck = [Image.open(os.path.join(OUT, "remnants", "rail-remnants-" + n[5:])).convert("RGBA") for n in order]
    ends = [Image.open(os.path.join(OUT, n)).convert("RGBA") for n in ENDINGS]
    out = Image.new("RGBA", (1600, 1300), (104, 110, 62, 255))
    out.paste((176, 150, 104, 255), (800, 0, 1600, 1300))
    def put(layers, box, at):
        for im in layers:
            out.alpha_composite(im.crop(box), at)
    for k, x in enumerate((0, 800)):
        put(sheets, (0, 256, 256, 512), (x + 20, 20))
        put(sheets, (0, 256, 256, 512), (x + 20, 276))
        put(sheets, (0, 2048, 384, 2432), (x + 250, 20))
        put(sheets, (2048, 1536, 2560, 2048), (x + 300, 330))
        put(wreck, (0, 0, 512, 512), (x + 20, 600))
        for i in range(16):
            cx, cy = x + 20 + (i % 4) * 190, 860 + (i // 4) * 105
            out.alpha_composite(ends[0].crop((i * 256, 40, i * 256 + 256, 230)).resize((190, 141)), (cx, cy))
            out.alpha_composite(ends[1].crop((i * 256, 40, i * 256 + 256, 230)).resize((190, 141)), (cx, cy))
    out.save(os.path.join(folder, "rails.png"))


def main():
    if not os.path.isdir(BASE):
        sys.exit(f"the game's track sheets are not at {BASE}; set FACTORIO_DATA")
    os.makedirs(os.path.join(OUT, "remnants"), exist_ok=True)
    names = list(SHEETS) + list(ENDINGS)
    with Pool(min(6, os.cpu_count() or 2)) as pool:
        for n in pool.imap_unordered(work, names):
            print("  " + n, os.path.getsize(os.path.join(OUT, n)) // 1024, "KB")
    write_lua(names)
    print("wrote", len(names), "sheets")


if __name__ == "__main__":
    main()
    if len(sys.argv) > 2 and sys.argv[1] == "look":
        look(sys.argv[2])
