#!/usr/bin/env python3
"""Draws the player's character: a railroad baron in a top hat and frock coat.

The baron is a jointed figure built from tubes, posed by a few numbers for each moment of each
animation (standing, running, swinging a pick, lying dead), turned to every direction the game
asks for and drawn with the same projection, light and paint mask as the rolling stock.
Usage: python3 art/baron.py            every sheet, the icon and graphics/character.lua
       python3 art/baron.py look DIR   review pictures only, into DIR
Body units are tiles: x to his right, y to his back (he faces -y), z up.

His waistcoat, hat band, cravat, cuffs, collar and coat lining are paint: black in the body
sheet, white in the mask, and the game tints them with the player's colour.
"""
import math, os, sys
from multiprocessing import Pool

import cairo
from PIL import Image

from train3d import ROOT, TILE, CP, SP, VIEW, LIGHT, SHADOW, P, Paint, BRASS, dot, sub, cross

OUT = os.path.join(ROOT, "graphics", "entity")
SS = 3                                      # drawn this many times too big, then shrunk
SIZE = 0.88                                 # the figure is built 2.3 tiles tall in his hat; drawn this much smaller

COAT = (0.17, 0.17, 0.21)
LAPEL = (0.25, 0.25, 0.30)
HAT = (0.11, 0.11, 0.13)
HAT_TOP = (0.20, 0.20, 0.23)
SHIRT = (0.93, 0.91, 0.86)
TROUSER = (0.47, 0.45, 0.43)
SPAT = (0.86, 0.84, 0.78)
SHOE = (0.08, 0.07, 0.07)
SKIN = (0.88, 0.68, 0.54)
NOSE = (0.80, 0.57, 0.45)
WHISKER = (0.70, 0.69, 0.67)
HAIR = (0.62, 0.61, 0.59)
EYE = (0.10, 0.08, 0.08)
CANE = (0.30, 0.17, 0.09)
HANDLE = (0.58, 0.41, 0.24)
PICK = (0.50, 0.51, 0.55)
CIGAR = (0.36, 0.22, 0.12)
EMBER = (1.00, 0.55, 0.15)
COMPANY = (0.87, 0.50, 0.13)                # the game's own default player colour, for previews
WAISTCOAT, BAND, CRAVAT = P(COMPANY), P(COMPANY), P(COMPANY, 0.80)
CUFF, COLLAR, LINING = P(COMPANY, 0.85), P(COMPANY, 0.70), P(COMPANY, 0.50)


def add(a, b): return (a[0] + b[0], a[1] + b[1], a[2] + b[2])
def mul(a, k): return (a[0] * k, a[1] * k, a[2] * k)
def lerp(a, b, t): return a + (b - a) * t
def mix(a, b, t): return (lerp(a[0], b[0], t), lerp(a[1], b[1], t), lerp(a[2], b[2], t))
def smooth(t): return t * t * (3 - 2 * t)


def unit(v):
    l = math.sqrt(dot(v, v)) or 1.0
    return (v[0] / l, v[1] / l, v[2] / l)


def newell(pts):
    """The normal of a polygon, sound even when its first corners lie in a line."""
    nx = ny = nz = 0.0
    for i in range(len(pts)):
        a, b = pts[i], pts[(i + 1) % len(pts)]
        nx += (a[1] - b[1]) * (a[2] + b[2])
        ny += (a[2] - b[2]) * (a[0] + b[0])
        nz += (a[0] - b[0]) * (a[1] + b[1])
    return unit((nx, ny, nz))


def centre(pts):
    n = len(pts)
    return (sum(p[0] for p in pts) / n, sum(p[1] for p in pts) / n, sum(p[2] for p in pts) / n)


class Fr:
    """A place and a facing. The three axes are where the part's own x, y and z point."""
    def __init__(self, o=(0, 0, 0), x=(1, 0, 0), y=(0, 1, 0), z=(0, 0, 1)):
        self.o, self.x, self.y, self.z = o, x, y, z

    def at(self, p):
        return (self.o[0] + self.x[0] * p[0] + self.y[0] * p[1] + self.z[0] * p[2],
                self.o[1] + self.x[1] * p[0] + self.y[1] * p[1] + self.z[1] * p[2],
                self.o[2] + self.x[2] * p[0] + self.y[2] * p[1] + self.z[2] * p[2])

    def moved(self, p):
        return Fr(self.at(p), self.x, self.y, self.z)

    def turned(self, axis, a):
        """Turned about one of its own axes. 'x': an upright part leans forward. 'z': to its
        right (clockwise from above). 'y': an upright part tips to its right."""
        c, s = math.cos(a), math.sin(a)
        x, y, z = self.x, self.y, self.z
        if axis == "x":
            return Fr(self.o, x, add(mul(y, c), mul(z, s)), add(mul(y, -s), mul(z, c)))
        if axis == "z":
            return Fr(self.o, add(mul(x, c), mul(y, s)), add(mul(x, -s), mul(y, c)), z)
        return Fr(self.o, add(mul(x, c), mul(z, -s)), y, add(mul(z, c), mul(x, s)))


def aimed(p0, p1, front=(0, -1, 0)):
    """A frame at p0 whose z runs towards p1 and whose -y is as near `front` as it can be."""
    z = unit(sub(p1, p0))
    f = sub(front, mul(z, dot(front, z)))
    if dot(f, f) < 1e-6:
        f = sub((1, 0, 0), mul(z, z[0]))
    y = mul(unit(f), -1)
    return Fr(p0, cross(y, z), y, z)


def front_angle(a):
    """How far round from straight ahead an angle about a part's z axis is, 0 to pi."""
    return abs((a + math.pi / 2 + math.pi) % (2 * math.pi) - math.pi)


class Mesh:
    """Faces: (points, colour, bias). Bias nudges the drawing order; more is drawn later."""
    def __init__(self):
        self.faces = []

    def face(self, pts, col, mid, bias=0.0, inside=None):
        if col is None:
            return
        clean = []
        for p in pts:
            if not clean or max(abs(p[i] - clean[-1][i]) for i in range(3)) > 1e-7:
                clean.append(p)
        if len(clean) > 1 and max(abs(clean[0][i] - clean[-1][i]) for i in range(3)) <= 1e-7:
            clean.pop()
        if len(clean) < 3:
            return
        if dot(newell(clean), sub(centre(clean), mid)) < 0:
            clean = clean[::-1]
        self.faces.append((clean, col, bias))
        if inside is not None:
            self.faces.append((clean[::-1], inside, bias - 0.004))

    def tube(self, fr, rings, col, n=14, caps=(True, True), bias=0.0, inside=None, cap_cols=(None, None)):
        """Rings (z, rx, ry, cx, cy) about the frame's z axis, joined into a skin. `col` is a
        colour, or a function of (band, angle, ring before, ring after) giving one or None."""
        loops = []
        for z, rx, ry, cx, cy in rings:
            loops.append([fr.at((cx + rx * math.cos(2 * math.pi * i / n), cy + ry * math.sin(2 * math.pi * i / n), z)) for i in range(n)])
        for j in range(len(rings) - 1):
            a, b = loops[j], loops[j + 1]
            mid = fr.at(((rings[j][3] + rings[j + 1][3]) / 2, (rings[j][4] + rings[j + 1][4]) / 2, (rings[j][0] + rings[j + 1][0]) / 2))
            for i in range(n):
                k = (i + 1) % n
                c = col(j, 2 * math.pi * (i + 0.5) / n, rings[j], rings[j + 1]) if callable(col) else col
                self.face([a[i], a[k], b[k], b[i]], c, mid, bias, inside)
        whole = fr.at((0, 0, (rings[0][0] + rings[-1][0]) / 2))
        plain = None if callable(col) else col
        if caps[0]:
            self.face(loops[0], cap_cols[0] or plain, whole, bias)
        if caps[1]:
            self.face(loops[-1], cap_cols[1] or plain, whole, bias)

    def rod(self, p0, p1, r0, r1, col, n=8, parts=2, front=(0, -1, 0), bias=0.0, squash=1.0):
        fr = aimed(p0, p1, front)
        l = math.sqrt(dot(sub(p1, p0), sub(p1, p0)))
        rings = [(l * i / parts, lerp(r0, r1, i / parts), lerp(r0, r1, i / parts) * squash, 0, 0) for i in range(parts + 1)]
        self.tube(fr, rings, col, n=n, bias=bias)
        return fr

    def ball(self, fr, rx, ry, rz, col, n=14, m=7, bias=0.0):
        rings = []
        for j in range(m + 1):
            lat = -math.pi / 2 + math.pi * j / m
            rings.append((rz * math.sin(lat), rx * math.cos(lat), ry * math.cos(lat), 0, 0))
        self.tube(fr, rings, col, n=n, caps=(False, False), bias=bias)

    def block(self, fr, x0, x1, y0, y1, z0, z1, col, top=None, bias=0.0):
        a, b, c, d = fr.at((x0, y0, z0)), fr.at((x1, y0, z0)), fr.at((x1, y1, z0)), fr.at((x0, y1, z0))
        e, f, g, h = fr.at((x0, y0, z1)), fr.at((x1, y0, z1)), fr.at((x1, y1, z1)), fr.at((x0, y1, z1))
        mid = fr.at(((x0 + x1) / 2, (y0 + y1) / 2, (z0 + z1) / 2))
        for pts, cc in (([e, f, g, h], top or col), ([a, b, c, d], col), ([a, b, f, e], col), ([d, c, g, h], col), ([a, d, h, e], col), ([b, c, g, f], col)):
            self.face(pts, cc, mid, bias)

    def ring(self, fr, z0, z1, r_in, r_out, col, n=16, bias=0.0):
        """A flat washer: the brim of a hat."""
        def loop(r, z):
            return [fr.at((r * math.cos(2 * math.pi * i / n), r * math.sin(2 * math.pi * i / n), z)) for i in range(n)]
        it, ot, ib, ob = loop(r_in, z1), loop(r_out, z1), loop(r_in, z0), loop(r_out, z0)
        for i in range(n):
            k = (i + 1) % n
            a = 2 * math.pi * (i + 0.5) / n
            mid = fr.at(((r_in + r_out) / 2 * math.cos(a), (r_in + r_out) / 2 * math.sin(a), (z0 + z1) / 2))
            self.face([it[i], it[k], ot[k], ot[i]], col, mid, bias)
            self.face([ib[i], ib[k], ob[k], ob[i]], col, mid, bias)
            self.face([ot[i], ot[k], ob[k], ob[i]], col, mid, bias)


def reach(root, target, l1, l2, pole):
    """Two bones from `root` towards `target`: returns the joint between them and where the far
    end really gets to. The joint bends towards `pole`."""
    d = sub(target, root)
    dist = math.sqrt(dot(d, d)) or 1e-6
    u = mul(d, 1 / dist)
    dist = max(abs(l1 - l2) + 0.01, min(l1 + l2 - 0.004, dist))
    a = (l1 * l1 - l2 * l2 + dist * dist) / (2 * dist)
    h = math.sqrt(max(0.0, l1 * l1 - a * a))
    side = sub(pole, mul(u, dot(pole, u)))
    if dot(side, side) < 1e-8:
        side = (0, 0, -1)
    side = unit(side)
    return add(add(root, mul(u, a)), mul(side, h)), add(root, mul(u, dist))


# ---------------------------------------------------------------------------- the figure

THIGH, SHIN, ANKLE = 0.47, 0.45, 0.08
UPPER, FORE = 0.31, 0.29
HIP_X, SHOULDER = 0.10, (0.255, 0.0, 0.52)


def torso_frame(pose):
    pelvis = Fr(pose["hip"]).turned("z", pose.get("turn", 0.0))
    return pelvis, pelvis.turned("z", pose.get("twist", 0.0)).turned("x", pose.get("lean", 0.0)).turned("y", pose.get("tip", 0.0))


def figure(pose):
    """The baron in one pose, as a Mesh."""
    m = Mesh()
    pelvis, torso = torso_frame(pose)
    fwd = mul(pelvis.y, -1)
    breath = pose.get("breath", 0.0)

    # legs: thigh, shin with a spat over the ankle, shoe
    for side, (ankle, toes, yaw) in zip((-1, 1), pose["feet"]):
        hip = pelvis.at((side * HIP_X, 0.0, -0.02))
        knee, ankle = reach(hip, ankle, THIGH, SHIN, add(fwd, mul(pelvis.x, side * 0.25)))
        m.rod(hip, knee, 0.098, 0.076, TROUSER, n=8, parts=2, front=fwd)
        m.rod(knee, ankle, 0.074, 0.054, lambda j, a, r0, r1: SPAT if j >= 2 else TROUSER, n=8, parts=3, front=fwd)
        foot = Fr(ankle, pelvis.x, pelvis.y, (0, 0, 1)).turned("z", side * yaw).turned("x", toes)
        m.block(foot, -0.058, 0.058, -0.03, 0.085, -ANKLE, -0.01, SHOE)                    # heel
        m.block(foot, -0.055, 0.055, -0.215, -0.03, -ANKLE, -0.035, SHOE, top=(0.16, 0.14, 0.14))

    # the skirt of the coat: open down the front, lined in the company's colour
    tb, flare = pose.get("tails", (0.0, 0.0))
    skirt = pelvis.turned("x", pose.get("lean", 0.0) * 0.35)
    rings = [(0.12, 0.248, 0.222, 0, -0.046), (-0.04, 0.262, 0.215, 0, -0.01 + tb * 0.15), (-0.20, 0.272, 0.215, 0, tb * 0.45),
             (-0.34, 0.284 + flare * 0.6, 0.220, 0, tb * 0.78), (-0.46, 0.292 + flare, 0.224, 0, tb)]
    m.tube(skirt, rings, lambda j, a, r0, r1: None if front_angle(a) < 0.60 else COAT, n=16, caps=(False, False), inside=LINING)

    # the body: a paunch in a waistcoat, shirt front and cravat, the coat round the rest
    def body(j, a, r0, r1):
        d = front_angle(a)
        if j == 6:
            return SHIRT                      # a high starched collar
        if j == 5:
            return SHIRT if d < 0.45 else LAPEL if d < 1.0 else COLLAR
        if j == 4:
            return SHIRT if d < 0.40 else LAPEL if d < 0.85 else COAT
        if j == 3:
            return SHIRT if d < 0.22 else WAISTCOAT if d < 0.62 else LAPEL if d < 0.85 else COAT
        return WAISTCOAT if d < 0.62 else COAT
    swell = 1 + 0.035 * breath
    rings = [(0.00, 0.215, 0.165, 0, -0.010), (0.12, 0.245, 0.222, 0, -0.050), (0.26, 0.245, 0.205 * swell, 0, -0.040),
             (0.40, 0.250, 0.168 * swell, 0, -0.014), (0.50, 0.250, 0.142, 0, 0.0), (0.56, 0.205, 0.120, 0, 0.0),
             (0.60, 0.090, 0.090, 0, 0.0), (0.68, 0.074, 0.076, 0, -0.004)]
    m.tube(torso, rings, body, n=16)
    for z, y in ((0.07, -0.236), (0.17, -0.268), (0.27, -0.240)):                          # waistcoat buttons
        m.block(torso, -0.015, 0.015, y - 0.012, y + 0.006, z - 0.015, z + 0.015, BRASS, bias=0.03)
    m.rod(torso.at((0.02, -0.262, 0.215)), torso.at((0.135, -0.228, 0.160)), 0.010, 0.010, BRASS, n=4, parts=1, bias=0.03)   # watch chain
    m.block(torso, -0.046, 0.046, -0.172, -0.120, 0.505, 0.585, CRAVAT, bias=0.03)        # cravat

    # arms: coat sleeves with coloured cuffs
    def sleeve(j, a, r0, r1):
        return CUFF if j == 2 else COAT
    hands = []
    for side, target in zip((-1, 1), pose["hands"]):
        shoulder = torso.at((side * SHOULDER[0], SHOULDER[1], SHOULDER[2]))
        pole = pose.get("elbows", ((-0.5, 1.0, -0.6), (0.5, 1.0, -0.6)))[0 if side < 0 else 1]
        elbow, wrist = reach(shoulder, target, UPPER, FORE, pole)
        m.rod(shoulder, elbow, 0.074, 0.062, COAT, n=8, parts=2, front=fwd)
        fore = m.rod(elbow, wrist, 0.060, 0.050, sleeve, n=8, parts=3, front=fwd)
        m.ball(fore.moved((0, 0, FORE + 0.03)), 0.046, 0.046, 0.055, SKIN, n=8, m=4)
        hands.append(fore.at((0, 0, FORE + 0.03)))
    m.ball(Fr(torso.at((-SHOULDER[0] + 0.02, 0, SHOULDER[2] - 0.01))), 0.075, 0.075, 0.07, COAT, n=8, m=4)
    m.ball(Fr(torso.at((SHOULDER[0] - 0.02, 0, SHOULDER[2] - 0.01))), 0.075, 0.075, 0.07, COAT, n=8, m=4)

    # head: whiskers down the cheeks joined by a moustache, a bare chin
    head = torso.moved((0, -0.016, 0.815)).turned("x", -pose.get("lean", 0.0) * 0.7 + pose.get("nod", 0.0)).turned("z", pose.get("look", 0.0))
    RX, RY, RZ = 0.152, 0.164, 0.178

    def face(j, a, r0, r1):
        u = (r0[0] + r1[0]) / 2 / RZ
        d = front_angle(a)
        if u > 0.50:
            return HAIR
        if d > 1.80:
            return HAIR if u > -0.40 else SKIN
        if d > 1.00:
            return WHISKER if -0.80 < u < 0.30 else SKIN
        if d > 0.42:
            return WHISKER if -0.85 < u < -0.20 else SKIN
        return WHISKER if -0.56 < u < -0.26 else SKIN
    m.ball(head, RX, RY, RZ, face, n=16, m=10)
    m.block(head, -0.022, 0.022, -RY - 0.032, -RY + 0.03, -0.060, 0.010, NOSE, bias=0.02)
    for side in (-1, 1):
        m.block(head, side * 0.062 - 0.018, side * 0.062 + 0.018, -RY * 0.95 - 0.012, -RY * 0.95 + 0.02, 0.000, 0.032, EYE, bias=0.02)
    if pose.get("cigar", True):
        a, b = head.at((0.055, -RY + 0.01, -0.085)), head.at((0.095, -RY - 0.115, -0.095))
        m.rod(a, b, 0.014, 0.013, CIGAR, n=5, parts=1, bias=0.03)
        m.rod(b, add(b, mul(unit(sub(b, a)), 0.022)), 0.013, 0.011, EMBER, n=5, parts=1, bias=0.03)
    if pose.get("hat", True):
        top_hat(m, head.moved((0, 0.030, 0.100)).turned("x", -0.26))

    for thing in pose.get("things", ()):
        kind = thing[0]
        if kind == "cane":
            cane(m, thing[1], thing[2])
        elif kind == "pick":
            pick(m, thing[1], thing[2], thing[3])
        elif kind == "hat":
            top_hat(m, thing[1])
    return m


def top_hat(m, fr):
    m.ring(fr, 0.0, 0.024, 0.160, 0.240, HAT, n=16)
    m.tube(fr, [(0.022, 0.164, 0.164, 0, 0), (0.105, 0.162, 0.162, 0, 0), (0.24, 0.166, 0.166, 0, 0), (0.37, 0.178, 0.178, 0, 0)],
           lambda j, a, r0, r1: BAND if j == 0 else HAT, n=16, caps=(True, True), cap_cols=(HAT, HAT_TOP))


def cane(m, knob, tip):
    m.rod(knob, tip, 0.015, 0.012, CANE, n=5, parts=6)
    m.ball(Fr(knob), 0.032, 0.032, 0.032, BRASS, n=8, m=4, bias=0.01)


def pick(m, butt, head, swing):
    """A pick: `swing` is the way its points face, square to the handle."""
    m.rod(butt, head, 0.020, 0.022, HANDLE, n=5, parts=5)
    along = unit(sub(head, butt))
    for s in (-1, 1):
        mid = add(add(head, mul(swing, s * 0.15)), mul(along, -0.012))
        tip = add(add(head, mul(swing, s * 0.30)), mul(along, -0.060))
        m.rod(head, mid, 0.034, 0.026, PICK, n=5, parts=1, front=along, bias=0.01)
        m.rod(mid, tip, 0.026, 0.007, PICK, n=5, parts=1, front=along, bias=0.01)


# ---------------------------------------------------------------------------- the animations

def standing(t):
    """Waiting: a hand on his cane, a thumb in his waistcoat, looking about. Now and then he taps
    the cane."""
    b = math.sin(2 * math.pi * t)
    pose = dict(hip=(0, 0.01, 0.985 + 0.004 * b), lean=-0.05 + 0.012 * b, breath=b,
                feet=[((-0.125, 0.03, ANKLE), 0.0, 0.30), ((0.125, -0.02, ANKLE), 0.0, 0.30)],
                look=0.30 * math.sin(2 * math.pi * t + 1.2), tails=(0.012 * b, 0.0))
    _, torso = torso_frame(pose)
    tap = 0.055 * math.sin(math.pi * (t - 0.68) / 0.18) if 0.68 < t < 0.86 else 0.0
    knob, tip = (0.385, -0.150, 0.865 + tap), (0.430, -0.270, tap)
    pose["hands"] = [torso.at((-0.165, -0.275, 0.235)), add(knob, (0, 0, 0.035))]
    pose["elbows"] = ((-0.8, 0.5, -0.9), (0.6, 1.0, -0.5))
    pose["things"] = [("cane", knob, tip)]
    return pose


def step(ph):
    """Where one ankle is through a running stride, how far its toes point down."""
    ph %= 1.0
    down = 0.38
    if ph < down:
        s = ph / down
        return (-0.30 + 0.66 * s, ANKLE + 0.05 * s ** 3, lerp(-0.22, 0.65, s * s))
    s = (ph - down) / (1 - down)
    y = 0.36 - 0.66 * (0.5 - 0.5 * math.cos(math.pi * s))
    z = ANKLE + 0.05 + 0.24 * math.sin(math.pi * s) ** 0.8 + 0.10 * math.sin(math.pi * min(1.0, s * 1.7))
    return (y, z, lerp(0.95, -0.22, smooth(s)))


def running(t):
    """Two strides: coat tails flying, cane tucked in his right hand."""
    c = math.cos(2 * math.pi * t)
    pose = dict(hip=(0, 0, 0.945 - 0.030 * math.cos(4 * math.pi * (t - 0.19))), lean=0.17, twist=-0.16 * c,
                tails=(0.12 + 0.035 * math.sin(4 * math.pi * t + 0.6), 0.0), look=0.0, breath=0.0)
    feet = []
    for side, ph in ((-1, t), (1, t + 0.5)):
        y, z, toes = step(ph)
        feet.append(((side * 0.105, y, z), toes, 0.06))
    pose["feet"] = feet
    hands = []
    for side, k in ((-1, -c), (1, c)):           # k: 1 with the hand forward, -1 with it back
        hands.append((side * (0.285 - 0.07 * max(0.0, k)), -0.05 - 0.27 * k, 1.17 + 0.13 * k))
    pose["hands"] = hands
    pose["elbows"] = ((-0.35, 1.0, -0.75), (0.35, 1.0, -0.75))
    d = unit((0.10, -0.86, 0.32 + 0.22 * c))
    grip = add(hands[1], (0.02, -0.01, -0.035))
    pose["things"] = [("cane", add(grip, mul(d, 0.30)), add(grip, mul(d, -0.56)))]
    return pose


SWING_TOP, SWING_HIT = 2.05, -0.92


def swinging(t):
    """Swinging a pick: up over the shoulder, down hard (it lands at frame 19 of 26), a rebound."""
    if t < 0.50:
        th = lerp(SWING_HIT, SWING_TOP, smooth(t / 0.50))
    elif t < 0.58:
        th = SWING_TOP + 0.05 * math.sin(math.pi * (t - 0.50) / 0.08)
    elif t < 19 / 26:
        th = lerp(SWING_TOP, SWING_HIT, ((t - 0.58) / (19 / 26 - 0.58)) ** 2)
    else:
        u = (t - 19 / 26) / (1 - 19 / 26)
        th = SWING_HIT + 0.22 * math.sin(math.pi * u) * (1 - u)
    k = (SWING_TOP - th) / (SWING_TOP - SWING_HIT)          # 0 at the top, 1 at the blow
    pose = dict(hip=(0, -0.02 - 0.05 * k, 0.935 - 0.035 * k), lean=-0.12 + 0.52 * k, twist=0.10 * (1 - k),
                feet=[((-0.16, -0.17, ANKLE), 0.0, 0.20), ((0.16, 0.15, ANKLE), 0.0, 0.35)],
                tails=(0.04 + 0.05 * (1 - k), 0.01), nod=0.10 * k, breath=0.0, cigar=True)
    _, torso = torso_frame(pose)
    pivot = add(torso.at((0, -0.07, 0.49)), (0.07 * (1 - k), 0, 0))
    u = (0.0, -math.cos(th), math.sin(th))
    perp = (0.0, -math.sin(th), -math.cos(th))
    pose["hands"] = [add(add(pivot, mul(u, 0.45)), (-0.02, 0, 0)), add(add(pivot, mul(u, 0.33)), (0.02, 0, 0))]
    pose["elbows"] = ((-1.0, 0.3, -0.6), (1.0, 0.3, -0.6))
    pose["things"] = [("pick", add(pivot, mul(u, 0.22)), add(pivot, mul(u, 0.98)), perp)]
    return pose


def lying(which):
    """Run down by a train. Two ways of lying, with his hat and cane on the ground beside him."""
    if which == 0:      # on his back
        pose = dict(hip=(0, 0, 1.0), lean=-0.04, feet=[((-0.20, -0.06, 0.10), 0.5, 0.5), ((0.14, 0.05, 0.09), 0.5, 0.4)],
                    hands=[(-0.62, -0.02, 1.52), (0.50, -0.05, 1.02)], elbows=((-0.3, 0.2, -1.0), (1.0, 0.2, 0.2)),
                    look=0.5, hat=False, cigar=False, tails=(0.10, 0.10))
        flip, yaw = -math.pi / 2, 1.05
    else:               # on his face
        pose = dict(hip=(0, 0, 1.0), lean=0.05, feet=[((-0.12, 0.04, 0.10), 0.9, 0.2), ((0.26, 0.10, 0.20), 0.9, 0.6)],
                    hands=[(-0.40, -0.10, 1.95), (0.58, -0.02, 1.30)], elbows=((-1.0, 0.2, 0.2), (0.6, 0.3, -1.0)),
                    look=-0.8, hat=False, cigar=False, tails=(0.06, 0.12))
        flip, yaw = math.pi / 2, -2.25
    m = figure(pose)
    lie = Fr((0, 0, 0)).turned("z", yaw).turned("x", flip)
    faces = [([lie.at(p) for p in pts], col, bias) for pts, col, bias in m.faces]
    low = min(p[2] for pts, _, _ in faces for p in pts)
    mid = centre([p for pts, _, _ in faces for p in pts])
    faces = [([(p[0] - mid[0], p[1] - mid[1], p[2] - low) for p in pts], col, bias) for pts, col, bias in faces]
    m.faces = faces
    head = lie.at((0, 0, 2.0))
    head = (head[0] - mid[0], head[1] - mid[1], 0)
    away = unit((head[0], head[1], 0))
    top_hat(m, Fr(add(head, add(mul(away, 0.38), (0.22 if which == 0 else -0.25, 0.10, 0.0)))).turned("z", 0.7).turned("y", 0.12 if which == 0 else -0.10))
    k = add(mul(away, -0.2), (-0.75 if which == 0 else 0.70, 0.30, 0.03))
    cane(m, k, add(k, (0.25 if which == 0 else -0.45, 0.80, -0.015)))
    return m


# ---------------------------------------------------------------------------- drawing

def turn(faces, orient):
    a = 2 * math.pi * orient
    ca, sa = math.cos(a), math.sin(a)
    return [([(p[0] * ca - p[1] * sa, p[0] * sa + p[1] * ca, p[2]) for p in pts], col, bias) for pts, col, bias in faces]


def draw(faces, w, h, ox, oy, mode):
    """Faces already turned, drawn far to near. mode: "full" (preview and icon), "body" (paint
    black), "mask" (paint only, white) or "shadow". Returns a PIL image w by h."""
    surf = cairo.ImageSurface(cairo.FORMAT_ARGB32, w * SS, h * SS)
    tile = TILE * SIZE
    c = cairo.Context(surf)
    c.scale(SS, SS)
    c.set_line_join(cairo.LINE_JOIN_ROUND)
    if mode == "shadow":
        c.push_group()
        c.set_source_rgb(0, 0, 0)
        for pts, _, _ in faces:
            for i, p in enumerate(pts):
                q = (ox + (p[0] + p[2] * SHADOW[0]) * tile, oy + (p[1] + p[2] * SHADOW[1]) * CP * tile)
                (c.move_to if i == 0 else c.line_to)(*q)
            c.close_path()
            c.fill_preserve()
            c.set_line_width(0.4)
            c.stroke()
        c.pop_group_to_source()
        c.paint_with_alpha(0.5)
    else:
        seen = []
        for pts, col, bias in faces:
            n = newell(pts)
            if dot(n, VIEW) >= -1e-6:
                continue
            mid = centre(pts)
            seen.append((mid[1] * CP + mid[2] * SP + bias, pts, col, n))
        seen.sort(key=lambda f: f[0])
        for _, pts, col, n in seen:
            lit = 0.46 + 0.70 * max(0.0, dot(n, LIGHT))
            for i, p in enumerate(pts):
                q = (ox + p[0] * tile, oy + (p[1] * CP - p[2] * SP) * tile)
                (c.move_to if i == 0 else c.line_to)(*q)
            c.close_path()
            if mode == "mask":
                if isinstance(col, Paint):
                    g = min(1.0, col.level * lit)
                    c.set_operator(cairo.OPERATOR_OVER)
                    c.set_source_rgb(g, g, g)
                else:
                    c.set_operator(cairo.OPERATOR_CLEAR)
            elif mode == "body" and isinstance(col, Paint):
                c.set_source_rgb(0.02, 0.02, 0.02)
            elif isinstance(col, Paint):
                c.set_source_rgb(*(min(1.0, v * col.level * lit) for v in col))
            else:
                c.set_source_rgb(*(min(1.0, v * lit) for v in col))
            c.fill_preserve()
            c.set_line_width(0.45)
            c.stroke()
        c.set_operator(cairo.OPERATOR_OVER)
    surf.flush()
    im = Image.frombuffer("RGBa", (w * SS, h * SS), bytes(surf.get_data()), "raw", "BGRa", surf.get_stride(), 1)
    return im.resize((w, h), Image.BOX).convert("RGBA")


# name: (frames, directions, pose at a moment, room to draw in (w, h, ox, oy), speed in the game)
ANIMS = {
    "idle": (22, 8, standing, (224, 256, 112, 200), 0.15),
    "running": (22, 8, running, (288, 288, 144, 216), 0.6),
    "running-gun": (22, 18, running, (288, 288, 144, 216), 0.6),      # the game wants 18 ways with a gun in hand
    "mining": (26, 8, swinging, (448, 448, 224, 320), 0.9),
}
SHADOW_ROOM = 320          # shadows fall to the right: this much more room there


def strip(job):
    """One direction of one animation: three lists of (cropped image, where it sat) per frame."""
    name, d = job
    frames, dirs, pose, (w, h, ox, oy), _ = ANIMS[name]
    out = {"": [], "-mask": [], "-shadow": []}
    for f in range(frames):
        faces = turn(figure(pose(f / frames)).faces, d / dirs)
        for kind, mode, ww in (("", "body", w), ("-mask", "mask", w), ("-shadow", "shadow", w + SHADOW_ROOM)):
            im = draw(faces, ww, h, ox, oy, mode)
            box = im.getbbox() or (ox, oy, ox + 1, oy + 1)
            out[kind].append((im.crop(box), box))
    return name, d, out


def pack(name, rows, ox, oy):
    """Rows of (image, box) into one sheet whose frames all share a size. Returns its Lua entry.
    A shadow sheet is kept at half the size (an exact 2x2 average; every frame is an even number of
    pixels each way) and drawn at scale 1: a soft shadow loses nothing and takes a quarter of the
    memory."""
    boxes = [b for row in rows for _, b in row]
    x0, y0 = min(b[0] for b in boxes), min(b[1] for b in boxes)
    x1, y1 = max(b[2] for b in boxes), max(b[3] for b in boxes)
    fw, fh = x1 - x0 + (x1 - x0) % 2, y1 - y0 + (y1 - y0) % 2
    sheet = Image.new("RGBA", (fw * len(rows[0]), fh * len(rows)), (0, 0, 0, 0))
    for r, row in enumerate(rows):
        for f, (im, b) in enumerate(row):
            sheet.paste(im, (f * fw + b[0] - x0, r * fh + b[1] - y0))
    rel = f"entity/baron-{name}.png"
    sx, sy = (x0 + fw / 2 - ox) / TILE, (y0 + fh / 2 - oy) / TILE
    k = 2 if name.endswith("-shadow") else 1
    if k == 2:
        sheet = sheet.convert("RGBa").reduce(2).convert("RGBA")
    sheet.save(os.path.join(ROOT, "graphics", rel), optimize=True)
    return (f'  ["{name}"] = {{filename = "__GoldRush__/graphics/{rel}", width = {fw // k}, height = {fh // k}, frame_count = {len(rows[0])}, '
            f'direction_count = {len(rows)}, line_length = {len(rows[0])}, shift = {{{sx:.4f}, {sy:.4f}}}, scale = {0.5 * k:g}}},')


def dead():
    w, h, ox, oy = 448, 384, 224, 224
    out = {"": [], "-mask": [], "-shadow": []}
    for which in (0, 1):
        faces = lying(which).faces
        for kind, mode, ww in (("", "body", w), ("-mask", "mask", w), ("-shadow", "shadow", w + SHADOW_ROOM)):
            im = draw(faces, ww, h, ox, oy, mode)
            box = im.getbbox()
            out[kind].append((im.crop(box), box))
    return [pack("dead" + kind, [out[kind]], ox, oy).replace("direction_count = 1, ", "") for kind in ("", "-mask", "-shadow")]


def icon():
    """His head and shoulders, for the game's lists."""
    pose = standing(0.0)
    pose["look"] = 0.35
    faces = turn(figure(pose).faces, 0.5)
    global SIZE
    keep, SIZE = SIZE, 92 / TILE
    try:
        im = draw(faces, 64, 64, 31, 161, "full")
    finally:
        SIZE = keep
    im.save(os.path.join(ROOT, "graphics", "icons", "baron.png"))


def main():
    os.makedirs(OUT, exist_ok=True)
    jobs = [(name, d) for name, a in ANIMS.items() for d in range(a[1])]
    with Pool() as pool:
        done = pool.map(strip, jobs, chunksize=1)
    lines = ["-- Generated by art/baron.py. Do not edit by hand.", "return {"]
    for name, (frames, dirs, _, (w, h, ox, oy), speed) in ANIMS.items():
        rows = {d: out for n, d, out in done if n == name}
        for kind in ("", "-mask", "-shadow"):
            lines.append(pack(name + kind, [rows[d][kind] for d in range(dirs)], ox, oy))
        lines.append(f'  ["{name}-speed"] = {speed},')
        print("drew", name)
    lines += dead()
    icon()
    lines.append("}")
    with open(os.path.join(ROOT, "graphics", "character.lua"), "w") as f:
        f.write("\n".join(lines) + "\n")


# ---------------------------------------------------------------------------- looking it over

GROUND = (104, 92, 58, 255)


def dressed(faces, w, h, ox, oy, colour=COMPANY, shadow=True):
    """A frame as the game shows it: shadow, body, then the mask in a company's colour."""
    out = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    if shadow:
        out.alpha_composite(draw(faces, w, h, ox, oy, "shadow"))
    out.alpha_composite(draw(faces, w, h, ox, oy, "body"))
    mask = draw(faces, w, h, ox, oy, "mask")
    r, g, b, a = mask.split()
    tint = Image.merge("RGBA", (r.point(lambda v: v * colour[0]), g.point(lambda v: v * colour[1]), b.point(lambda v: v * colour[2]), a))
    out.alpha_composite(tint)
    return out


def look(folder):
    os.makedirs(folder, exist_ok=True)

    def board(name, cells, w, h, ox, oy, per_row, zoom=2, colour=COMPANY):
        rows = (len(cells) + per_row - 1) // per_row
        sheet = Image.new("RGBA", (w * per_row, h * rows), GROUND)
        for i, faces in enumerate(cells):
            sheet.alpha_composite(dressed(faces, w, h, ox, oy, colour), ((i % per_row) * w, (i // per_row) * h))
        if zoom != 1:
            sheet = sheet.resize((sheet.width * zoom, sheet.height * zoom), Image.NEAREST)
        sheet.save(os.path.join(folder, name + ".png"))

    board("idle-around", [turn(figure(standing(0.1)).faces, d / 8) for d in range(8)], 150, 160, 62, 132, 8)
    board("idle-time", [turn(figure(standing(f / 22)).faces, 0.5) for f in range(0, 22, 2)], 150, 160, 62, 132, 11)
    board("run-east", [turn(figure(running(f / 22)).faces, 0.25) for f in range(0, 22, 3)], 190, 170, 80, 138, 8, zoom=3)
    board("run-south", [turn(figure(running(f / 22)).faces, 0.5) for f in range(0, 22, 3)], 190, 170, 95, 138, 8, zoom=3)
    board("run-around", [turn(figure(running(0.05)).faces, d / 8) for d in range(8)], 190, 170, 80, 138, 8)
    board("mine-east", [turn(figure(swinging(f / 26)).faces, 0.25) for f in (0, 5, 9, 13, 16, 17, 18, 19, 21)], 230, 250, 90, 205, 9, zoom=2)
    board("mine-around", [turn(figure(swinging(f / 26)).faces, d / 8) for d in (0, 3, 4, 6) for f in (13, 19)], 250, 250, 125, 205, 8, zoom=2)
    board("dead", [lying(0).faces, lying(1).faces], 300, 220, 120, 120, 2)
    board("colours", [turn(figure(standing(0.1)).faces, 0.5 + 0.06 * i) for i in range(6)], 150, 160, 62, 132, 6)
    big = [turn(figure(standing(0.1)).faces, o) for o in (0.5, 0.375, 0.25, 0.0)]
    sheet = Image.new("RGBA", (150 * 4, 160), GROUND)
    for i, faces in enumerate(big):
        sheet.alpha_composite(dressed(faces, 150, 160, 62, 132), (i * 150, 0))
    sheet.resize((sheet.width * 4, sheet.height * 4), Image.NEAREST).save(os.path.join(folder, "close.png"))


if __name__ == "__main__":
    if len(sys.argv) > 2 and sys.argv[1] == "look":
        look(sys.argv[2])
    else:
        main()
