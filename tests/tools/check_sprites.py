#!/usr/bin/env python3
"""Checks the mod's pictures against what the prototypes say about them.

The headless game never loads a picture, so a sheet that is smaller than its prototype claims
would only show up as an error when a person starts the real game. This reads the size of every
PNG the mod refers to and checks it. Appends PASS/FAIL lines to a results log.
Usage: check_sprites.py <results.log>
"""
import glob, os, re, struct, sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))


def png_size(path):
    with open(path, "rb") as f:
        head = f.read(24)
    if head[:8] != b"\x89PNG\r\n\x1a\n":
        raise ValueError("not a PNG")
    return struct.unpack(">II", head[16:24])


def local(path):
    return os.path.join(ROOT, path.replace("__GoldRush__/", ""))


def num(text, key):
    m = re.search(r"\b" + key + r" = (\d+)", text)
    return int(m.group(1)) if m else None


def main():
    lines, bad, n = [], [], 0

    def check(name, ok, detail=""):
        lines.append(f"{'PASS' if ok else 'FAIL'} {name} {detail}".rstrip())

    # Single pictures: graphics/sprites.lua
    for line in open(os.path.join(ROOT, "graphics", "sprites.lua"), encoding="utf-8"):
        m = re.search(r'filename = "([^"]+)"', line)
        if not m:
            continue
        n += 1
        path = local(m.group(1))
        if not os.path.exists(path):
            bad.append(m.group(1) + " is missing")
            continue
        w, h = png_size(path)
        if num(line, "width") > w or num(line, "height") > h:
            bad.append(f"{m.group(1)} is {w}x{h}, prototype says {num(line, 'width')}x{num(line, 'height')}")
    # The towns' buildings: graphics/towns.lua
    for line in open(os.path.join(ROOT, "graphics", "towns.lua"), encoding="utf-8"):
        m = re.search(r'filename = "([^"]+)"', line)
        if not m:
            continue
        n += 1
        path = local(m.group(1))
        if not os.path.exists(path):
            bad.append(m.group(1) + " is missing")
            continue
        w, h = png_size(path)
        if num(line, "width") > w or num(line, "height") > h:
            bad.append(f"{m.group(1)} is {w}x{h}, prototype says {num(line, 'width')}x{num(line, 'height')}")
    # Rotated sheets: graphics/rolling-stock.lua
    for line in open(os.path.join(ROOT, "graphics", "rolling-stock.lua"), encoding="utf-8"):
        m = re.search(r"filenames = \{([^}]*)\}", line)
        if not m:
            continue
        files = re.findall(r'"([^"]+)"', m.group(1))
        fw, fh, per_line, per_file, count = (num(line, k) for k in ("width", "height", "line_length", "lines_per_file", "direction_count"))
        if len(files) * per_line * per_file < count:
            bad.append(f"{files[0]}: {len(files)} files hold fewer than {count} directions")
        for f in files:
            n += 1
            path = local(f)
            if not os.path.exists(path):
                bad.append(f + " is missing")
                continue
            w, h = png_size(path)
            if w < fw * per_line or h < fh * per_file:
                bad.append(f"{f} is {w}x{h}, needs {fw * per_line}x{fh * per_file}")
    # The character: graphics/character.lua, one row of frames for each direction
    for line in open(os.path.join(ROOT, "graphics", "character.lua"), encoding="utf-8"):
        m = re.search(r'filename = "([^"]+)"', line)
        if not m:
            continue
        n += 1
        path = local(m.group(1))
        if not os.path.exists(path):
            bad.append(m.group(1) + " is missing")
            continue
        w, h = png_size(path)
        fw, fh, frames, per_line = (num(line, k) for k in ("width", "height", "frame_count", "line_length"))
        rows = num(line, "direction_count") or 1
        if per_line != frames or w < fw * frames or h < fh * rows:
            bad.append(f"{m.group(1)} is {w}x{h}, needs {frames} frames of {fw}x{fh} in {rows} rows")
        if w > 8192 or h > 8192:
            bad.append(f"{m.group(1)} is {w}x{h}, more than the game will load")
    # Scenery (count pictures, line_length to a row) and wildlife (a row of frames for each direction)
    for name in ("scenery.lua", "wildlife.lua"):
        for line in open(os.path.join(ROOT, "graphics", name), encoding="utf-8"):
            m = re.search(r'filename = "([^"]+)"', line)
            if not m:
                continue
            n += 1
            path = local(m.group(1))
            if not os.path.exists(path):
                bad.append(m.group(1) + " is missing")
                continue
            w, h = png_size(path)
            fw, fh = num(line, "width"), num(line, "height")
            count = num(line, "count") or num(line, "frame_count") or 1
            per_line = num(line, "line_length") or count
            rows = num(line, "direction_count") or -(-count // per_line)
            if w < fw * per_line or h < fh * rows:
                bad.append(f"{m.group(1)} is {w}x{h}, needs {per_line} across and {rows} down of {fw}x{fh}")
            if w > 8192 or h > 8192:
                bad.append(f"{m.group(1)} is {w}x{h}, more than the game will load")
    # Signals and the train stop: graphics/signals.lua, a row of states for each way a signal faces,
    # and the stop's four ways in one row
    # The conveyor: graphics/conveyor.lua, the game's belt sheet, a row of pictures for each piece
    rows_of_pictures = list(open(os.path.join(ROOT, "graphics", "signals.lua"), encoding="utf-8"))
    rows_of_pictures += list(open(os.path.join(ROOT, "graphics", "conveyor.lua"), encoding="utf-8"))
    for line in rows_of_pictures:
        m = re.search(r'filename = "([^"]+)"', line)
        if not m:
            continue
        n += 1
        path = local(m.group(1))
        if not os.path.exists(path):
            bad.append(m.group(1) + " is missing")
            continue
        w, h = png_size(path)
        fw, fh = num(line, "width"), num(line, "height")
        per_line, rows = num(line, "line_length") or 1, num(line, "direction_count") or 1
        if w < fw * per_line or h < fh * rows:
            bad.append(f"{m.group(1)} is {w}x{h}, needs {per_line} across and {rows} down of {fw}x{fh}")
        if num(line, "frame_count") and num(line, "frame_count") != per_line:
            bad.append(f"{m.group(1)}: each way's pictures should be one row")
    # Track: each sheet is a copy of one of the base game's, and must be the same size to the pixel
    base = os.environ.get("FACTORIO_DATA") or os.path.expanduser("~/.local/share/Steam/steamapps/common/Factorio/data")
    for m in re.finditer(r'\["([^"]+\.png)"\]', open(os.path.join(ROOT, "graphics", "rails.lua"), encoding="utf-8").read()):
        n += 1
        mine = os.path.join(ROOT, "graphics", "entity", "rails", m.group(1))
        theirs = os.path.join(base, "base", "graphics", "entity", "rails", "rail", m.group(1))
        if not os.path.exists(mine):
            bad.append("rails/" + m.group(1) + " is missing")
        elif os.path.exists(theirs) and png_size(mine) != png_size(theirs):
            bad.append(f"rails/{m.group(1)} is {png_size(mine)}, the base game's is {png_size(theirs)}")
    # Colour tables and sounds named in the data stage
    for path in glob.glob(os.path.join(ROOT, "prototypes", "*.lua")):
        text = open(path, encoding="utf-8").read()
        for name in re.findall(r'lut\("([a-z0-9-]+)"\)', text):
            n += 1
            f = os.path.join(ROOT, "graphics", "lut", name + ".png")
            if not os.path.exists(f) or png_size(f) != (256, 16):
                bad.append(f"lut/{name}.png is missing or not 256x16")
        for name, count in re.findall(r'several\("([a-z0-9-]+)", (\d)', text):
            for i in range(1, int(count) + 1):
                if not os.path.exists(os.path.join(ROOT, "sound", f"{name}-{i}.ogg")):
                    bad.append(f"sound/{name}-{i}.ogg is missing")
        for name in re.findall(r'ogg\("([a-z0-9-]+)"\)', text) + re.findall(r'(?:plays|works)\("[a-z0-9-]+", "([a-z0-9-]+)"', text):
            if not os.path.exists(os.path.join(ROOT, "sound", name + ".ogg")):
                bad.append(f"sound/{name}.ogg is missing")
    check("pictures: every sheet is there and as big as its prototype says", not bad, "; ".join(bad) or f"{n} files")

    # Icons named in the data stage
    bad, icons = [], set()
    for path in [os.path.join(ROOT, "data.lua")] + glob.glob(os.path.join(ROOT, "prototypes", "*.lua")):
        if os.path.exists(path):
            text = open(path, encoding="utf-8").read()
            icons |= set(re.findall(r'icon\("([a-z0-9-]+)"\)', text))
            icons |= set(re.findall(r'art = "([a-z0-9-]+)"', text))       # engine classes use their art's name
            icons |= set(re.findall(r'painted\([a-z_]+, "([a-z0-9-]+)"\)', text))
    for name in sorted(icons):
        path = os.path.join(ROOT, "graphics", "icons", name + ".png")
        if not os.path.exists(path):
            bad.append(name + ".png is missing")
        elif png_size(path) != (64, 64):
            bad.append(f"{name}.png is {png_size(path)}, not 64x64")
    check("pictures: every icon is there and 64 pixels square", not bad, "; ".join(bad) or f"{len(icons)} icons")

    # The ore sheet: 8 stages of 8 variations, 128 px each
    w, h = png_size(os.path.join(ROOT, "graphics", "entity", "gold-ore.png"))
    check("pictures: the gold ore sheet holds 8 stages of 8 variations", w >= 1024 and h >= 1024, f"{w}x{h}")

    with open(sys.argv[1], "a", encoding="utf-8") as f:
        f.write("\n".join(lines) + "\n")
    for line in lines:
        if line.startswith("FAIL"):
            print(line)


if __name__ == "__main__":
    main()
