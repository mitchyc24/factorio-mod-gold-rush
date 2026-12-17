"""The pictures the documentation exports into docs/img, all made from the mod's own files:
the map from scripts/mapdata.lua, the towns from scripts/townplans.lua and the sprites, the
rolling stock and the baron cut out of their sheets and painted in their default colours.
Output depends only on those files, so a rerun gives identical pictures.
"""
import math
import os
import shutil

from PIL import Image, ImageDraw, ImageFont

from facts import ROOT, lua_dump

GROUND = (107, 106, 58)
PARCEL_COLOURS = {"gold": (255, 210, 40), "coal": (25, 25, 25), "iron": (70, 130, 200), "copper": (230, 120, 50),
                  "stone": (185, 169, 140), "timber": (34, 104, 48), "hub": (216, 216, 216)}
MAP_SCALE = 4            # tiles to the pixel
LAND, WATER, MOUNTAIN = (112, 124, 74), (44, 78, 122), (150, 124, 96)


def local(filename):
    return os.path.join(ROOT, filename.replace("__GoldRush__/", ""))


def font(size, bold=False):
    for name in (("DejaVuSans-Bold.ttf", "LiberationSans-Bold.ttf") if bold else ("DejaVuSans.ttf", "LiberationSans-Regular.ttf")):
        try:
            return ImageFont.truetype(name, size)
        except OSError:
            pass
    return ImageFont.load_default()


def save(im, out, rel, **kw):
    path = os.path.join(out, rel)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    im.save(path, **kw)
    return rel


def copy(src, out, rel):
    path = os.path.join(out, rel)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    shutil.copyfile(src, path)
    return rel


# ---------------------------------------------------------------------------- the map

def base_map():
    """Land, water and mountains at MAP_SCALE tiles to the pixel."""
    m = lua_dump("map")
    w, h = m["width"], m["height"]
    full = Image.new("L", (w, h), 0)
    d = ImageDraw.Draw(full)
    for y, row in enumerate(m["land"]):
        for k in range(0, len(row), 2):
            d.line([(row[k], y), (row[k + 1] - 1, y)], fill=255)
    size = (w // MAP_SCALE, h // MAP_SCALE)
    land = full.resize(size, Image.BOX)
    cell = m["mountain_cell"]
    hills = Image.new("L", (w // cell + 1, h // cell + 1), 0)
    d = ImageDraw.Draw(hills)
    for y, row in enumerate(m["mountains"]):
        for k in range(0, len(row), 2):
            d.line([(row[k], y), (row[k + 1] - 1, y)], fill=255)
    hills = hills.resize((hills.width * cell // MAP_SCALE, hills.height * cell // MAP_SCALE), Image.BILINEAR).crop((0, 0) + size)
    im = Image.new("RGB", size, WATER)
    im.paste(Image.new("RGB", size, LAND), mask=land)
    range_mask = Image.composite(hills, Image.new("L", size, 0), land)
    im.paste(Image.new("RGB", size, MOUNTAIN), mask=range_mask)
    return im, m["x0"], m["y0"]


def map_xy(tile, x0, y0):
    return (tile["x"] - x0) / MAP_SCALE, (tile["y"] - y0) / MAP_SCALE


def labelled_map(base, x0, y0, facts):
    """The map with every town and parcel marked and named, as one picture to hand round."""
    im = base.copy()
    d = ImageDraw.Draw(im)
    small, bold = font(11), font(13, True)
    for p in facts["parcels"]:
        x, y = map_xy(p["tile"], x0, y0)
        r = (4, 6, 8)[p["size"] - 1]
        d.rectangle([x - r, y - r, x + r, y + r], fill=PARCEL_COLOURS[p["kind"]], outline=(255, 255, 255))
    d.ellipse([-x0 / MAP_SCALE - 5, -y0 / MAP_SCALE - 5, -x0 / MAP_SCALE + 5, -y0 / MAP_SCALE + 5], fill=(226, 60, 60), outline=(255, 255, 255))
    for t in facts["towns"]:
        x, y = map_xy(t["tile"], x0, y0)
        d.ellipse([x - 4, y - 4, x + 4, y + 4], fill=(255, 255, 255), outline=(0, 0, 0))
        d.text((x + 7, y - 8), t["name"], font=bold, fill=(255, 255, 255), stroke_width=2, stroke_fill=(20, 24, 20))
    # legend
    rows = [("Gold field", (226, 60, 60), "dot"), ("Town", (255, 255, 255), "dot")] + \
           [(k.capitalize() + " parcel", c, "box") for k, c in PARCEL_COLOURS.items()] + [("Mountains", MOUNTAIN, "box")]
    lx, ly = 16, im.height - 22 * len(rows) - 44
    d.rectangle([lx - 8, ly - 8, lx + 190, ly + 22 * len(rows) + 26], fill=(238, 240, 228), outline=(27, 40, 35))
    for i, (label, colour, shape) in enumerate(rows):
        y = ly + i * 22
        (d.ellipse if shape == "dot" else d.rectangle)([lx, y + 2, lx + 12, y + 14], fill=colour, outline=(27, 40, 35))
        d.text((lx + 22, y), label, font=small, fill=(27, 40, 35))
    info = facts["info"]
    d.text((lx, ly + 22 * len(rows) + 4), f'{info["title"]} {info["version"]} · 1 tile = 1 km', font=small, fill=(77, 90, 82))
    return im


# ---------------------------------------------------------------------------- towns

def town_picture(town, plan, graphics, px=16):
    """A town from above as the game lays it out, drawn from its plan and the game's own sprites
    (shadows first, then the buildings from the back of the town to the front)."""
    half = 25
    size = 2 * half * px
    im = Image.new("RGBA", (size, size), GROUND + (255,))
    d = ImageDraw.Draw(im)

    def at(x, y):
        return ((x + half) * px, (y + half) * px)

    paved = (118, 114, 106)
    dirt = {"dirt-2": (132, 108, 70), "dirt-3": (120, 96, 62), "dirt-5": (100, 80, 52), "dirt-7": (78, 64, 46)}
    d.rectangle([at(-20, -20), at(21, 21)], fill=dirt.get(plan.get("ground"), paved))
    for x1, y1, x2, y2 in plan.get("streets") or []:
        d.rectangle([at(x1, y1), at(x2 + 1, y2 + 1)], fill=paved)
    rail = (70, 56, 40)
    width = max(3, px * 7 // 16)
    for a in (-22, 22):
        d.line([at(-half, a), at(half, a)], fill=rail, width=width)
        d.line([at(a, -half), at(a, half)], fill=rail, width=width)
    # The curves (scripts/station.lua): the loop's corner at the end of each side, and the side's
    # second way out and way in, which leave it five tiles either side of its middle.
    quarter = [math.radians(g) for g in range(0, 91, 3)]
    for ux, uy, lx, ly in ((1, 0, 0, -1), (0, 1, 1, 0), (-1, 0, 0, 1), (0, -1, -1, 0)):
        for along, sign, out in ((9, 1, 9), (5, 1, 35), (-5, -1, 35)):
            cx, cy = ux * along + lx * out, uy * along + ly * out
            side = 1 if out > 22 else -1          # the corner turns in towards the town, the others away from it
            curve = [(cx - side * lx * 13 * math.cos(a) + sign * ux * 13 * math.sin(a), cy - side * ly * 13 * math.cos(a) + sign * uy * 13 * math.sin(a))
                     for a in quarter]
            d.line([at(x, y) for x, y in curve], fill=rail, width=width, joint="curve")
    d.rectangle([at(-9, 19.5), at(9, 20.5)], fill=(150, 138, 110))        # the platform

    def layers(name):
        key = name[3:]
        if key == "trading-post":
            key = "general-store"
        if key in graphics["towns"]:
            return graphics["towns"][key]["picture"], graphics["towns"][key]["shadow"]
        return graphics["sprites"][key], graphics["sprites"][key + "-shadow"]

    things = [("gr-trading-post", 0.5, 0.5)] + [tuple(b) for b in plan["buildings"]]
    things.sort(key=lambda b: (b[2], b[1]))
    for which in (1, 0):
        for name, x, y in things:
            spec = layers(name)[which]
            pic = Image.open(local(spec["filename"])).convert("RGBA")
            k = spec["scale"] * px / 32
            pic = pic.resize((max(1, round(pic.width * k)), max(1, round(pic.height * k))), Image.LANCZOS)
            if which == 1:      # a shadow sheet is a silhouette; the game draws it half see-through
                pic.putalpha(pic.getchannel("A").point(lambda a: a // 2))
            cx, cy = at(x + spec["shift"][0], y + spec["shift"][1])
            im.alpha_composite(pic, (round(cx - pic.width / 2), round(cy - pic.height / 2)))
    return im.convert("RGB")


# ---------------------------------------------------------------------------- sprites out of sheets

def frame(spec, index):
    """One frame of a sheet that may run over several files."""
    per_line = spec["line_length"]
    files = spec.get("filenames") or [spec["filename"]]
    per_file = per_line * spec.get("lines_per_file", 10 ** 6)
    sheet = Image.open(local(files[index // per_file])).convert("RGBA")
    i = index % per_file
    x, y = (i % per_line) * spec["width"], (i // per_line) * spec["height"]
    return sheet.crop((x, y, x + spec["width"], y + spec["height"]))


def painted(body_spec, mask_spec, colour, index):
    """A body frame with its paint mask laid over it in a colour, as the game tints it. The two
    sheets may differ in size; each is centred on its own shift."""
    body, mask = frame(body_spec, index), frame(mask_spec, index)
    k = mask_spec.get("scale", 0.5) / body_spec.get("scale", 0.5)   # a mask may be kept at half the size
    if k != 1:
        mask = mask.convert("RGBa").resize((round(mask.width * k), round(mask.height * k)), Image.BILINEAR).convert("RGBA")
    tint = Image.new("RGBA", mask.size, tuple(round(255 * colour[c]) for c in "rgb") + (255,))
    r, g, b, a = mask.split()
    lum = Image.merge("RGB", (r, g, b)).convert("L")
    layer = Image.composite(tint, Image.new("RGBA", mask.size, (0, 0, 0, 0)), Image.eval(lum, lambda v: v))
    layer.putalpha(Image.composite(lum, Image.new("L", mask.size, 0), a))
    dx = (body.width - mask.width) / 2 + (mask_spec["shift"][0] - body_spec["shift"][0]) * 64
    dy = (body.height - mask.height) / 2 + (mask_spec["shift"][1] - body_spec["shift"][1]) * 64
    out = body.copy()
    # Paint is black in the body sheet and the game adds the tinted mask to it.
    from PIL import ImageChops
    canvas = Image.new("RGBA", body.size, (0, 0, 0, 0))
    canvas.alpha_composite(layer, (round(dx), round(dy))) if 0 <= round(dx) and 0 <= round(dy) else canvas.paste(layer, (round(dx), round(dy)), layer)
    rgb = ImageChops.add(out.convert("RGB"), Image.composite(canvas.convert("RGB"), Image.new("RGB", body.size, 0), canvas.getchannel("A")))
    rgb.putalpha(out.getchannel("A"))
    return rgb


def trim(im):
    box = im.getbbox()
    return im.crop(box) if box else im


def on_ground(images, gap=16, pad=14, colour=GROUND):
    """Pictures side by side, standing on one line, on the game's ground colour."""
    w = sum(i.width for i in images) + gap * (len(images) - 1) + pad * 2
    h = max(i.height for i in images) + pad * 2
    sheet = Image.new("RGBA", (w, h), colour + (255,))
    x = pad
    for im in images:
        sheet.alpha_composite(im, (x, h - pad - im.height))
        x += im.width + gap
    return sheet.convert("RGB")


# ---------------------------------------------------------------------------- country, track, night

def cell(spec, index, shadow=None, tint=None):
    """Picture `index` of a scenery or wildlife sheet, trimmed, with its shadow under it. tint: a
    colour the game multiplies the picture by (the horses' coats)."""
    body = frame(spec, index)
    if tint:
        r, g, b, a = body.split()
        body = Image.merge("RGBA", [ch.point(lambda v, k=tint[c]: round(v * k)) for ch, c in zip((r, g, b), "rgb")] + [a])
    if not shadow:
        return trim(body)
    sh = frame(shadow, index)
    k = shadow["scale"] / spec["scale"]           # a shadow may be kept at half the size, drawn at twice the scale
    if k != 1:
        sh = sh.resize((round(sh.width * k), round(sh.height * k)), Image.BILINEAR)
    sh.putalpha(sh.getchannel("A").point(lambda a: a // 2))
    # each sheet is centred on its own shift (in tiles, 64 pixels to the tile at this size)
    dx = round((shadow["shift"][0] - spec["shift"][0]) * 64 + (spec["width"] - sh.width) / 2)
    dy = round((shadow["shift"][1] - spec["shift"][1]) * 64 + (spec["height"] - sh.height) / 2)
    left, top = max(0, -dx), max(0, -dy)
    w = max(left + body.width, left + dx + sh.width)
    h = max(top + body.height, top + dy + sh.height)
    out = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    out.alpha_composite(sh, (left + dx, top + dy))
    out.alpha_composite(body, (left, top))
    return trim(out)


def conveyor_picture():
    """A conveyor laid out as the game would draw it: a run with two bends, one stopped short, and
    a ring. The sheet is the game's own layout (art/make_belts.py): a row for each way, bend and end."""
    sheet = Image.open(os.path.join(ROOT, "graphics", "entity", "conveyor", "conveyor.png")).convert("RGBA")
    rows = [("straight", "E"), ("straight", "W"), ("straight", "N"), ("straight", "S"),
            ("bend", "E", "N"), ("bend", "N", "E"), ("bend", "W", "N"), ("bend", "N", "W"),
            ("bend", "S", "E"), ("bend", "E", "S"), ("bend", "S", "W"), ("bend", "W", "S"),
            ("start", "S"), ("end", "S"), ("start", "W"), ("end", "W"), ("start", "N"), ("end", "N"), ("start", "E"), ("end", "E")]
    step = {"E": (1, 0), "W": (-1, 0), "N": (0, -1), "S": (0, 1)}
    back = {"E": "W", "W": "E", "N": "S", "S": "N"}
    belts = {}
    for x in range(1, 6): belts[(x, 1)] = "E"
    belts[(6, 1)] = "S"; belts[(6, 2)] = "S"; belts[(6, 3)] = "W"
    for x in range(3, 6): belts[(x, 3)] = "W"
    for y in range(1, 4): belts[(8, y)] = "N"
    belts[(10, 1)] = "E"; belts[(11, 1)] = "S"; belts[(11, 2)] = "S"; belts[(11, 3)] = "W"; belts[(10, 3)] = "N"; belts[(10, 2)] = "N"
    w, h, size = 13, 5, 64

    def piece(what, x, y):
        row = rows.index(what)
        out.alpha_composite(sheet.crop((5 * 128, row * 128, 6 * 128, (row + 1) * 128)), (x * size - 32, y * size - 32))

    out = Image.new("RGBA", (w * size, h * size), GROUND + (255,))
    ends = []
    for (x, y) in sorted(belts, key=lambda q: (q[1], q[0])):
        way = belts[(x, y)]
        ins = [edge for edge, (dx, dy) in step.items() if belts.get((x + dx, y + dy)) == back[edge]]
        if back[way] in ins or len(ins) != 1:
            piece(("straight", way), x, y)
            if back[way] not in ins:
                ends.append((("start", way), x, y))
        else:
            piece(("bend", ins[0], way), x, y)
        dx, dy = step[way]
        if (x + dx, y + dy) not in belts:
            ends.append((("end", way), x + dx, y + dy))
    for what, x, y in ends:
        piece(what, x, y)
    return out.convert("RGB")


def water_picture():
    """A run of pipe with a tee, a cross and two elbows, a length that goes underground and comes
    up again, and the wind pump from its four sides (art/make_pipes.py)."""
    folder = os.path.join(ROOT, "graphics", "entity", "pipes")
    name = {"NS": "straight-vertical", "EW": "straight-horizontal", "NE": "corner-up-right", "NW": "corner-up-left",
            "ES": "corner-down-right", "SW": "corner-down-left", "NEW": "t-up", "ESW": "t-down", "NES": "t-right", "NSW": "t-left",
            "NESW": "cross", "N": "ending-up", "S": "ending-down", "E": "ending-right", "W": "ending-left"}
    plan = ["E EW EW SW . . . .", ". . . NS . . . .", "SE EW ESW NESW EW >W . <E", "NS . NS NS . . . .", "NE EW NEW NSW . . . ."]
    size = 64
    run = Image.new("RGBA", (9 * size, (len(plan) + 1) * size), GROUND + (255,))
    for y, row in enumerate(plan):
        for x, ways in enumerate(row.split()):
            if ways == ".":
                continue
            if ways[0] in "<>":                       # underground: it joins on the side named
                file = "pipe-to-ground-" + {"W": "left", "E": "right"}[ways[1]]
            else:
                file = "pipe-" + name["".join(c for c in "NESW" if c in ways)]
            run.alpha_composite(Image.open(os.path.join(folder, file + ".png")).convert("RGBA"), (x * size, y * size))
    sheet = Image.open(os.path.join(folder, "wind-pump.png")).convert("RGBA")
    w, h = sheet.width // 8, sheet.height // 4
    mills = [trim(sheet.crop((2 * w, d * h, 3 * w, (d + 1) * h))) for d in range(4)]
    return on_ground([run] + mills, gap=28)


def track_picture():
    """A few pieces of track put together the way the game does: bed, ties, plates, rails."""
    folder = os.path.join(ROOT, "graphics", "entity", "rails")
    order = ["rail-stone-path.png", "rail-stone-path-inside.png", "rail-ties.png", "rail-backplates.png", "rail-metals.png"]
    Image.MAX_IMAGE_PIXELS = None
    out = Image.new("RGBA", (1180, 560), GROUND + (255,))
    pieces = [((0, 256, 256, 512), (20, 20)), ((0, 256, 256, 512), (20, 276)), ((0, 2048, 384, 2432), (250, 80)), ((2048, 1536, 2560, 2048), (620, 24))]
    for name in order:
        sheet = Image.open(os.path.join(folder, name)).convert("RGBA")
        for box, at in pieces:
            out.alpha_composite(sheet.crop(box), at)
    for name in ("rail-endings-background.png", "rail-endings-foreground.png"):
        sheet = Image.open(os.path.join(folder, name)).convert("RGBA")
        for i, way in enumerate((0, 3, 12)):
            out.alpha_composite(sheet.crop((way * 256, 30, way * 256 + 256, 230)), (900, 10 + i * 180))
    return out.convert("RGB")


def graded(im, table):
    """A picture run through one of the mod's colour tables (graphics/lut), as the game does it."""
    lut = Image.open(os.path.join(ROOT, "graphics", "lut", table + ".png")).convert("RGB").load()
    im = im.convert("RGB")
    px = im.load()
    seen = {}
    for y in range(im.height):
        for x in range(im.width):
            r, g, b = px[x, y]
            key = (r >> 3, g >> 3, b >> 3)
            if key not in seen:
                # between the eight lattice points around the colour
                fr, fg, fb = r / 17, g / 17, b / 17
                r0, g0, b0 = min(14, int(fr)), min(14, int(fg)), min(14, int(fb))
                tr, tg, tb = fr - r0, fg - g0, fb - b0
                acc = [0.0, 0.0, 0.0]
                for dr in (0, 1):
                    for dg in (0, 1):
                        for db in (0, 1):
                            w = (tr if dr else 1 - tr) * (tg if dg else 1 - tg) * (tb if db else 1 - tb)
                            c = lut[(b0 + db) * 16 + r0 + dr, g0 + dg]
                            for i in range(3):
                                acc[i] += w * c[i]
                seen[key] = tuple(int(round(v)) for v in acc)
            px[x, y] = seen[key]
    return im


def town_at_night(town, plan, graphics, lamps, row_band, px=16):
    """The same town after dark: everything through the night table, then what the game leaves
    lit: the windows (each building's glow layer), and pools of lamplight on the street."""
    from PIL import ImageChops, ImageFilter
    day = town_picture(town, plan, graphics, px)
    night = graded(day, "night")
    half = 25

    def at(x, y):
        return ((x + half) * px, (y + half) * px)

    light = Image.new("L", day.size, 0)
    d = ImageDraw.Draw(light)
    glow = Image.new("RGBA", day.size, (0, 0, 0, 0))
    things = [("gr-trading-post", 0.5, 0.5)] + [tuple(b) for b in plan["buildings"]]
    for name, x, y in things:
        key = "general-store" if name == "gr-trading-post" else name[3:]
        entry = graphics["towns"].get(key)
        spec = entry.get("glow") if entry else graphics["sprites"].get(key + "-glow")
        where = entry.get("light") if entry else (graphics["sprites"].get(key) or {}).get("light")
        if spec:
            pic = Image.open(local(spec["filename"])).convert("RGBA")
            k = spec["scale"] * px / 32
            pic = pic.resize((max(1, round(pic.width * k)), max(1, round(pic.height * k))), Image.LANCZOS)
            cx, cy = at(x + spec["shift"][0], y + spec["shift"][1])
            glow.alpha_composite(pic, (round(cx - pic.width / 2), round(cy - pic.height / 2)))
        if where:
            cx, cy = at(x + where[0], y + where[1])
            d.ellipse([cx - 2.4 * px, cy - 2.0 * px, cx + 2.4 * px, cy + 2.0 * px], fill=120)
    far, near = row_band
    for row_y, xs in lamps:
        if sum(1 for _, _, y in things if row_y - far <= y <= row_y - near) < 2:
            continue                                    # no row of buildings there to light (scripts/scenery.lua)
        for x in xs:
            cx, cy = at(x, row_y)
            d.ellipse([cx - 3.2 * px, cy - 3.0 * px, cx + 3.2 * px, cy + 3.0 * px], fill=170)
    light = light.filter(ImageFilter.GaussianBlur(px * 1.3))
    # where light falls, the ground is seen by lamplight instead of by the night
    warm = ImageChops.multiply(day, Image.new("RGB", day.size, (255, 206, 140)))
    out = Image.composite(warm, night, light)
    out = out.convert("RGBA")
    out.alpha_composite(glow)
    return out.convert("RGB")


# ---------------------------------------------------------------------------- everything

def export(facts, out):
    """Writes every picture under out/img and returns {name: relative path} for the pages."""
    g = facts["graphics"]
    made = {}
    for name in sorted(os.listdir(os.path.join(ROOT, "graphics", "icons"))):
        if name.endswith(".png"):
            made["icon/" + name[:-4]] = copy(os.path.join(ROOT, "graphics", "icons", name), out, "img/icons/" + name)
    made["thumbnail"] = copy(os.path.join(ROOT, "thumbnail.png"), out, "img/thumbnail.png")

    for b in facts["buildings"]:
        spec = g["towns"][b["key"]]["picture"] if b["key"] in g["towns"] else g["sprites"][b["key"]]
        made["building/" + b["key"]] = copy(local(spec["filename"]), out, f'img/buildings/{b["key"]}.png')
    keys = sorted((b for b in facts["buildings"]), key=lambda b: (b["width"] * b["height"], b["key"]))
    rows = [keys[i:i + 12] for i in range(0, len(keys), 12)]
    strips = [on_ground([Image.open(os.path.join(out, made["building/" + b["key"]])).convert("RGBA") for b in row]) for row in rows]
    sheet = Image.new("RGB", (max(s.width for s in strips), sum(s.height for s in strips)), GROUND)
    y = 0
    for s in strips:
        sheet.paste(s, (0, y))
        y += s.height
    made["sheet/buildings"] = save(sheet, out, "img/buildings-sheet.png")

    # Rolling stock, side on (heading east is a quarter of the way round the 64 directions).
    sides = {}
    for v in facts["engines"] + facts["cars"]:
        art = v["art"]
        side = trim(painted(g["rolling"][art], g["rolling"][art + "-mask"], v["paint"], g["rolling"][art]["direction_count"] // 4))
        sides[art] = side
        made["rolling/" + art] = save(side, out, f"img/rolling/{art}.png")
        turns = [trim(painted(g["rolling"][art], g["rolling"][art + "-mask"], v["paint"], i * 8)) for i in range(8)]
        made["turn/" + art] = save(on_ground(turns, gap=6, pad=8), out, f"img/rolling/{art}-turn.png")
    order = [v["art"] for v in facts["engines"]] + [v["art"] for v in facts["cars"]]
    made["sheet/rolling"] = save(on_ground([sides[a] for a in order], gap=20), out, "img/rolling-sheet.png")

    # The baron, facing south, in the game's default orange.
    ch = g["character"]
    orange = {"r": 0.869, "g": 0.5, "b": 0.130}
    poses = []
    for pose, col in (("idle", 0), ("running", 4), ("mining", 19)):
        south = 4 * ch[pose]["line_length"]
        poses.append(trim(painted(ch[pose], ch[pose + "-mask"], orange, south + col)))
    made["baron"] = save(on_ground(poses, gap=24), out, "img/baron.png")

    # The country: what stands and grows on the range, the animals, the redrawn machines, the track.
    sc, wl = g["scenery"], g["wildlife"]
    stood = []
    for key in ("saguaro", "prickly-pear", "hoodoo", "snag", "skull", "wagon-wreck"):
        for i in range(min(sc[key]["count"], 2 if key in ("hoodoo", "wagon-wreck") else 3)):
            stood.append(cell(sc[key], i, sc[key + "-shadow"]))
    for key in ("sagebrush", "grass-tuft", "flowers", "stones"):
        for i in range(sc[key]["count"]):
            stood.append(trim(frame(sc[key], i)))
    made["scenery"] = save(on_ground(stood, gap=14), out, "img/scenery.png")
    line = [cell(sc["telegraph-pole"], i, sc["telegraph-pole-shadow"]) for i in range(4)]
    line.append(cell(sc["street-lamp"], 0, sc["street-lamp-shadow"]))
    for way in (2, 1):
        line.append(cell(sc["steam-drill"], way * sc["steam-drill"]["line_length"] + 2, sc["steam-drill-shadow"]))
    line += [cell(sc["furnace"], 0, sc["furnace-shadow"]), cell(sc["crate"], 0, sc["crate-shadow"])]
    made["fittings"] = save(on_ground(line, gap=22), out, "img/fittings.png")
    herd = []
    for key, way, coat in (("buffalo-grazing", 4, None), ("buffalo-running", 4, None), ("buffalo-grazing", 7, None),
                           ("horse-grazing", 12, "bay"), ("horse-running", 4, "dun"), ("horse-running", 9, "bay")):
        herd.append(cell(wl[key], way * wl[key]["line_length"] + 2, wl[key + "-shadow"], coat and wl[f"horse-{coat}-tint"]))
    herd.append(trim(frame(wl["hawk"], 2)))
    made["wildlife"] = save(on_ground(herd, gap=18), out, "img/wildlife.png")
    made["track"] = save(track_picture(), out, "img/track.png")
    made["conveyor"] = save(conveyor_picture(), out, "img/conveyor.png")
    made["water"] = save(water_picture(), out, "img/water.png")

    base, x0, y0 = base_map()
    made["map"] = save(base, out, "img/map.png", optimize=True)
    made["map-labelled"] = save(labelled_map(base, x0, y0, facts), out, "img/map-labelled.png", optimize=True)
    facts["map"] = {"x0": x0, "y0": y0, "scale": MAP_SCALE, "width": base.width, "height": base.height}

    for t in facts["towns"]:
        made["town/" + t["id"]] = save(town_picture(t, facts["plans"][t["id"]], g), out, f'img/towns/{t["id"]}.jpg', quality=86)
    first = facts["towns"][0]
    made["night"] = save(town_at_night(first, facts["plans"][first["id"]], g, facts["config"]["SCENERY"]["lamps"], facts["config"]["SCENERY"]["lamp_row"]), out, "img/night.jpg", quality=88)
    return made
