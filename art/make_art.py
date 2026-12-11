#!/usr/bin/env python3
"""Draws every Gold Rush sprite and icon from scratch with cairo.

Usage: python3 art/make_art.py
Writes PNGs under graphics/ and graphics/sprites.lua (sizes and shifts used by data.lua).
Everything is seeded, so the output is identical on every run.
"""
import math, os, random
import cairo
from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "graphics")
TILE = 64  # pixels per tile at scale 0.5
SPRITES = {}  # name -> dict(file, width, height, shift)
# Town life: while a building is drawn, its lit windows and the tops of its chimneys are noted
# here (in pixels). When the building is registered they become a "-glow" picture of just the
# windows (the game shows it at night as if lit from inside), where its smoke rises, and where
# its light falls on the street.
LIT, STACKS, PENDING = [], [], {}


def mark_lit(c, x, y, w, h):
    x0, y0 = c.user_to_device(x, y)
    LIT.append((x0, y0, w, h))


def mark_stack(c, x, y):
    STACKS.append(c.user_to_device(x, y))


def rgb(h):
    h = h.lstrip("#")
    return tuple(int(h[i:i + 2], 16) / 255 for i in (0, 2, 4))


def shade(c, f):
    return tuple(max(0, min(1, v * f)) for v in c)


def mix(a, b, t):
    return tuple(a[i] * (1 - t) + b[i] * t for i in range(3))


def new(w, h):
    s = cairo.ImageSurface(cairo.FORMAT_ARGB32, int(w), int(h))
    c = cairo.Context(s)
    c.set_antialias(cairo.ANTIALIAS_BEST)
    return s, c


def save(surface, rel):
    path = os.path.join(OUT, rel)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    surface.write_to_png(path)
    if rel.startswith("entity/") and not rel.endswith("-shadow.png"):
        PENDING.clear()
        PENDING.update(rel=rel, lit=list(LIT), stacks=list(STACKS), surface=surface)
        del LIT[:]
        del STACKS[:]


def poly(c, pts):
    c.move_to(*pts[0])
    for p in pts[1:]:
        c.line_to(*p)
    c.close_path()


def fill(c, col, a=1.0):
    c.set_source_rgba(col[0], col[1], col[2], a)
    c.fill()


def stroke(c, col, w=1.0, a=1.0):
    c.set_source_rgba(col[0], col[1], col[2], a)
    c.set_line_width(w)
    c.stroke()


def fill_stroke(c, col, edge, w=1.0):
    c.set_source_rgb(*col)
    c.fill_preserve()
    stroke(c, edge, w)


# ---------------------------------------------------------------------------- textures

def planks(c, rnd, x, y, w, h, base, size=9, vertical=False, gap=0.55):
    """Weathered boards filling a rectangle."""
    c.save()
    c.rectangle(x, y, w, h)
    c.clip()
    n = int((w if vertical else h) / size) + 1
    for i in range(n):
        col = shade(base, 0.86 + rnd.random() * 0.28)
        if vertical:
            c.rectangle(x + i * size, y, size, h)
        else:
            c.rectangle(x, y + i * size, w, size)
        fill(c, col)
        # grain
        for _ in range(3):
            g = shade(col, 0.8 + rnd.random() * 0.3)
            if vertical:
                gx = x + i * size + rnd.random() * size
                c.move_to(gx, y + rnd.random() * h * 0.5)
                c.line_to(gx, y + h * (0.5 + rnd.random() * 0.5))
            else:
                gy = y + i * size + rnd.random() * size
                c.move_to(x + rnd.random() * w * 0.5, gy)
                c.line_to(x + w * (0.5 + rnd.random() * 0.5), gy)
            stroke(c, g, 0.7, 0.6)
        # seam
        if vertical:
            c.move_to(x + i * size, y); c.line_to(x + i * size, y + h)
        else:
            c.move_to(x, y + i * size); c.line_to(x + w, y + i * size)
        stroke(c, shade(base, 0.45), 1.0, gap + 0.3)
        # board ends
        if not vertical and rnd.random() < 0.6:
            ex = x + rnd.random() * w
            c.move_to(ex, y + i * size); c.line_to(ex, y + (i + 1) * size)
            stroke(c, shade(base, 0.5), 0.8, 0.7)
    c.restore()


def shingles(c, rnd, x, y, w, h, base, row=9, tile_w=11):
    c.save()
    c.rectangle(x, y, w, h)
    c.clip()
    rows = int(h / row) + 2
    for r in range(rows):
        off = (r % 2) * tile_w / 2
        for i in range(-1, int(w / tile_w) + 2):
            col = shade(base, 0.8 + rnd.random() * 0.35)
            c.rectangle(x + i * tile_w + off, y + r * row, tile_w - 0.6, row + 2)
            fill(c, col)
        c.move_to(x, y + r * row); c.line_to(x + w, y + r * row)
        stroke(c, shade(base, 0.4), 1.2, 0.8)
    c.restore()


def bricks(c, rnd, x, y, w, h, base, row=8, bw=17):
    c.save()
    c.rectangle(x, y, w, h)
    c.clip()
    c.rectangle(x, y, w, h); fill(c, shade(base, 0.55))
    for r in range(int(h / row) + 1):
        off = (r % 2) * bw / 2
        for i in range(-1, int(w / bw) + 2):
            c.rectangle(x + i * bw + off + 0.6, y + r * row + 0.6, bw - 1.2, row - 1.2)
            fill(c, shade(base, 0.85 + rnd.random() * 0.3))
    c.restore()


def vgrad(c, x, y, w, h, top_a, bot_a, col=(0, 0, 0)):
    g = cairo.LinearGradient(0, y, 0, y + h)
    g.add_color_stop_rgba(0, col[0], col[1], col[2], top_a)
    g.add_color_stop_rgba(1, col[0], col[1], col[2], bot_a)
    c.rectangle(x, y, w, h)
    c.set_source(g)
    c.fill()


def text_center(c, s, cx, cy, size, col, font="Noto Serif", bold=True, max_w=None):
    c.select_font_face(font, cairo.FONT_SLANT_NORMAL, cairo.FONT_WEIGHT_BOLD if bold else cairo.FONT_WEIGHT_NORMAL)
    c.set_font_size(size)
    ext = c.text_extents(s)
    if max_w and ext.width > max_w:
        size *= max_w / ext.width
        c.set_font_size(size)
        ext = c.text_extents(s)
    c.move_to(cx - ext.width / 2 - ext.x_bearing, cy - ext.height / 2 - ext.y_bearing)
    c.set_source_rgb(*col)
    c.show_text(s)


def window(c, x, y, w, h, lit=True):
    c.rectangle(x - 2, y - 2, w + 4, h + 4); fill(c, rgb("3a2616"))
    g = cairo.LinearGradient(x, y, x + w, y + h)
    if lit:
        g.add_color_stop_rgb(0, *rgb("ffd98a")); g.add_color_stop_rgb(1, *rgb("c9892f"))
    else:
        g.add_color_stop_rgb(0, *rgb("6f8a94")); g.add_color_stop_rgb(1, *rgb("2f4048"))
    c.rectangle(x, y, w, h); c.set_source(g); c.fill()
    c.move_to(x + w / 2, y); c.line_to(x + w / 2, y + h)
    c.move_to(x, y + h / 2); c.line_to(x + w, y + h / 2)
    stroke(c, rgb("3a2616"), 1.6)
    c.rectangle(x - 3, y + h + 2, w + 6, 3); fill(c, rgb("d8c7a0"))
    if lit:
        mark_lit(c, x, y, w, h)


def door(c, x, y, w, h, col):
    c.rectangle(x - 3, y - 3, w + 6, h + 3); fill(c, rgb("2e1d10"))
    c.rectangle(x, y, w, h); fill(c, col)
    for i in (0, 1):
        c.rectangle(x + 3 + i * (w / 2), y + 4, w / 2 - 6, h * 0.42); stroke(c, shade(col, 0.6), 1.2)
        c.rectangle(x + 3 + i * (w / 2), y + h * 0.54, w / 2 - 6, h * 0.38); stroke(c, shade(col, 0.6), 1.2)
    c.arc(x + w - 5, y + h * 0.52, 1.6, 0, 7); fill(c, rgb("e3c15a"))


# ---------------------------------------------------------------------------- buildings

def register(name, rel, w, h, px, py):
    """px, py: the image point that should sit on the entity's position."""
    SPRITES[name] = dict(file=rel, width=int(w), height=int(h),
                         shift=((w / 2 - px) / TILE, (h / 2 - py) / TILE))
    if PENDING.get("rel") == rel:
        sp, lit, stacks = SPRITES[name], PENDING["lit"], PENDING["stacks"]
        if stacks:
            sp["smoke"] = [((x - px) / TILE, (y - py) / TILE) for x, y in stacks]
        if lit:
            # The glow is cut to the box around the windows: the game draws the whole picture
            # every frame, and the windows are a few hundredths of the building's.
            x0 = max(0, math.floor(min(x for x, y, ww, hh in lit)) - 1)
            y0 = max(0, math.floor(min(y for x, y, ww, hh in lit)) - 1)
            x1 = min(int(w), math.ceil(max(x + ww for x, y, ww, hh in lit)) + 1)
            y1 = min(int(h), math.ceil(max(y + hh for x, y, ww, hh in lit)) + 1)
            s, c = new(x1 - x0, y1 - y0)
            c.translate(-x0, -y0)
            for x, y, ww, hh in lit:
                c.rectangle(x, y, ww, hh)
            c.clip()
            c.set_source_surface(PENDING["surface"], 0, 0)
            c.paint()
            grel = rel.replace(".png", "-glow.png")
            s.write_to_png(os.path.join(OUT, grel))
            SPRITES[name + "-glow"] = dict(file=grel, width=x1 - x0, height=y1 - y0,
                                           shift=((x0 + (x1 - x0) / 2 - px) / TILE, (y0 + (y1 - y0) / 2 - py) / TILE))
            mx = sum(x + ww / 2 for x, y, ww, hh in lit) / len(lit)
            my = max(y + hh for x, y, ww, hh in lit)
            sp["light"] = ((mx - px) / TILE, (my - py) / TILE + 0.6)
        PENDING.clear()


def half_size(im):
    """A shadow as the game keeps it: cut to the box around what was drawn (made an even number of
    pixels each way), then halved by an exact 2x2 average, to be drawn at scale 1 instead of 0.5.
    A soft shadow loses nothing and takes a sixteenth to a quarter of the memory. Returns the small
    picture and the box (x0, y0, x1, y1) it covers in the full-size one."""
    x0, y0, x1, y1 = im.getchannel("A").getbbox() or (0, 0, 2, 2)
    x1 += (x1 - x0) % 2
    y1 += (y1 - y0) % 2
    return im.convert("RGBa").crop((x0, y0, x1, y1)).reduce(2).convert("RGBA"), (x0, y0, x1, y1)


def save_shadow(surface, name, rel, px, py):
    """Writes a shadow drawn full size at half the size (half_size) and registers it; px, py as for
    register, in the full-size picture."""
    surface.flush()
    im = Image.frombuffer("RGBa", (surface.get_width(), surface.get_height()), bytes(surface.get_data()), "raw", "BGRa",
                          surface.get_stride(), 1).convert("RGBA")
    small, (x0, y0, x1, y1) = half_size(im)
    small.save(os.path.join(OUT, rel), optimize=True)
    SPRITES[name] = dict(file=rel, width=small.width, height=small.height,
                         shift=(((x0 + x1) / 2 - px) / TILE, ((y0 + y1) / 2 - py) / TILE), scale=1)


def shadow_for(name, rel, w, h, px, py, x0, x1, y_ground, depth, height):
    """A soft ground shadow thrown to the east, the way the base game lights things."""
    ext = int(height * 1.1) + 8
    s, c = new(w + ext, h)
    poly(c, [(x1 - 2, y_ground), (x1 + height * 1.05, y_ground - height * 0.28),
             (x1 + height * 1.05, y_ground - depth - height * 0.28), (x1 - 2, y_ground - depth),
             (x0 + 6, y_ground - depth), (x0 + 6, y_ground)])
    fill(c, (0, 0, 0), 0.55)
    save_shadow(s, name, rel, px, py)


def false_front(key, tiles_w, tiles_d, sign, wall, trim, roof, seed, wall_h=84, parapet=34, style="wood",
                door_col="5b3a1e", sign_bg="efe2bd", sign_fg="3b1f10", awning=True, columns=False, swing_doors=False):
    """A frontier building seen the way Factorio sees things: roof above, front wall below."""
    rnd = random.Random(seed)
    wall, trim, roof = rgb(wall), rgb(trim), rgb(roof)
    margin = 14
    bw, depth = tiles_w * TILE - 12, tiles_d * TILE - 12
    W, H = bw + margin * 2, depth + wall_h + parapet + margin + 10
    s, c = new(W, H)
    x0, x1 = margin, margin + bw
    yg = H - 10                      # ground line at the front wall
    yw = yg - wall_h                 # top of the front wall
    yr = yw - depth                  # back edge of the roof

    # roof
    shingles(c, rnd, x0, yr, bw, depth, roof)
    vgrad(c, x0, yr, bw, depth, 0.30, 0.0)
    ridge = yr + depth * 0.45
    vgrad(c, x0, ridge, bw, depth * 0.55, 0.0, 0.22)
    c.rectangle(x0, ridge - 2, bw, 4); fill(c, shade(roof, 1.25))
    c.rectangle(x0, yr, bw, depth); stroke(c, shade(roof, 0.35), 2)
    # chimney
    cx = x0 + bw * 0.78
    c.rectangle(cx, ridge - 30, 16, 22); fill(c, rgb("7b4a3a"))
    c.rectangle(cx - 2, ridge - 32, 20, 5); fill(c, rgb("4f2f25"))
    c.rectangle(cx + 3, ridge - 30, 10, 6); fill(c, rgb("1c1512"))
    mark_stack(c, cx + 8, ridge - 32)

    # front wall with its tall false front
    top = yw - parapet
    if style == "brick":
        bricks(c, rnd, x0, top, bw, wall_h + parapet, wall)
    else:
        planks(c, rnd, x0, top, bw, wall_h + parapet, wall, size=8)
    vgrad(c, x0, top, bw, wall_h + parapet, 0.0, 0.18)
    c.rectangle(x0, top, bw, wall_h + parapet); stroke(c, shade(wall, 0.35), 2)
    # cornice
    c.rectangle(x0 - 5, top - 6, bw + 10, 9); fill_stroke(c, trim, shade(trim, 0.45), 1.2)
    c.rectangle(x0 - 2, top + 3, bw + 4, 3); fill(c, shade(trim, 0.7))
    # corner boards
    for cxn in (x0, x1 - 7):
        c.rectangle(cxn, top + 6, 7, wall_h + parapet - 6); fill_stroke(c, trim, shade(trim, 0.5), 1)

    # sign
    sw, sh = bw * 0.78, parapet * 0.74
    sx, sy = x0 + (bw - sw) / 2, top + 9
    c.rectangle(sx + 2, sy + 3, sw, sh); fill(c, (0, 0, 0), 0.35)
    c.rectangle(sx, sy, sw, sh); fill_stroke(c, rgb(sign_bg), rgb(sign_fg), 2)
    c.rectangle(sx + 3, sy + 3, sw - 6, sh - 6); stroke(c, rgb(sign_fg), 0.8)
    text_center(c, sign, sx + sw / 2, sy + sh / 2, sh * 0.62, rgb(sign_fg), max_w=sw - 14)

    # windows and door
    dw, dh = 26, 44
    dx = x0 + bw / 2 - dw / 2
    wy, wh, ww = yg - 58, 30, 26
    n_side = 2 if tiles_w >= 4 else 1
    slots = []
    left, right = x0 + 12, dx - 10
    for i in range(n_side):
        off = left + (right - left) * (i + 0.5) / n_side - ww / 2 - x0
        slots += [x0 + off, x1 - off - ww]
    if columns:
        for i in range(4):
            px = x0 + 14 + i * (bw - 28 - 10) / 3
            c.rectangle(px, yw + 2, 10, wall_h - 8); fill_stroke(c, rgb("e9e2d0"), rgb("8f8672"), 1)
            c.rectangle(px - 3, yw - 1, 16, 5); fill(c, rgb("d6ceb8"))
            c.rectangle(px - 3, yg - 9, 16, 5); fill(c, rgb("d6ceb8"))
    for wx in slots:
        window(c, wx, wy, ww, wh)
    if swing_doors:
        c.rectangle(dx - 3, yg - dh - 3, dw + 6, dh + 3); fill(c, rgb("1a100a"))
        for i in (0, 1):
            c.rectangle(dx + i * (dw / 2) + 1, yg - dh * 0.72, dw / 2 - 2, dh * 0.45)
            fill_stroke(c, rgb(door_col), shade(rgb(door_col), 0.5), 1)
    else:
        door(c, dx, yg - dh, dw, dh, rgb(door_col))

    # porch roof, posts and boardwalk
    if awning:
        ay = yg - 66
        poly(c, [(x0 - 6, ay + 16), (x1 + 6, ay + 16), (x1 + 1, ay), (x0 - 1, ay)])
        c.save(); c.clip()
        planks(c, rnd, x0 - 8, ay, bw + 16, 16, shade(roof, 1.15), size=7, vertical=True)
        c.restore()
        poly(c, [(x0 - 6, ay + 16), (x1 + 6, ay + 16), (x1 + 1, ay), (x0 - 1, ay)]); stroke(c, shade(roof, 0.35), 1.5)
        c.rectangle(x0 - 6, ay + 16, bw + 12, 3); fill(c, shade(roof, 0.5))
        vgrad(c, x0, ay + 19, bw, 14, 0.38, 0.0)
        for i in range(tiles_w + 1):
            px = x0 - 3 + i * (bw + 2) / tiles_w
            c.rectangle(px, ay + 18, 4, yg - ay - 18); fill_stroke(c, trim, shade(trim, 0.45), 0.8)
    planks(c, rnd, x0 - 8, yg - 3, bw + 16, 9, rgb("9c7b52"), size=10, vertical=True)
    c.rectangle(x0 - 8, yg - 3, bw + 16, 9); stroke(c, rgb("4a3521"), 1.2)

    rel = f"entity/{key}.png"
    save(s, rel)
    px, py = (x0 + x1) / 2, yg - depth / 2
    register(key, rel, W, H, px, py)
    shadow_for(key + "-shadow", f"entity/{key}-shadow.png", W, H, px, py, x0, x1, yg, depth, wall_h)
    return s


def cabin(key, seed):
    """A small log cabin, 2x2 tiles, with a gabled roof."""
    rnd = random.Random(seed)
    margin, bw, depth, wall_h = 12, 2 * TILE - 14, 2 * TILE - 20, 46
    W, H = bw + margin * 2, depth + wall_h + margin + 10
    s, c = new(W, H)
    x0, x1, yg = margin, margin + bw, H - 10
    yw, yr = yg - wall_h, yg - wall_h - depth
    roof = rgb("6e4a32")
    shingles(c, rnd, x0 - 4, yr, bw + 8, depth + 6, roof, row=8, tile_w=10)
    ridge = yr + depth * 0.45
    vgrad(c, x0 - 4, yr, bw + 8, depth * 0.45, 0.32, 0.05)
    vgrad(c, x0 - 4, ridge, bw + 8, depth * 0.55 + 6, 0.0, 0.25)
    c.rectangle(x0 - 4, ridge - 2, bw + 8, 4); fill(c, shade(roof, 1.3))
    c.rectangle(x0 - 4, yr, bw + 8, depth + 6); stroke(c, shade(roof, 0.35), 2)
    c.rectangle(x0 + bw * 0.2, ridge - 26, 14, 20); fill(c, rgb("6a6660"))
    c.rectangle(x0 + bw * 0.2 - 2, ridge - 28, 18, 5); fill(c, rgb("3f3c38"))
    mark_stack(c, x0 + bw * 0.2 + 7, ridge - 28)
    # log wall
    log = rgb("8a6038")
    for i in range(int(wall_h / 8) + 1):
        y = yw + 6 + i * 8
        c.rectangle(x0, y, bw, 8); fill(c, shade(log, 0.85 + rnd.random() * 0.25))
        c.move_to(x0, y + 7.4); c.line_to(x1, y + 7.4); stroke(c, shade(log, 0.4), 1.4)
        c.move_to(x0, y + 1.4); c.line_to(x1, y + 1.4); stroke(c, shade(log, 1.25), 0.8, 0.5)
    for ex in (x0 - 3, x1 - 5):
        for i in range(int(wall_h / 8)):
            c.arc(ex + 4, yw + 10 + i * 8, 3.6, 0, 7); fill_stroke(c, rgb("b58a55"), rgb("4a3118"), 0.8)
    door(c, x0 + bw * 0.58, yg - 34, 20, 34, rgb("4f3018"))
    window(c, x0 + 14, yg - 34, 22, 20)
    c.rectangle(x0, yw + 6, bw, wall_h - 6); stroke(c, rgb("3a2513"), 1.5)
    rel = f"entity/{key}.png"
    save(s, rel)
    px, py = (x0 + x1) / 2, yg - depth / 2
    register(key, rel, W, H, px, py)
    shadow_for(key + "-shadow", f"entity/{key}-shadow.png", W, H, px, py, x0, x1, yg, depth, wall_h)
    return s


def water_tower(key, seed):
    """A wooden tank on timber legs, 3x3 tiles."""
    rnd = random.Random(seed)
    W, H = 3 * TILE + 24, 5 * TILE + 10
    s, c = new(W, H)
    cx, yg = W / 2, H - 22
    wood, iron = rgb("9a6b3c"), rgb("3b3836")
    leg_h, tank_h, rx, ry = 120, 104, 78, 26
    ty = yg - leg_h              # bottom of the tank
    # legs and bracing
    legs = [(-58, 0), (58, 0), (-34, -22), (34, -22)]
    for lx, ly in legs[2:]:
        c.rectangle(cx + lx - 5, ty + ly, 10, leg_h); fill_stroke(c, shade(wood, 0.6), shade(wood, 0.3), 1)
    for a, b in ((-58, 58), (58, -58)):
        c.move_to(cx + a, ty + 10); c.line_to(cx + b, yg - 8); stroke(c, shade(wood, 0.3), 9)
        c.move_to(cx + a, ty + 10); c.line_to(cx + b, yg - 8); stroke(c, shade(wood, 0.75), 6)
    for lx, ly in legs[:2]:
        c.rectangle(cx + lx - 7, ty + ly - 4, 14, leg_h + 8); fill_stroke(c, shade(wood, 0.9), shade(wood, 0.3), 1.2)
        c.rectangle(cx + lx - 10, yg + 2, 20, 6); fill_stroke(c, rgb("77736c"), rgb("35322e"), 1)
    c.rectangle(cx - 66, ty + 54, 132, 8); fill_stroke(c, shade(wood, 0.8), shade(wood, 0.3), 1)
    # platform
    c.save(); c.translate(cx, ty + 4); c.scale(1, ry / rx); c.arc(0, 0, rx + 10, 0, 7); c.restore()
    fill_stroke(c, shade(wood, 0.7), shade(wood, 0.3), 1.5)
    # tank body
    top = ty - tank_h
    c.save()
    c.move_to(cx - rx, top)
    c.line_to(cx - rx, ty)
    c.save(); c.translate(cx, ty); c.scale(1, ry / rx); c.arc(0, 0, rx, math.pi, 0, ); c.restore()
    c.new_path()
    c.move_to(cx - rx, top); c.line_to(cx - rx, ty)
    c.save(); c.translate(cx, ty); c.scale(1, ry / rx); c.arc_negative(0, 0, rx, math.pi, 0); c.restore()
    c.line_to(cx + rx, top); c.close_path()
    c.clip()
    n = 22
    for i in range(n):
        a0, a1 = math.pi * i / n, math.pi * (i + 1) / n
        xa, xb = cx - rx * math.cos(a0), cx - rx * math.cos(a1)
        light = 0.55 + 0.75 * math.sin((a0 + a1) / 2) ** 1.5 * (0.75 + 0.25 * math.cos((a0 + a1) / 2 - 0.9))
        c.rectangle(xa, top - 4, xb - xa + 0.5, tank_h + ry + 8)
        fill(c, shade(wood, light * (0.92 + rnd.random() * 0.16)))
        c.move_to(xa, top - 4); c.line_to(xa, ty + ry + 4); stroke(c, shade(wood, 0.35), 0.9, 0.8)
    for f in (0.12, 0.42, 0.72, 0.96):
        y = top + tank_h * f
        c.save(); c.translate(cx, y); c.scale(1, ry / rx)
        c.arc_negative(0, 0, rx, math.pi, 0); c.restore()
        stroke(c, iron, 5)
        c.save(); c.translate(cx, y - 1.5); c.scale(1, ry / rx)
        c.arc_negative(0, 0, rx, math.pi, 0); c.restore()
        stroke(c, shade(iron, 2.2), 1, 0.6)
    c.restore()
    # conical roof
    roof = rgb("5d4a3c")
    apex = (cx, top - 62)
    c.save(); c.translate(cx, top); c.scale(1, ry / rx); c.arc(0, 0, rx + 8, 0, 7); c.restore()
    fill(c, shade(roof, 0.45))
    n = 18
    for i in range(n):
        a0, a1 = math.pi * i / n, math.pi * (i + 1) / n
        p0 = (cx - (rx + 8) * math.cos(a0), top + (ry + 3) * math.sin(a0))
        p1 = (cx - (rx + 8) * math.cos(a1), top + (ry + 3) * math.sin(a1))
        poly(c, [apex, p0, p1])
        fill_stroke(c, shade(roof, 0.6 + 0.9 * math.sin((a0 + a1) / 2) ** 2 * (0.55 + 0.45 * (1 - i / n))), shade(roof, 0.4), 0.6)
    c.arc(cx, apex[1] - 3, 4.5, 0, 7); fill_stroke(c, rgb("c9a23a"), rgb("5c4612"), 1)
    # spout
    c.move_to(cx + rx - 6, ty - 18); c.line_to(cx + rx + 40, ty + 26); stroke(c, shade(iron, 0.7), 11)
    c.move_to(cx + rx - 6, ty - 18); c.line_to(cx + rx + 40, ty + 26); stroke(c, shade(iron, 1.6), 7)
    c.move_to(cx + rx + 4, top + 20); c.line_to(cx + rx + 38, ty + 22); stroke(c, rgb("2a2622"), 1.5)
    rel = f"entity/{key}.png"
    save(s, rel)
    px, py = cx, yg - 1.5 * TILE + 18
    register(key, rel, W, H, px, py)
    # shadow
    ext = 190
    s2, c2 = new(W + ext, H)
    poly(c2, [(cx - 60, yg + 4), (cx + 60, yg + 4), (cx + 250, yg - 62), (cx + 250, yg - 120), (cx + 150, yg - 110), (cx + 40, yg - 40)])
    fill(c2, (0, 0, 0), 0.5)
    c2.save(); c2.translate(cx + 215, yg - 92); c2.scale(1.25, 0.55); c2.arc(0, 0, 62, 0, 7); c2.restore(); fill(c2, (0, 0, 0), 0.5)
    save_shadow(s2, key + "-shadow", f"entity/{key}-shadow.png", px, py)
    return s


def crate(c, rnd, x, y, w, h, col):
    """A wooden crate seen from the front, with its top showing."""
    top = shade(col, 1.2)
    poly(c, [(x, y), (x + w, y), (x + w - 3, y - 6), (x + 3, y - 6)]); fill_stroke(c, top, shade(col, 0.4), 1)
    c.rectangle(x, y, w, h); fill_stroke(c, col, shade(col, 0.4), 1)
    for i in range(1, 3):
        c.move_to(x, y + h * i / 3); c.line_to(x + w, y + h * i / 3); stroke(c, shade(col, 0.6), 0.8)
    c.move_to(x + 2, y + 2); c.line_to(x + w - 2, y + h - 2); stroke(c, shade(col, 0.7), 1.4)


def barrel(c, x, y, w, h, col):
    c.save()
    c.translate(x + w / 2, y + h / 2); c.scale(w / 2, h / 2)
    c.arc(0, 0, 1, 0, 7)
    c.restore()
    fill_stroke(c, col, shade(col, 0.35), 1)
    for f in (0.28, 0.72):
        c.move_to(x + 1, y + h * f); c.line_to(x + w - 1, y + h * f); stroke(c, rgb("3b3b3f"), 1.6)
    c.save()
    c.translate(x + w / 2, y + 3); c.scale(w / 2 - 1.5, 2.5)
    c.arc(0, 0, 1, 0, 7)
    c.restore()
    fill_stroke(c, shade(col, 1.25), shade(col, 0.4), 0.8)


def freight_depot(key, seed):
    """A freight shed, 3x3 tiles: a long plank shed with sliding doors and a dock stacked with freight."""
    rnd = random.Random(seed)
    margin, dock = 14, 30
    bw, wall_h = 3 * TILE - 12, 60
    depth = 3 * TILE - 12 - dock
    W, H = bw + margin * 2, depth + wall_h + margin + dock + 8
    s, c = new(W, H)
    x0, x1 = margin, margin + bw
    yd = H - 8                    # front edge of the dock
    yg = yd - dock                # foot of the front wall
    yw = yg - wall_h              # eaves
    yr = yw - depth               # back edge of the roof
    roof, wall, trim = rgb("57504a"), rgb("a5713f"), rgb("e4d6b4")

    # roof: tarred boards with battens, overhanging the walls
    planks(c, rnd, x0 - 7, yr - 4, bw + 14, depth + 12, roof, size=13, vertical=True, gap=0.9)
    ridge = yr + depth * 0.42
    vgrad(c, x0 - 7, yr - 4, bw + 14, depth * 0.42 + 4, 0.34, 0.04)
    vgrad(c, x0 - 7, ridge, bw + 14, depth * 0.58 + 8, 0.0, 0.26)
    c.rectangle(x0 - 7, ridge - 2.5, bw + 14, 5); fill(c, shade(roof, 1.35))
    c.rectangle(x0 - 7, yr - 4, bw + 14, depth + 12); stroke(c, shade(roof, 0.3), 2)
    # a stovepipe
    c.rectangle(x0 + bw * 0.16, ridge - 26, 9, 22); fill_stroke(c, rgb("3c3a3a"), rgb("161515"), 1)
    c.rectangle(x0 + bw * 0.16 - 3, ridge - 29, 15, 5); fill(c, rgb("232121"))

    # front wall: upright boards
    planks(c, rnd, x0, yw + 8, bw, wall_h - 8, wall, size=9, vertical=True)
    vgrad(c, x0, yw + 8, bw, 16, 0.42, 0.0)          # shade under the eaves
    c.rectangle(x0, yw + 8, bw, wall_h - 8); stroke(c, shade(wall, 0.35), 2)
    for cxn in (x0, x1 - 6):
        c.rectangle(cxn, yw + 8, 6, wall_h - 8); fill_stroke(c, trim, shade(trim, 0.5), 1)

    # two sliding freight doors on a rail, one stood open
    rail_y = yw + 15
    c.rectangle(x0 + 10, rail_y, bw - 20, 3); fill(c, rgb("2b2a2c"))
    dw, dh = 44, wall_h - 21
    for i, (dx, open_) in enumerate(((x0 + 20, False), (x1 - 20 - dw, True))):
        if open_:
            c.rectangle(dx, yg - dh, dw, dh); fill(c, rgb("17100a"))
            crate(c, rnd, dx + 6, yg - 20, 18, 18, rgb("8d6b3f"))
            c.rectangle(dx, yg - dh, dw, dh); stroke(c, rgb("2a1a0e"), 1.5)
            dx -= dw * 0.62
        c.rectangle(dx, yg - dh, dw, dh); fill_stroke(c, shade(wall, 0.78), shade(wall, 0.3), 1.5)
        c.move_to(dx + 3, yg - dh + 3); c.line_to(dx + dw - 3, yg - 3); stroke(c, shade(wall, 0.5), 2.2)
        c.move_to(dx + dw - 3, yg - dh + 3); c.line_to(dx + 3, yg - 3); stroke(c, shade(wall, 0.5), 2.2)
        c.rectangle(dx + 2, yg - dh + 2, dw - 4, dh - 4); stroke(c, shade(wall, 0.55), 1.2)
    # the sign, on a board fixed above the eaves
    sw, sh = 78, 20
    sx, sy = x0 + bw / 2 - sw / 2, yw - 9
    c.rectangle(sx + 2, sy + 3, sw, sh); fill(c, (0, 0, 0), 0.4)
    c.rectangle(sx, sy, sw, sh); fill_stroke(c, rgb("efe2bd"), rgb("3b1f10"), 1.8)
    c.rectangle(sx + 2.5, sy + 2.5, sw - 5, sh - 5); stroke(c, rgb("3b1f10"), 0.7)
    text_center(c, "FREIGHT", sx + sw / 2, sy + sh / 2, sh * 0.62, rgb("3b1f10"), max_w=sw - 10)

    # the dock: a raised deck of boards on posts, stacked with freight
    planks(c, rnd, x0 - 8, yg - 2, bw + 16, dock - 8, rgb("a98758"), size=11, vertical=True)
    c.rectangle(x0 - 8, yg - 2, bw + 16, dock - 8); stroke(c, rgb("4a3521"), 1.2)
    c.rectangle(x0 - 8, yd - 10, bw + 16, 9); fill_stroke(c, rgb("6f5536"), rgb("3a2917"), 1.2)
    for i in range(7):
        c.rectangle(x0 - 5 + i * (bw + 6) / 6, yd - 10, 5, 10); fill(c, rgb("3f2d1a"))
    vgrad(c, x0, yg - 2, bw, 10, 0.35, 0.0)
    crate(c, rnd, x0 + 2, yg - 4, 24, 20, rgb("9a7647"))
    crate(c, rnd, x0 + 9, yg - 22, 18, 15, rgb("b08a56"))
    barrel(c, x0 + 30, yg - 6, 15, 22, rgb("8a5a30"))
    barrel(c, x1 - 28, yg - 6, 15, 22, rgb("7c5230"))
    crate(c, rnd, x1 - 62, yg - 2, 26, 18, rgb("a8854f"))
    # sacks
    for i, bx in enumerate((x0 + bw * 0.42, x0 + bw * 0.42 + 13, x0 + bw * 0.42 + 6)):
        by = yg + 6 - (10 if i == 2 else 0)
        c.save(); c.translate(bx + 8, by + 5); c.scale(9, 6); c.arc(0, 0, 1, 0, 7); c.restore()
        fill_stroke(c, rgb("d8c79a"), rgb("6b5a35"), 1)

    rel = f"entity/{key}.png"
    save(s, rel)
    px, py = (x0 + x1) / 2, yd - (depth + dock) / 2
    register(key, rel, W, H, px, py)
    shadow_for(key + "-shadow", f"entity/{key}-shadow.png", W, H, px, py, x0, x1, yd, depth + dock, wall_h * 0.8)
    return s


def log_end(c, x, y, r, col):
    """The sawn end of a log, with its rings."""
    c.arc(x, y, r, 0, 7); fill_stroke(c, col, shade(col, 0.4), 1)
    c.arc(x, y, r * 0.62, 0, 7); stroke(c, shade(col, 0.7), 0.7)
    c.arc(x, y, r * 0.28, 0, 7); stroke(c, shade(col, 0.7), 0.7)


def log_pile(c, x, y, n, r, length, bark):
    """Logs lying side on, stacked in a pyramid; y is the ground line."""
    row, top = n, y - r
    while row > 0:
        for i in range(row):
            lx = x + (n - row) * r + i * 2 * r
            c.rectangle(lx, top - r, 2 * r - 1, 2 * r); fill(c, shade(bark, 0.9))
            c.rectangle(lx, top - r, 2 * r - 1, r * 0.7); fill(c, shade(bark, 1.25), 0.6)
            c.rectangle(lx, top - r, 2 * r - 1, 2 * r); stroke(c, shade(bark, 0.35), 1)
            log_end(c, lx + r - 0.5, top, r - 1.5, rgb("d9b77c"))
        row -= 1
        top -= 2 * r - 2


def logging_camp(key, seed):
    """A loggers' camp, 2x2 tiles: a bark-roofed bunkhouse, a pile of logs and a chopping block."""
    rnd = random.Random(seed)
    margin, bw, depth, wall_h = 12, 2 * TILE - 14, 2 * TILE - 34, 40
    yard = 16
    W, H = bw + margin * 2, depth + wall_h + margin + yard + 8
    s, c = new(W, H)
    x0, x1 = margin, margin + bw
    yd = H - 8                    # front edge of the yard
    yg = yd - yard                # foot of the front wall
    yw, yr = yg - wall_h, yg - wall_h - depth
    # the yard: trampled earth and chips
    c.rectangle(x0 - 4, yg - 4, bw + 8, yard + 6); fill(c, rgb("6b5334"), 0.85)
    for _ in range(60):
        px_, py_ = x0 - 2 + rnd.random() * (bw + 4), yg + rnd.random() * yard
        c.rectangle(px_, py_, 2.5, 1.2); fill(c, rgb("d8bd86"), 0.8)
    # roof: slabs of bark, one pitch falling to the back
    roof = rgb("5b4a36")
    planks(c, rnd, x0 - 5, yr, bw + 10, depth + 6, roof, size=12, vertical=True, gap=1.0)
    vgrad(c, x0 - 5, yr, bw + 10, depth + 6, 0.30, 0.0)
    c.rectangle(x0 - 5, yr, bw + 10, depth + 6); stroke(c, shade(roof, 0.3), 2)
    c.rectangle(x0 + bw * 0.70, yr + depth * 0.25, 10, 22); fill_stroke(c, rgb("3c3a3a"), rgb("161515"), 1)
    c.rectangle(x0 + bw * 0.70 - 3, yr + depth * 0.25 - 3, 16, 5); fill(c, rgb("232121"))
    # log wall, with an open doorway and a bucksaw hung beside it
    log = rgb("7d5a36")
    for i in range(int(wall_h / 8)):
        y = yw + 6 + i * 8
        c.rectangle(x0, y, bw, 8); fill(c, shade(log, 0.85 + rnd.random() * 0.25))
        c.move_to(x0, y + 7.4); c.line_to(x1, y + 7.4); stroke(c, shade(log, 0.4), 1.4)
        c.move_to(x0, y + 1.4); c.line_to(x1, y + 1.4); stroke(c, shade(log, 1.25), 0.8, 0.5)
    for ex in (x0 - 3, x1 - 5):
        for i in range(int(wall_h / 8)):
            c.arc(ex + 4, yw + 10 + i * 8, 3.6, 0, 7); fill_stroke(c, rgb("b58a55"), rgb("4a3118"), 0.8)
    vgrad(c, x0, yw + 6, bw, 12, 0.4, 0.0)
    c.rectangle(x0 + 14, yg - 30, 20, 30); fill_stroke(c, rgb("1a120b"), rgb("3a2513"), 1.5)
    bx, by = x0 + 46, yg - 30        # the bucksaw: a bowed frame and a blade
    c.move_to(bx, by + 16); c.curve_to(bx + 4, by - 2, bx + 30, by - 2, bx + 34, by + 16); stroke(c, rgb("c79b5a"), 2.4)
    c.move_to(bx, by + 16); c.line_to(bx + 34, by + 16); stroke(c, rgb("c9ccd2"), 2)
    c.rectangle(x0, yw + 6, bw, wall_h - 6); stroke(c, rgb("3a2513"), 1.5)
    # logs stacked out front, and a block with an axe in it
    log_pile(c, x0 + bw - 58, yd - 2, 4, 7, 40, rgb("6a4a2c"))
    c.rectangle(x0 + 6, yd - 13, 18, 11); fill_stroke(c, rgb("8a6038"), rgb("3a2513"), 1)
    c.save(); c.translate(x0 + 15, yd - 13); c.scale(9, 3.4); c.arc(0, 0, 1, 0, 7); c.restore()
    fill_stroke(c, rgb("d9b77c"), rgb("4a3118"), 0.8)
    c.move_to(x0 + 16, yd - 14); c.line_to(x0 + 30, yd - 36); stroke(c, rgb("b98a4e"), 2.6)
    poly(c, [(x0 + 12, yd - 20), (x0 + 20, yd - 22), (x0 + 19, yd - 12), (x0 + 13, yd - 13)]); fill_stroke(c, rgb("b9bcc4"), rgb("2c2d31"), 1)
    rel = f"entity/{key}.png"
    save(s, rel)
    px, py = (x0 + x1) / 2, yd - (depth + yard) / 2
    register(key, rel, W, H, px, py)
    shadow_for(key + "-shadow", f"entity/{key}-shadow.png", W, H, px, py, x0, x1, yd, depth + yard, wall_h * 0.8)
    return s


def sawmill(key, seed):
    """A sawmill, 3x3 tiles: an open-fronted shed over a big circular saw, a log on the carriage, boards stacked outside."""
    rnd = random.Random(seed)
    margin, yard = 14, 26
    bw, wall_h = 3 * TILE - 12, 62
    depth = 3 * TILE - 12 - yard
    W, H = bw + margin * 2, depth + wall_h + margin + yard + 8
    s, c = new(W, H)
    x0, x1 = margin, margin + bw
    yd = H - 8
    yg = yd - yard
    yw = yg - wall_h
    yr = yw - depth
    roof, wall, trim = rgb("6a5a48"), rgb("9c7445"), rgb("5a3d22")

    # roof: boards with battens, a ridge, and a tall iron stack for the boiler
    planks(c, rnd, x0 - 7, yr - 4, bw + 14, depth + 12, roof, size=13, vertical=True, gap=0.9)
    ridge = yr + depth * 0.42
    vgrad(c, x0 - 7, yr - 4, bw + 14, depth * 0.42 + 4, 0.34, 0.04)
    vgrad(c, x0 - 7, ridge, bw + 14, depth * 0.58 + 8, 0.0, 0.26)
    c.rectangle(x0 - 7, ridge - 2.5, bw + 14, 5); fill(c, shade(roof, 1.35))
    c.rectangle(x0 - 7, yr - 4, bw + 14, depth + 12); stroke(c, shade(roof, 0.3), 2)
    sx = x0 + bw * 0.80
    c.rectangle(sx, ridge - 58, 13, 60); fill_stroke(c, rgb("3a3839"), rgb("131212"), 1.2)
    vgrad(c, sx, ridge - 58, 13, 60, 0.0, 0.35)
    for yy in (ridge - 44, ridge - 22):
        c.rectangle(sx - 1, yy, 15, 3); fill(c, rgb("1d1c1c"))
    c.rectangle(sx - 3, ridge - 62, 19, 6); fill_stroke(c, rgb("242222"), rgb("0e0d0d"), 1)

    # the open front: posts, a dark interior, the saw and its carriage
    c.rectangle(x0, yw + 8, bw, wall_h - 8); fill(c, rgb("1b130c"))
    planks(c, rnd, x0, yw + 8, bw, 14, wall, size=9, vertical=True)          # a board fascia under the eaves
    vgrad(c, x0, yw + 8, bw, 22, 0.45, 0.0)
    # sawdust floor
    c.rectangle(x0, yg - 9, bw, 9); fill(c, rgb("c9a468"))
    for _ in range(50):
        c.rectangle(x0 + rnd.random() * bw, yg - 9 + rnd.random() * 8, 2, 1); fill(c, rgb("e6cc94"), 0.9)
    # the carriage rails and a log riding on them
    c.rectangle(x0 + 8, yg - 13, bw - 16, 3); fill(c, rgb("2e2d30"))
    ly = yg - 26
    c.rectangle(x0 + 18, ly - 9, 74, 18); fill(c, rgb("6a4a2c"))
    c.rectangle(x0 + 18, ly - 9, 74, 6); fill(c, rgb("8a6540"), 0.7)
    c.rectangle(x0 + 18, ly - 9, 74, 18); stroke(c, rgb("2f1f10"), 1)
    log_end(c, x0 + 92, ly, 9, rgb("d9b77c"))
    # the blade: a toothed steel disc, half sunk in the bench
    bx, by, br = x0 + bw * 0.62, yg - 20, 25
    c.save(); c.rectangle(x0, yw, bw, by - yw + 6); c.clip()
    for i in range(28):
        a0 = i * 2 * math.pi / 28
        poly(c, [(bx + math.cos(a0) * br, by + math.sin(a0) * br),
                 (bx + math.cos(a0 + 0.13) * (br + 4.5), by + math.sin(a0 + 0.13) * (br + 4.5)),
                 (bx + math.cos(a0 + 0.22) * br, by + math.sin(a0 + 0.22) * br)])
        fill(c, rgb("d5d8de"))
    c.arc(bx, by, br, 0, 7); fill_stroke(c, rgb("b7bbc3"), rgb("3c3e44"), 1.2)
    c.arc(bx, by, br * 0.72, 0, 7); stroke(c, rgb("8f939b"), 0.8)
    c.arc(bx - 6, by - 8, br * 0.5, 3.6, 5.2); stroke(c, rgb("f2f4f7"), 2, 0.8)
    c.arc(bx, by, 5, 0, 7); fill_stroke(c, rgb("4a3118"), rgb("17100a"), 1)
    c.restore()
    c.rectangle(bx - 34, by + 4, 68, 7); fill_stroke(c, rgb("7a5a35"), rgb("2f1f10"), 1)      # the bench
    # posts and the frame of the opening
    for cxn in (x0, x0 + bw * 0.36, x1 - 7):
        c.rectangle(cxn, yw + 8, 7, wall_h - 8); fill_stroke(c, trim, shade(trim, 0.4), 1)
    c.rectangle(x0, yw + 8, bw, wall_h - 8); stroke(c, shade(wall, 0.3), 2)
    # the sign
    sw, sh = 78, 20
    sgx, sgy = x0 + bw * 0.36 - sw / 2 + 6, yw - 9
    c.rectangle(sgx + 2, sgy + 3, sw, sh); fill(c, (0, 0, 0), 0.4)
    c.rectangle(sgx, sgy, sw, sh); fill_stroke(c, rgb("efe2bd"), rgb("3b1f10"), 1.8)
    c.rectangle(sgx + 2.5, sgy + 2.5, sw - 5, sh - 5); stroke(c, rgb("3b1f10"), 0.7)
    text_center(c, "SAWMILL", sgx + sw / 2, sgy + sh / 2, sh * 0.62, rgb("3b1f10"), max_w=sw - 10)

    # the yard: sawn boards stacked with spacers, and a few logs waiting
    c.rectangle(x0 - 6, yg, bw + 12, yard); fill(c, rgb("6b5334"), 0.8)
    for row in range(4):
        y = yd - 6 - row * 6
        c.rectangle(x0 + 4, y, 70, 5); fill_stroke(c, shade(rgb("e2c890"), 1.0 - row * 0.04), rgb("7a5d30"), 0.8)
        for k in range(1, 7):
            c.move_to(x0 + 4 + k * 10, y); c.line_to(x0 + 4 + k * 10, y + 5); stroke(c, rgb("a8854f"), 0.6)
    log_pile(c, x1 - 62, yd - 1, 4, 7.5, 40, rgb("6a4a2c"))

    rel = f"entity/{key}.png"
    save(s, rel)
    px, py = (x0 + x1) / 2, yd - (depth + yard) / 2
    register(key, rel, W, H, px, py)
    shadow_for(key + "-shadow", f"entity/{key}-shadow.png", W, H, px, py, x0, x1, yd, depth + yard, wall_h * 0.8)
    return s


def smithy(key, seed):
    """A blacksmith's shop, 3x3 tiles: stone walls, a wide brick chimney, the forge glowing through an open
    door, an anvil and a quenching tub out front."""
    rnd = random.Random(seed)
    margin, yard = 14, 24
    bw, wall_h = 3 * TILE - 12, 64
    depth = 3 * TILE - 12 - yard
    W, H = bw + margin * 2, depth + wall_h + margin + yard + 26
    s, c = new(W, H)
    x0, x1 = margin, margin + bw
    yd = H - 8
    yg = yd - yard
    yw = yg - wall_h
    yr = yw - depth
    roof, stone, trim = rgb("4d4a50"), rgb("8d8578"), rgb("3a2c20")

    # roof: slate, with a ridge
    shingles(c, rnd, x0 - 7, yr - 4, bw + 14, depth + 12, roof, row=10, tile_w=13)
    ridge = yr + depth * 0.42
    vgrad(c, x0 - 7, yr - 4, bw + 14, depth * 0.42 + 4, 0.34, 0.04)
    vgrad(c, x0 - 7, ridge, bw + 14, depth * 0.58 + 8, 0.0, 0.26)
    c.rectangle(x0 - 7, ridge - 2.5, bw + 14, 5); fill(c, shade(roof, 1.4))
    c.rectangle(x0 - 7, yr - 4, bw + 14, depth + 12); stroke(c, shade(roof, 0.3), 2)
    # the chimney: wide, brick, with a soot-black mouth
    cw, ch = 34, 74
    cx_ = x0 + bw * 0.70
    bricks(c, rnd, cx_, ridge - ch + 10, cw, ch, rgb("9a4a36"), row=7, bw=14)
    vgrad(c, cx_, ridge - ch + 10, cw, ch, 0.0, 0.3)
    c.rectangle(cx_, ridge - ch + 10, cw, ch); stroke(c, rgb("3d1c14"), 1.5)
    c.rectangle(cx_ - 3, ridge - ch + 6, cw + 6, 7); fill_stroke(c, rgb("7c3a2a"), rgb("3d1c14"), 1.2)
    c.rectangle(cx_ + 5, ridge - ch + 7, cw - 10, 4); fill(c, rgb("120d0b"))

    # front wall: rough stone blocks
    c.rectangle(x0, yw + 8, bw, wall_h - 8); fill(c, stone)
    rows = 7
    rh = (wall_h - 8) / rows
    for r in range(rows):
        x = x0 - (rnd.random() * 14 if r % 2 else 0)
        while x < x1:
            w_ = 16 + rnd.random() * 14
            xa, xb = max(x, x0), min(x + w_, x1)
            if xb > xa:
                c.rectangle(xa, yw + 8 + r * rh, xb - xa, rh)
                fill_stroke(c, shade(stone, 0.86 + rnd.random() * 0.26), shade(stone, 0.45), 0.9)
            x += w_
    vgrad(c, x0, yw + 8, bw, 18, 0.42, 0.0)
    c.rectangle(x0, yw + 8, bw, wall_h - 8); stroke(c, shade(stone, 0.3), 2)
    # the wide doorway, and the forge inside: a hood, a bed of coals, the glow on the floor
    dw, dh = 70, wall_h - 18
    dx = x0 + bw * 0.5 - dw / 2 + 8
    c.rectangle(dx, yg - dh, dw, dh); fill(c, rgb("140d09"))
    g = cairo.RadialGradient(dx + dw * 0.62, yg - 16, 2, dx + dw * 0.62, yg - 16, 44)
    g.add_color_stop_rgba(0, 1.0, 0.72, 0.25, 0.95); g.add_color_stop_rgba(0.35, 0.95, 0.38, 0.10, 0.6); g.add_color_stop_rgba(1, 0.5, 0.1, 0.0, 0.0)
    c.save(); c.rectangle(dx, yg - dh, dw, dh); c.clip()
    c.arc(dx + dw * 0.62, yg - 16, 44, 0, 7); c.set_source(g); c.fill()
    poly(c, [(dx + dw * 0.36, yg - dh), (dx + dw * 0.88, yg - dh), (dx + dw * 0.80, yg - dh + 16), (dx + dw * 0.44, yg - dh + 16)])
    fill_stroke(c, rgb("2c2a2b"), rgb("0c0b0b"), 1)                       # the hood
    c.rectangle(dx + dw * 0.40, yg - 20, dw * 0.46, 20); fill_stroke(c, rgb("5d2c20"), rgb("1f0d09"), 1)   # brick hearth
    for i in range(7):
        ex = dx + dw * 0.44 + i * dw * 0.055
        c.arc(ex, yg - 21 - (i % 3), 3.2, 0, 7); fill(c, (1.0, 0.55 + 0.1 * (i % 2), 0.12))
    c.restore()
    c.rectangle(dx, yg - dh, dw, dh); stroke(c, trim, 2.5)
    c.rectangle(dx - 3, yg - dh - 6, dw + 6, 7); fill_stroke(c, rgb("6b4a2a"), trim, 1.2)        # the lintel
    # a small window, shuttered
    window(c, x0 + 10, yg - 42, 20, 22, lit=True)
    # the sign: a board with a horseshoe
    sw, sh = 70, 20
    sgx, sgy = x0 + 8, yw - 9
    c.rectangle(sgx + 2, sgy + 3, sw, sh); fill(c, (0, 0, 0), 0.4)
    c.rectangle(sgx, sgy, sw, sh); fill_stroke(c, rgb("efe2bd"), rgb("3b1f10"), 1.8)
    c.rectangle(sgx + 2.5, sgy + 2.5, sw - 5, sh - 5); stroke(c, rgb("3b1f10"), 0.7)
    text_center(c, "SMITHY", sgx + sw / 2, sgy + sh / 2, sh * 0.62, rgb("3b1f10"), max_w=sw - 10)

    # the yard: an anvil on a stump, a quenching tub, bar iron leaning on the wall
    c.rectangle(x0 - 6, yg, bw + 12, yard); fill(c, rgb("5a4a3a"), 0.8)
    ax, ay = x0 + 30, yd - 4
    c.rectangle(ax - 9, ay - 12, 18, 12); fill_stroke(c, rgb("7d5a36"), rgb("2f1f10"), 1)        # stump
    poly(c, [(ax - 15, ay - 22), (ax + 10, ay - 22), (ax + 20, ay - 19), (ax + 10, ay - 17), (ax + 5, ay - 12),
             (ax - 7, ay - 12), (ax - 9, ay - 17), (ax - 15, ay - 18)])
    fill_stroke(c, rgb("3f4148"), rgb("121316"), 1)
    c.move_to(ax - 14, ay - 21.5); c.line_to(ax + 10, ay - 21.5); stroke(c, rgb("9a9da6"), 1.2)
    c.move_to(ax - 4, ay - 23); c.line_to(ax + 14, ay - 34); stroke(c, rgb("b98a4e"), 2.4)       # a hammer laid on it
    c.rectangle(ax - 9, ay - 27, 9, 6); fill_stroke(c, rgb("55585f"), rgb("121316"), 0.8)
    barrel(c, x1 - 30, yd - 26, 20, 24, rgb("6f4d2c"))
    c.save(); c.translate(x1 - 20, yd - 23); c.scale(8, 2.6); c.arc(0, 0, 1, 0, 7); c.restore(); fill(c, rgb("4f86a8"))
    for i in range(3):
        c.move_to(x1 - 48 - i * 5, yd - 2); c.line_to(x1 - 40 - i * 5, yg - 30); stroke(c, rgb("44464c"), 2.2)

    rel = f"entity/{key}.png"
    save(s, rel)
    px, py = (x0 + x1) / 2, yd - (depth + yard) / 2
    register(key, rel, W, H, px, py)
    shadow_for(key + "-shadow", f"entity/{key}-shadow.png", W, H, px, py, x0, x1, yd, depth + yard, wall_h * 0.8)
    return s


# ---------------------------------------------------------------------------- gold ore

def nugget(c, rnd, x, y, r, gold=True):
    n = rnd.randint(5, 8)
    pts = []
    rot = rnd.random() * 6.28
    for i in range(n):
        a = rot + 6.283 * i / n
        rr = r * (0.7 + rnd.random() * 0.5)
        pts.append((x + math.cos(a) * rr, y + math.sin(a) * rr * 0.8))
    if gold:
        base, hi, lo = rgb("e8b020"), rgb("fff2a8"), rgb("8a5a08")
    else:
        g = 0.33 + rnd.random() * 0.12
        base, hi, lo = (g * 1.2, g * 1.02, g * 0.85), (g * 1.9, g * 1.7, g * 1.45), (g * 0.5, g * 0.42, g * 0.35)
    # contact shadow
    poly(c, [(px + r * 0.25, py + r * 0.3) for px, py in pts]); fill(c, (0, 0, 0), 0.45)
    poly(c, pts)
    g = cairo.LinearGradient(x - r, y - r, x + r, y + r)
    g.add_color_stop_rgb(0, *hi); g.add_color_stop_rgb(0.45, *base); g.add_color_stop_rgb(1, *lo)
    c.set_source(g); c.fill_preserve()
    stroke(c, lo, 0.8)
    # facets
    cxm, cym = x + (rnd.random() - 0.5) * r * 0.4, y + (rnd.random() - 0.5) * r * 0.4
    for i in range(0, n, 2):
        c.move_to(cxm, cym); c.line_to(*pts[i]); stroke(c, lo, 0.6, 0.55)
    poly(c, [pts[0], pts[1], (cxm, cym)]); fill(c, hi, 0.55 if gold else 0.25)
    if gold and r > 5 and rnd.random() < 0.6:
        sx, sy = x - r * 0.3, y - r * 0.35
        for dx, dy in ((2.5, 0), (0, 2.5)):
            c.move_to(sx - dx, sy - dy); c.line_to(sx + dx, sy + dy)
        stroke(c, (1, 1, 1), 0.9, 0.9)


def gold_ore_sheet():
    """8 richness stages (rows, richest first) x 8 variations (columns), 128 px cells."""
    cell = 128
    s, c = new(cell * 8, cell * 8)
    for row in range(8):
        for col in range(8):
            rnd = random.Random(1000 + row * 8 + col)
            ox, oy = col * cell + cell / 2, row * cell + cell / 2
            rich = 1 - row / 7
            # dust
            for _ in range(int(60 + 160 * rich)):
                a, d = rnd.random() * 6.283, (rnd.random() ** 0.7) * (26 + 22 * rich)
                c.arc(ox + math.cos(a) * d, oy + math.sin(a) * d * 0.8, 0.6 + rnd.random() * 0.9, 0, 7)
                if rnd.random() < 0.35:
                    fill(c, rgb("f0c040"), 0.5 + rnd.random() * 0.4)
                else:
                    fill(c, rgb("4a3a2a"), 0.25 + rnd.random() * 0.3)
            items = []
            for _ in range(int(5 + 12 * rich)):
                a, d = rnd.random() * 6.283, (rnd.random() ** 0.8) * (14 + 26 * rich)
                items.append((oy + math.sin(a) * d * 0.8, ox + math.cos(a) * d, 4 + rnd.random() * (4 + 6 * rich), rnd.random() < 0.72))
            for y, x, r, is_gold in sorted(items):
                nugget(c, rnd, x, y, r, is_gold)
    save(s, "entity/gold-ore.png")
    SPRITES["gold-ore"] = dict(file="entity/gold-ore.png", width=cell, height=cell, shift=(0, 0))
    return s


# ---------------------------------------------------------------------------- icons

def icon(name, draw):
    s, c = new(64, 64)
    draw(c, random.Random(hash(name) % 9973 if False else sum(map(ord, name))))
    save(s, f"icons/{name}.png")
    return s


def soft_shadow(c, cx=32, cy=54, rx=24, ry=6):
    g = cairo.RadialGradient(cx, cy, 1, cx, cy, rx)
    g.add_color_stop_rgba(0, 0, 0, 0, 0.45); g.add_color_stop_rgba(1, 0, 0, 0, 0)
    c.save(); c.translate(0, cy * (1 - ry / rx)); c.scale(1, ry / rx)
    c.arc(cx, cy, rx, 0, 7); c.set_source(g); c.fill(); c.restore()


def draw_gold_ore(c, rnd):
    soft_shadow(c)
    for x, y, r, gold in [(20, 40, 11, False), (44, 42, 10, False), (32, 30, 12, True), (19, 26, 8, True),
                          (45, 27, 9, True), (30, 45, 9, True), (41, 46, 6, True)]:
        nugget(c, rnd, x, y, r, gold)


def ingot(c, x, y, w=30, h=9, d=9, sk=7):
    top, front, side, edge = rgb("ffe37a"), rgb("e2a81c"), rgb("a8720c"), rgb("5e3d05")
    poly(c, [(x + sk, y), (x + w - 2, y), (x + w + d - 2, y - d + 3), (x + sk + d, y - d + 3)]); fill_stroke(c, top, edge, 1)
    poly(c, [(x, y + h), (x + sk, y), (x + w - 2, y), (x + w + 5, y + h)]); fill_stroke(c, front, edge, 1)
    poly(c, [(x + w - 2, y), (x + w + d - 2, y - d + 3), (x + w + d + 4, y + h - d + 3), (x + w + 5, y + h)]); fill_stroke(c, side, edge, 1)
    c.move_to(x + sk + 4, y - 2); c.line_to(x + w * 0.55, y - 2); stroke(c, (1, 1, 1), 1.4, 0.8)


def draw_gold_bar(c, rnd):
    soft_shadow(c, 32, 54, 28, 6)
    ingot(c, 4, 41); ingot(c, 24, 41, w=28); ingot(c, 13, 27)


def draw_lumber(c, rnd):
    soft_shadow(c, 32, 55, 28, 6)
    wood = rgb("d9a55c")
    def board(x, y, w=44, h=7, d=10):
        poly(c, [(x, y), (x + w, y), (x + w + d, y - d * 0.6), (x + d, y - d * 0.6)]); fill_stroke(c, shade(wood, 1.12), rgb("5a3a17"), 1)
        for i in range(3):
            yy = y - d * 0.6 * (i + 1) / 4
            c.move_to(x + d * (i + 1) / 4 + 3, yy); c.line_to(x + w + d * (i + 1) / 4 - 4, yy); stroke(c, shade(wood, 0.75), 0.7, 0.7)
        c.rectangle(x, y, w, h); fill_stroke(c, shade(wood, 0.82), rgb("5a3a17"), 1)
        poly(c, [(x + w, y), (x + w + d, y - d * 0.6), (x + w + d, y - d * 0.6 + h), (x + w, y + h)]); fill_stroke(c, shade(wood, 0.62), rgb("5a3a17"), 1)
        for r in (1.2, 2.6):
            c.save(); c.translate(x + w + d / 2, y - d * 0.3 + h / 2); c.scale(1, 0.8); c.arc(0, 0, r, 0, 7); c.restore(); stroke(c, rgb("5a3a17"), 0.6, 0.7)
    board(4, 46); board(6, 37); board(3, 28); board(7, 19)


def draw_whiskey(c, rnd):
    soft_shadow(c, 32, 56, 24, 6)
    wood, iron = rgb("9a5f2c"), rgb("3a3633")
    c.save()
    c.move_to(16, 12); c.curve_to(8, 26, 8, 40, 16, 54); c.line_to(48, 54); c.curve_to(56, 40, 56, 26, 48, 12); c.close_path()
    c.clip()
    for i in range(9):
        x = 9 + i * 5.2
        light = 0.6 + 0.7 * math.sin(math.pi * (i + 0.5) / 9) ** 1.3 * (1.1 - i * 0.05)
        c.rectangle(x, 8, 5.4, 50); fill(c, shade(wood, light))
        c.move_to(x, 8); c.line_to(x, 58); stroke(c, shade(wood, 0.35), 0.8)
    for y in (17, 25, 41, 49):
        c.move_to(6, y); c.curve_to(22, y + 3, 42, y + 3, 58, y); stroke(c, iron, 3.6)
        c.move_to(6, y - 1); c.curve_to(22, y + 2, 42, y + 2, 58, y - 1); stroke(c, shade(iron, 2.4), 0.8, 0.7)
    c.restore()
    c.move_to(16, 12); c.curve_to(8, 26, 8, 40, 16, 54); c.line_to(48, 54); c.curve_to(56, 40, 56, 26, 48, 12); c.close_path()
    stroke(c, rgb("2a1708"), 1.6)
    c.save(); c.translate(32, 12); c.scale(1, 0.3); c.arc(0, 0, 16, 0, 7); c.restore(); fill_stroke(c, shade(wood, 1.25), rgb("2a1708"), 1.4)
    text_center(c, "XXX", 32, 34, 11, rgb("21140a"), max_w=30)


def draw_tools(c, rnd):
    soft_shadow(c, 32, 56, 26, 5)
    handle, steel, edge = rgb("a9743a"), rgb("b9c0c6"), rgb("2b2f33")
    # shovel
    c.save(); c.translate(32, 32); c.rotate(math.radians(-42))
    c.rectangle(-2.5, -26, 5, 40); fill_stroke(c, handle, rgb("4b2f12"), 1)
    c.rectangle(-6, -30, 12, 5); fill_stroke(c, handle, rgb("4b2f12"), 1)
    c.move_to(-9, 12); c.line_to(9, 12); c.line_to(9, 22); c.curve_to(8, 30, 2, 33, 0, 34); c.curve_to(-2, 33, -8, 30, -9, 22); c.close_path()
    fill_stroke(c, steel, edge, 1.2)
    c.move_to(0, 14); c.line_to(0, 31); stroke(c, shade(steel, 0.7), 1)
    c.restore()
    # pickaxe
    c.save(); c.translate(32, 32); c.rotate(math.radians(42))
    c.rectangle(-2.5, -22, 5, 48); fill_stroke(c, shade(handle, 1.1), rgb("4b2f12"), 1)
    c.move_to(-26, -14); c.curve_to(-12, -27, 12, -27, 26, -14); c.curve_to(12, -20, -12, -20, -26, -14); c.close_path()
    fill_stroke(c, steel, edge, 1.2)
    c.move_to(-18, -19.5); c.curve_to(-8, -23.5, 8, -23.5, 18, -19.5); stroke(c, (1, 1, 1), 1, 0.7)
    c.rectangle(-4.5, -25, 9, 7); fill_stroke(c, shade(steel, 0.7), edge, 1)
    c.restore()


def draw_dynamite(c, rnd):
    soft_shadow(c, 32, 55, 26, 6)
    red, edge = rgb("c8362b"), rgb("4a0e0a")
    for x, y in ((14, 24), (26, 20), (38, 24), (20, 32), (32, 32)):
        c.rectangle(x, y, 12, 30)
        g = cairo.LinearGradient(x, 0, x + 12, 0)
        g.add_color_stop_rgb(0, *shade(red, 0.7)); g.add_color_stop_rgb(0.35, *shade(red, 1.25)); g.add_color_stop_rgb(1, *shade(red, 0.6))
        c.set_source(g); c.fill_preserve(); stroke(c, edge, 1)
        c.save(); c.translate(x + 6, y); c.scale(1, 0.35); c.arc(0, 0, 6, 0, 7); c.restore(); fill_stroke(c, rgb("d9b88a"), edge, 1)
    c.rectangle(12, 40, 40, 6); fill_stroke(c, rgb("d8c690"), rgb("5c4a1e"), 1)
    c.rectangle(12, 28, 40, 4); fill_stroke(c, rgb("d8c690"), rgb("5c4a1e"), 1)
    c.move_to(32, 20); c.curve_to(34, 10, 44, 14, 46, 6); stroke(c, rgb("2b2118"), 2.2)
    c.move_to(32, 20); c.curve_to(34, 10, 44, 14, 46, 6); stroke(c, rgb("b9a070"), 1)
    for i in range(8):
        a = 6.283 * i / 8
        c.move_to(46, 6); c.line_to(46 + math.cos(a) * (4 + 3 * (i % 2)), 6 + math.sin(a) * (4 + 3 * (i % 2)))
    stroke(c, rgb("ffd23a"), 1.4)
    c.arc(46, 6, 2.2, 0, 7); fill(c, rgb("fff6c0"))


def draw_water_barrel(c, rnd):
    soft_shadow(c)
    stave = rgb("8a6038")
    # the barrel: bulging staves, three iron hoops, an open top full of water
    c.move_to(15, 16); c.curve_to(9, 30, 9, 40, 15, 54); c.line_to(49, 54); c.curve_to(55, 40, 55, 30, 49, 16); c.close_path()
    fill_stroke(c, stave, shade(stave, 0.35), 1.6)
    for i in range(1, 6):
        x = 15 + i * 34 / 6
        b = (x - 32) * 0.22
        c.move_to(x, 17); c.curve_to(x + b, 30, x + b, 40, x, 53); stroke(c, shade(stave, 0.6), 1)
    for y, inset in ((22, 3.2), (35, 5.6), (48, 3.2)):
        c.move_to(15 - inset + 1.5, y); c.curve_to(24, y + 4, 40, y + 4, 49 + inset - 1.5, y); stroke(c, rgb("34363b"), 3)
        c.move_to(15 - inset + 1.5, y - 1); c.curve_to(24, y + 3, 40, y + 3, 49 + inset - 1.5, y - 1); stroke(c, rgb("7d8088"), 0.8)
    c.save(); c.translate(32, 16); c.scale(17, 5.5); c.arc(0, 0, 1, 0, 7); c.restore()
    fill_stroke(c, rgb("3f7fae"), shade(stave, 0.35), 1.6)
    c.save(); c.translate(29, 15); c.scale(9, 2.2); c.arc(0, 0, 1, 3.3, 6.0); c.restore(); stroke(c, rgb("bfe3f5"), 1.4)


def icon_from(surface, name, square_from_bottom=False):
    """Shrink a building render into a 64 px icon."""
    w, h = surface.get_width(), surface.get_height()
    top = h - w if (square_from_bottom and h > w) else 0
    s, c = new(64, 64)
    k = 62 / max(w, h - top)
    c.translate(32 - w * k / 2, 32 - (h - top) * k / 2 - top * k)
    c.scale(k, k)
    c.set_source_surface(surface, 0, 0)
    c.get_source().set_filter(cairo.FILTER_BEST)
    c.paint()
    save(s, f"icons/{name}.png")


def town_life(sp):
    """Where a building's smoke rises and its light falls, as Lua, in tiles from its middle."""
    out = ""
    if sp.get("smoke"):
        out += ", smoke = {" + ", ".join(f"{{{x:.3f}, {y:.3f}}}" for x, y in sp["smoke"]) + "}"
    if sp.get("light"):
        out += f', light = {{{sp["light"][0]:.3f}, {sp["light"][1]:.3f}}}'
    return out


def write_lua():
    lines = ["-- Generated by art/make_art.py. Do not edit by hand.", "return {"]
    for name in sorted(SPRITES):
        sp = SPRITES[name]
        lines.append(f'  ["{name}"] = {{filename = "__GoldRush__/graphics/{sp["file"]}", width = {sp["width"]}, height = {sp["height"]}, '
                     f'shift = {{{sp["shift"][0]:.4f}, {sp["shift"][1]:.4f}}}, scale = {sp.get("scale", 0.5):g}{town_life(sp)}}},')
    lines.append("}")
    with open(os.path.join(OUT, "sprites.lua"), "w") as f:
        f.write("\n".join(lines) + "\n")


def main():
    store = false_front("general-store", 3, 3, "GENERAL STORE", "b98a56", "e8dcc0", "70503a", 1)
    bank = false_front("bank", 3, 3, "BANK", "a2543f", "e6dcc6", "4b4a52", 2, style="brick", awning=False, columns=True,
                       door_col="2f3d2c", sign_bg="2c3a2a", sign_fg="e9cf7a")
    saloon = false_front("saloon", 4, 3, "SALOON", "8f3f33", "ecd9a8", "5a4636", 3, swing_doors=True, door_col="b98a56",
                         sign_bg="f0d48a", sign_fg="5e1712")
    land = false_front("land-office", 3, 2, "LAND OFFICE", "7f8f76", "eee6cf", "5c4634", 4, wall_h=74, parapet=30)
    cab = cabin("cabin", 5)
    tower = water_tower("water-tower", 6)
    depot = freight_depot("freight-depot", 8)
    camp = logging_camp("logging-camp", 9)
    mill = sawmill("sawmill", 10)
    forge = smithy("smithy", 11)
    gold_ore_sheet()
    icon("gold-ore", draw_gold_ore)
    icon("gold-bar", draw_gold_bar)
    icon("lumber", draw_lumber)
    icon("whiskey", draw_whiskey)
    icon("tools", draw_tools)
    icon("dynamite", draw_dynamite)
    icon_from(store, "trading-post", True)
    icon_from(tower, "water-tower")
    icon_from(bank, "bank", True)
    icon_from(depot, "freight-depot", True)
    icon_from(camp, "logging-camp", True)
    icon_from(mill, "sawmill", True)
    icon_from(forge, "smithy", True)
    icon("water-barrel", draw_water_barrel)
    write_lua()
    print(f"wrote {len(SPRITES)} sprites")


if __name__ == "__main__":
    main()
