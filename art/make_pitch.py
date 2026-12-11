#!/usr/bin/env python3
"""Pictures for the pitch page (pitch/img): the rolling stock side-on in its default paint,
the works and the freight depot. Usage: python3 art/make_pitch.py [results.log]
With a test run's results.log it also marks the timber parcels on the map.
"""
import os
import shutil
import tempfile

import cairo
from PIL import Image

import train3d as T

OUT = os.path.join(T.ROOT, "pitch", "img")


def side(model, scale):
    """One vehicle seen from the side, heading right, cropped to its outline."""
    w, h = int(480 * scale), int(448 * scale)
    surf = cairo.ImageSurface(cairo.FORMAT_ARGB32, w, h)
    c = cairo.Context(surf)
    c.scale(scale, scale)
    T.draw_frame(c, model, 0.25, 240, 262)
    with tempfile.NamedTemporaryFile(suffix=".png") as f:
        surf.write_to_png(f.name)
        im = Image.open(f.name).convert("RGBA")
    return im.crop(im.getbbox())


def row(images, gap):
    """Images left to right, standing on one line."""
    w = sum(im.width for im in images) + gap * (len(images) - 1)
    h = max(im.height for im in images)
    out = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    x = 0
    for im in images:
        out.alpha_composite(im, (x, h - im.height))
        x += im.width + gap
    return out


TIMBER = (34, 104, 48)


def timber_on_map(log):
    """Mark the timber parcels on the map preview and the pitch map. Their places come from a test
    run's results.log (lines "PARCEL id kind size x y"), since the game nudges parcels on to dry
    land. The preview is the map at 4 tiles to the pixel, less 150 rows of the far north."""
    from PIL import ImageDraw
    path = os.path.join(T.ROOT, "art", "map-preview.png")
    im = Image.open(path).convert("RGB")
    d = ImageDraw.Draw(im)
    n = 0
    for line in open(log):
        part = line.split()
        if len(part) == 6 and part[0] == "PARCEL" and part[2] == "timber":
            size, x, y = int(part[3]), float(part[4]), float(part[5])
            px, py = (x + 1960) / 4, (y + 3635) / 4 - 150.5
            h = (4, 6, 8)[size - 1]
            d.rectangle([px - h, py - h, px + h, py + h], fill=TIMBER, outline=(255, 255, 255))
            n += 1
    im.save(path)
    im.save(os.path.join(OUT, "map.jpg"), quality=88)
    print("map: marked", n, "timber parcels")


def main():
    os.makedirs(OUT, exist_ok=True)
    v = {name: build() for name, build in T.VEHICLES.items()}
    train = row([side(v["boxcar"], 1.0), side(v["tender"], 1.0), side(v["steam-locomotive"], 1.0)], -4)
    train.save(os.path.join(OUT, "train.png"))
    print("train.png", train.size)
    # The engines on a common canvas, so they line up in a grid.
    engines = {name: side(v[name], 1.0) for name in ("switcher", "steam-locomotive", "consolidation", "mastodon")}
    w = max(im.width for im in engines.values())
    h = max(im.height for im in engines.values())
    for name, im in engines.items():
        canvas = Image.new("RGBA", (w, h), (0, 0, 0, 0))
        canvas.alpha_composite(im, (w - im.width, h - im.height))
        canvas.save(os.path.join(OUT, "e-" + name + ".png"))
    print("engines", (w, h))
    for name in ("freight-depot", "logging-camp", "sawmill", "smithy"):
        shutil.copy(os.path.join(T.ROOT, "graphics", "entity", name + ".png"), os.path.join(OUT, name + ".png"))
    # The three cars on a common canvas, like the engines.
    cars = {name: side(v[name], 1.0) for name in ("boxcar", "ore-car", "express-car")}
    w = max(im.width for im in cars.values())
    h = max(im.height for im in cars.values())
    for name, im in cars.items():
        canvas = Image.new("RGBA", (w, h), (0, 0, 0, 0))
        canvas.alpha_composite(im, (w - im.width, h - im.height))
        canvas.save(os.path.join(OUT, "c-" + name + ".png"))
    print("cars", (w, h))
    shutil.copy(os.path.join(T.ROOT, "graphics", "icons", "water-barrel.png"), os.path.join(OUT, "i-water-barrel.png"))
    import sys
    if len(sys.argv) > 1:
        timber_on_map(sys.argv[1])


if __name__ == "__main__":
    main()
