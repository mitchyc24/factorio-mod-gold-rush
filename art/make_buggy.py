#!/usr/bin/env python3
"""Draws the horse and buggy from every angle, with the rolling stock's own little renderer.

Usage: python3 art/make_buggy.py [look DIR]
Writes graphics/entity/buggy-1.png (64 angles), buggy-shadow-1.png, graphics/icons/buggy.png and
graphics/buggy.lua (the sizes prototypes/buggy.lua reads). With `look DIR` it also writes
DIR/buggy-look.png: eight of the angles side by side, large, to look at.

The model is a first pass: a horse between the shafts of a two-seat buggy with a box behind the
seat. The horse stands still as the buggy goes: there is one picture for each angle and no gait.
Model units are tiles: x to the right, y towards the rear (the horse's head is at -y), z up.
"""
import math, os, sys
import cairo

import train3d as T
from train3d import box, lathe, wedge, wheel, fix

ROOT = T.ROOT
HORSE = (0.45, 0.27, 0.14)      # a bay
MANE = (0.10, 0.08, 0.07)
HOOF = (0.16, 0.13, 0.11)
BODY = (0.11, 0.12, 0.13)       # the buggy's black paint
SEAT = (0.46, 0.13, 0.10)       # red leather
TRIM = (0.80, 0.62, 0.22)
WOOD = T.WOOD
TYRE = T.SOOT
SPOKE = (0.70, 0.52, 0.26)      # varnished wheels

FW, FH, OX, OY = 256, 256, 128, 156   # a frame, and where the model's middle on the ground falls in it


def horse(m, y0):
    """A horse whose chest is at y0, facing -y."""
    back = 0.62
    # barrel, chest and quarters
    m.append(lathe("y", (0, y0 + 0.08, back - 0.05), (0, y0 + 0.78, back - 0.03), 0.17, 0.18, HORSE, n=14))
    m.append(lathe("y", (0, y0, back - 0.07), (0, y0 + 0.10, back - 0.05), 0.13, 0.17, HORSE, n=14, bias=0.05))
    m.append(lathe("y", (0, y0 + 0.76, back - 0.03), (0, y0 + 0.92, back - 0.08), 0.18, 0.12, HORSE, n=14, bias=0.05))
    # neck, rising forward, and the head
    neck_b = [(-0.07, y0 + 0.10, back - 0.02), (0.07, y0 + 0.10, back - 0.02), (0.07, y0 - 0.06, back - 0.10), (-0.07, y0 - 0.06, back - 0.10)]
    neck_t = [(-0.05, y0 - 0.12, back + 0.34), (0.05, y0 - 0.12, back + 0.34), (0.05, y0 - 0.26, back + 0.28), (-0.05, y0 - 0.26, back + 0.28)]
    m.append(wedge(neck_b, neck_t, HORSE, bias=0.2))
    head_b = [(-0.05, y0 - 0.14, back + 0.20), (0.05, y0 - 0.14, back + 0.20), (0.035, y0 - 0.46, back + 0.06), (-0.035, y0 - 0.46, back + 0.06)]
    head_t = [(-0.055, y0 - 0.14, back + 0.36), (0.055, y0 - 0.14, back + 0.36), (0.035, y0 - 0.46, back + 0.16), (-0.035, y0 - 0.46, back + 0.16)]
    m.append(wedge(head_b, head_t, HORSE, bias=0.3))
    for side in (-1, 1):   # ears
        m.append(box(side * 0.05 - 0.012, side * 0.05 + 0.012, y0 - 0.17, y0 - 0.13, back + 0.36, back + 0.44, HORSE, bias=0.4))
    # mane and tail
    m.append(box(-0.015, 0.015, y0 - 0.16, y0 + 0.10, back + 0.10, back + 0.37, MANE, bias=0.35))
    m.append(box(-0.03, 0.03, y0 + 0.90, y0 + 0.98, back - 0.42, back - 0.04, MANE, bias=0.1))
    # legs
    for side in (-1, 1):
        for y in (y0 + 0.10, y0 + 0.80):
            m.append(box(side * 0.10 - 0.035, side * 0.10 + 0.035, y - 0.04, y + 0.04, 0.06, back - 0.14, HORSE, bias=-0.2))
            m.append(box(side * 0.10 - 0.04, side * 0.10 + 0.04, y - 0.05, y + 0.045, 0.0, 0.06, HOOF, bias=-0.25))
    # collar and the saddle pad the shafts hang from
    m.append(lathe("y", (0, y0 + 0.06, back - 0.06), (0, y0 + 0.11, back - 0.06), 0.185, 0.185, MANE, n=14, bias=0.25, ends=False))
    m.append(lathe("y", (0, y0 + 0.36, back - 0.04), (0, y0 + 0.43, back - 0.04), 0.19, 0.19, MANE, n=14, bias=0.25, ends=False))


def buggy():
    m = []
    front = -1.42                     # the horse's chest
    horse(m, front)
    # shafts, from the saddle pad back to the front axle
    for side in (-1, 1):
        m.append(box(side * 0.24 - 0.015, side * 0.24 + 0.015, front + 0.30, -0.10, 0.50, 0.53, WOOD, bias=-0.1))
    # running gear
    for side in (-1, 1):
        m.append(wheel(side * 0.44, -0.02, 0.24, SPOKE, TYRE, width=0.04))
        m.append(wheel(side * 0.44, 0.92, 0.30, SPOKE, TYRE, width=0.04))
    m.append(box(-0.42, 0.42, -0.04, 0.00, 0.22, 0.26, T.IRON, bias=-0.3))
    m.append(box(-0.42, 0.42, 0.90, 0.94, 0.28, 0.32, T.IRON, bias=-0.3))
    m.append(box(-0.03, 0.03, -0.02, 0.92, 0.27, 0.31, WOOD, bias=-0.3))
    # the body: a shallow box, a dashboard, a seat with a back, and a box for goods behind
    m.append(box(-0.32, 0.32, 0.02, 1.16, 0.42, 0.56, BODY, top=(0.30, 0.22, 0.14)))
    m.append(box(-0.32, 0.32, 0.02, 0.05, 0.56, 0.80, BODY, bias=0.2))
    m.append(box(-0.30, 0.30, 0.36, 0.66, 0.56, 0.72, SEAT, top=(0.56, 0.17, 0.13), bias=0.2))
    m.append(box(-0.31, 0.31, 0.64, 0.70, 0.56, 0.98, SEAT, bias=0.3))
    m.append(box(-0.29, 0.29, 0.74, 1.14, 0.56, 0.78, WOOD, top=(0.62, 0.45, 0.27), bias=0.25))
    for side in (-1, 1):   # brass rails beside the seat, and a lamp on the dashboard
        m.append(box(side * 0.31 - 0.012, side * 0.31 + 0.012, 0.34, 0.68, 0.74, 0.77, TRIM, bias=0.35))
        m.append(box(side * 0.30 - 0.03, side * 0.30 + 0.03, 0.00, 0.06, 0.80, 0.90, TRIM, bias=0.4))
    return m


def sheet(name, model, kind):
    surf = cairo.ImageSurface(cairo.FORMAT_ARGB32, FW * 8, FH * 8)
    c = cairo.Context(surf)
    for i in range(T.DIRECTIONS):
        c.save()
        c.rectangle((i % 8) * FW, (i // 8) * FH, FW, FH)
        c.clip()
        c.translate((i % 8) * FW, (i // 8) * FH)
        if kind == "shadow":
            T.draw_shadow(c, model, i / T.DIRECTIONS, OX, OY)
        else:
            T.draw_frame(c, model, i / T.DIRECTIONS, OX, OY, mode="full")
        c.restore()
    rel = f"entity/{name}-1.png"
    surf.write_to_png(os.path.join(ROOT, "graphics", rel))
    return dict(files=[rel], width=FW, height=FH, line_length=8, lines_per_file=8, direction_count=T.DIRECTIONS,
                shift=((FW / 2 - OX) / T.TILE, (FH / 2 - OY) / T.TILE))


def icon(model):
    big = cairo.ImageSurface(cairo.FORMAT_ARGB32, FW, FH)
    T.draw_frame(cairo.Context(big), model, 0.25, OX, OY)
    s = cairo.ImageSurface(cairo.FORMAT_ARGB32, 64, 64)
    c = cairo.Context(s)
    k = 62 / 200
    c.translate(32 - OX * k, 36 - (OY - 28) * k)
    c.scale(k, k)
    c.set_source_surface(big, 0, 0)
    c.get_source().set_filter(cairo.FILTER_BEST)
    c.paint()
    s.write_to_png(os.path.join(ROOT, "graphics", "icons", "buggy.png"))


def look(model, folder):
    os.makedirs(folder, exist_ok=True)
    k = 2
    surf = cairo.ImageSurface(cairo.FORMAT_ARGB32, FW * 4 * k, FH * 2 * k)
    c = cairo.Context(surf)
    c.set_source_rgb(0.42, 0.36, 0.25)
    c.paint()
    c.scale(k, k)
    for n in range(8):
        c.save()
        c.translate((n % 4) * FW, (n // 4) * FH)
        T.draw_shadow(c, model, n / 8, OX, OY)
        T.draw_frame(c, model, n / 8, OX, OY)
        c.restore()
    surf.write_to_png(os.path.join(folder, "buggy-look.png"))


def main():
    model = buggy()
    body = sheet("buggy", model, "full")
    shadow = sheet("buggy-shadow", model, "shadow")
    icon(model)
    lines = ["-- Generated by art/make_buggy.py. Do not edit by hand.", "return {",
             T.entry("buggy", body), T.entry("buggy-shadow", shadow), "}"]
    with open(os.path.join(ROOT, "graphics", "buggy.lua"), "w") as f:
        f.write("\n".join(lines) + "\n")
    if len(sys.argv) > 2 and sys.argv[1] == "look":
        look(model, sys.argv[2])
    print("drew the buggy")


if __name__ == "__main__":
    main()
