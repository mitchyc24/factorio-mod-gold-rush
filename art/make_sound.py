#!/usr/bin/env python3
"""Makes every Gold Rush sound from scratch: no recordings, only arithmetic.

Usage: python3 art/make_sound.py [name ...]     (no names: everything)
Writes sound/*.ogg. Needs ffmpeg (with libvorbis) to pack the result; nothing else.
Everything is seeded, so a rerun gives the same samples.

Each sound is a function that returns a list of samples (mono) or a pair of lists (stereo) at
44.1 kHz. The pieces they are built from: noise, sine partials that die away, two-pole
filters, and envelopes. A sound that is played round and round (the saloon piano, the engine,
the crickets, the works) is written so that its end runs into its beginning: anything still
ringing at the end is folded back on to the start.

Nobody has listened to these on the machine that wrote them: they were checked by their
levels and their spectra only (`make_sound.py check`).
"""
import array, math, os, random, subprocess, sys, wave
from multiprocessing import Pool

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "sound")
SR = 44100
TAU = 2 * math.pi


# ---------------------------------------------------------------------------- pieces

def silence(seconds):
    return [0.0] * int(seconds * SR)


def noise(n, rnd):
    r = rnd.random
    return [r() * 2 - 1 for _ in range(n)]


def biquad(x, kind, f, q=0.707, wrap=False):
    """A two-pole filter (the usual cookbook ones). wrap: run it round a loop twice, so the
    filter has already settled when it reaches the start."""
    w = TAU * f / SR
    cs, al = math.cos(w), math.sin(w) / (2 * q)
    if kind == "lp":
        b0, b1, b2 = (1 - cs) / 2, 1 - cs, (1 - cs) / 2
    elif kind == "hp":
        b0, b1, b2 = (1 + cs) / 2, -(1 + cs), (1 + cs) / 2
    else:  # band-pass, peak gain 1
        b0, b1, b2 = al, 0.0, -al
    a0, a1, a2 = 1 + al, -2 * cs, 1 - al
    b0, b1, b2, a1, a2 = b0 / a0, b1 / a0, b2 / a0, a1 / a0, a2 / a0
    x1 = x2 = y1 = y2 = 0.0
    out = []
    for _ in range(2 if wrap else 1):
        out = []
        push = out.append
        for v in x:
            y = b0 * v + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2
            x2, x1, y2, y1 = x1, v, y1, y
            push(y)
    return out


def add(dst, src, at=0, gain=1.0, wrap=False):
    """Mix src into dst starting at sample `at`. wrap: what runs off the end comes in at the start."""
    n = len(dst)
    for i, v in enumerate(src):
        j = at + i
        if j >= n:
            if not wrap:
                break
            j %= n
        dst[j] += v * gain


def partial(n, f, amp, decay, phase=0.0, bend=None):
    """A sine that dies away: amp * exp(-t / decay). bend(t) scales the frequency."""
    out = []
    push = out.append
    sin = math.sin
    w = TAU * f / SR
    d = math.exp(-1.0 / (decay * SR)) if decay else 1.0
    ph, a = phase, amp
    if bend is None:
        for _ in range(n):
            push(a * sin(ph))
            ph += w
            a *= d
    else:
        for i in range(n):
            push(a * sin(ph))
            ph += w * bend(i / SR)
            a *= d
    return out


def env(x, attack, release, power=1.0):
    """Fade in over `attack` seconds and out over `release` seconds."""
    n = len(x)
    na, nr = int(attack * SR), int(release * SR)
    out = list(x)
    for i in range(min(na, n)):
        out[i] *= (i / na) ** power
    for i in range(min(nr, n)):
        out[n - 1 - i] *= (i / nr) ** power
    return out


def scale(x, g):
    return [v * g for v in x]


def peak(x):
    return max(1e-9, max(abs(v) for v in x))


def normalise(x, to=0.9):
    g = to / peak(x)
    return [v * g for v in x]


def soft(x, drive=1.0):
    t = math.tanh
    return [t(v * drive) for v in x]


def echo(x, delay, feedback, mix, wrap=False):
    """A plain feedback echo: a stand-in for a room or a hillside."""
    d = int(delay * SR)
    n = len(x)
    buf = [0.0] * n
    for _ in range(2 if wrap else 1):
        for i in range(n):
            j = i - d
            past = buf[j % n] if (wrap or j >= 0) else 0.0
            buf[i] = x[i] + past * feedback
    return [x[i] * (1 - mix) + buf[i] * mix for i in range(n)]


def room(x, wrap=False):
    """A few echoes of unequal length: a small wooden room, or open country when stretched."""
    out = list(x)
    for delay, gain in ((0.0297, 0.33), (0.0371, 0.27), (0.0411, 0.22), (0.0437, 0.18)):
        d = int(delay * SR)
        n = len(x)
        buf = [0.0] * n
        for _ in range(2 if wrap else 1):
            for i in range(n):
                j = i - d
                past = buf[j % n] if (wrap or j >= 0) else 0.0
                buf[i] = x[i] + past * 0.62
        for i in range(n):
            out[i] += buf[i] * gain
    return out


# ---------------------------------------------------------------------------- the saloon piano

NOTE = {"C": 0, "D": 2, "E": 4, "F": 5, "G": 7, "A": 9, "B": 11}


def midi(name):
    """'F#3', 'Bb2', 'C4' to a MIDI number."""
    semis = NOTE[name[0]]
    rest = name[1:]
    while rest and rest[0] in "#b":
        semis += 1 if rest[0] == "#" else -1
        rest = rest[1:]
    return 12 * (int(rest) + 1) + semis


def hz(m):
    return 440.0 * 2 ** ((m - 69) / 12)


def piano_note(m, seconds, vel, rnd):
    """An upright that has stood in a saloon for years: two strings a little apart, a short
    bright ring, a knock from the hammer."""
    f = hz(m)
    n = int(seconds * SR)
    out = [0.0] * n
    ring = 0.9 * (0.45 + 55.0 / f) + 0.25              # low strings ring longer
    cents = 7 + rnd.random() * 5
    for k, det in enumerate((-cents, cents)):
        ff = f * 2 ** (det / 1200)
        for h, amp in ((1, 1.0), (2, 0.55), (3, 0.33), (4, 0.20), (5, 0.11), (6, 0.06)):
            fh = ff * h * math.sqrt(1 + 0.00035 * h * h)   # stiff strings run sharp
            if fh > 7000:
                break
            add(out, partial(n, fh, vel * amp * 0.5, ring / (1 + 0.35 * (h - 1)), rnd.random() * TAU))
    knock = biquad(noise(int(0.012 * SR), rnd), "bp", min(3800, f * 5), 1.2)
    add(out, env(knock, 0.0005, 0.010), 0, vel * 0.35)
    return env(out, 0.003, min(0.06, seconds * 0.3))


# One original sixteen-bar tune in F, in cut time: bass note, chord, bass note, chord in the left
# hand, a syncopated line in the right. (chord, left-hand bass notes, right-hand line); the
# right hand is (eighth it starts on, length in eighths, note).
CHORDS = {
    "F": ("F3", "A3", "C4"), "Bb": ("F3", "Bb3", "D4"), "C7": ("E3", "Bb3", "C4"), "F7": ("Eb3", "A3", "C4"),
    "Bbm": ("F3", "Bb3", "Db4"), "G7": ("F3", "B3", "D4"), "Dm": ("F3", "A3", "D4"),
}
TUNE = [
    ("F", ("F2", "C2"), [(0, 1, "C5"), (1, 2, "A4"), (3, 1, "C5"), (4, 2, "F5"), (6, 1, "D5"), (7, 1, "C5")]),
    ("F", ("F2", "C2"), [(0, 1, "A4"), (1, 2, "C5"), (3, 1, "A4"), (4, 3, "F4"), (7, 1, "G4")]),
    ("Bb", ("Bb1", "F2"), [(0, 1, "Bb4"), (1, 2, "D5"), (3, 1, "F5"), (4, 2, "G5"), (6, 1, "F5"), (7, 1, "D5")]),
    ("F", ("F2", "C2"), [(0, 3, "C5"), (3, 1, "A4"), (4, 2, "C5"), (6, 2, "F5")]),
    ("C7", ("C2", "G2"), [(0, 1, "E5"), (1, 2, "G5"), (3, 1, "E5"), (4, 2, "Bb4"), (6, 1, "C5"), (7, 1, "D5")]),
    ("C7", ("C2", "E2"), [(0, 1, "E5"), (1, 2, "C5"), (3, 1, "Bb4"), (4, 3, "G4"), (7, 1, "Bb4")]),
    ("F", ("F2", "C2"), [(0, 1, "A4"), (1, 1, "C5"), (2, 1, "F5"), (3, 2, "A5"), (5, 1, "G5"), (6, 2, "F5")]),
    ("F", ("F2", "A2"), [(0, 3, "C5"), (3, 1, "D5"), (4, 1, "C5"), (5, 1, "A4"), (6, 2, "F4")]),
    ("F", ("F2", "C2"), [(0, 1, "C5"), (1, 2, "A4"), (3, 1, "C5"), (4, 2, "F5"), (6, 1, "G5"), (7, 1, "A5")]),
    ("F7", ("F2", "Eb2"), [(0, 1, "A5"), (1, 2, "F5"), (3, 1, "Eb5"), (4, 3, "C5"), (7, 1, "Eb5")]),
    ("Bb", ("Bb1", "D2"), [(0, 1, "D5"), (1, 2, "F5"), (3, 1, "Bb5"), (4, 2, "G5"), (6, 2, "F5")]),
    ("Bbm", ("Bb1", "Db2"), [(0, 1, "Db5"), (1, 2, "F5"), (3, 1, "Bb5"), (4, 2, "G5"), (6, 2, "F5")]),
    ("F", ("C2", "F2"), [(0, 1, "A4"), (1, 2, "C5"), (3, 1, "F5"), (4, 1, "A5"), (5, 1, "F5"), (6, 1, "C5"), (7, 1, "A4")]),
    ("G7", ("G2", "D2"), [(0, 1, "B4"), (1, 2, "D5"), (3, 1, "F5"), (4, 3, "G5"), (7, 1, "F5")]),
    ("C7", ("C2", "G2"), [(0, 1, "E5"), (1, 1, "G5"), (2, 1, "Bb5"), (3, 2, "G5"), (5, 1, "E5"), (6, 1, "D5"), (7, 1, "E5")]),
    ("F", ("F2", "C2"), [(0, 3, "F5"), (3, 1, "C5"), (4, 2, "A4"), (6, 2, "F4")]),
]
EIGHTH = 60.0 / 196          # cut time: 98 half-notes a minute


def piano_bar(job):
    """Every note that starts in one bar, as (offset in samples, samples)."""
    index, (chord, bass, line) = job
    rnd = random.Random(900 + index)
    notes = []
    for beat in range(4):
        t = beat * 2 * EIGHTH + rnd.uniform(-0.004, 0.004)
        if beat % 2 == 0:
            m = midi(bass[beat // 2])
            notes.append((t, piano_note(m, 0.55, 0.62, rnd)))
            notes.append((t, piano_note(m - 12, 0.55, 0.30, rnd)))
        else:
            for name in CHORDS[chord]:
                notes.append((t + rnd.uniform(0, 0.006), piano_note(midi(name), 0.30, 0.34, rnd)))
    for start, length, name in line:
        swing = 0.018 if start % 2 else 0.0          # the off-beats drag a hair
        t = start * EIGHTH + swing + rnd.uniform(-0.003, 0.003)
        vel = 0.70 if start % 4 == 0 else 0.58
        notes.append((t, piano_note(midi(name), length * EIGHTH + 0.22, vel, rnd)))
        if length >= 2 and start % 2 == 1:           # an octave under the held notes, for body
            notes.append((t, piano_note(midi(name) - 12, length * EIGHTH + 0.15, vel * 0.45, rnd)))
    return index, [(int(t * SR), s) for t, s in notes]


def piano():
    bar = 8 * EIGHTH
    total = int(len(TUNE) * bar * SR)
    out = [0.0] * total
    with Pool() as pool:
        for index, notes in pool.map(piano_bar, list(enumerate(TUNE)), chunksize=1):
            base = int(index * bar * SR)
            for at, s in notes:
                add(out, s, (base + at) % total, 1.0, wrap=True)
    out = biquad(out, "hp", 70, 0.7, wrap=True)
    out = biquad(out, "lp", 4200, 0.7, wrap=True)    # heard through a wall and a pair of swing doors
    out = room(out, wrap=True)
    return normalise(soft(scale(out, 0.9 / peak(out)), 1.3), 0.8)


# ---------------------------------------------------------------------------- the railroad

def chuff_one(rnd, strength, seconds=0.26):
    n = int(seconds * SR)
    x = noise(n, rnd)
    body = biquad(x, "bp", 520, 0.9)
    hiss = biquad(x, "bp", 1900, 0.8)
    out = []
    for i in range(n):
        t = i / SR
        a = min(1.0, t / 0.006) * math.exp(-t / 0.075)
        out.append((body[i] * 1.0 + hiss[i] * 0.45) * a * strength)
    thump = partial(n, 68, 0.9 * strength, 0.045)
    add(out, thump)
    return out


def chuff():
    """Four beats of exhaust to a turn of the wheels, the first the hardest. Played faster as
    the engine works harder (the game changes the speed)."""
    rnd = random.Random(31)
    beat = 0.30
    out = [0.0] * int(4 * beat * SR)
    for k, strength in enumerate((1.0, 0.72, 0.84, 0.68)):
        add(out, chuff_one(rnd, strength), int(k * beat * SR), 1.0, wrap=True)
    rumble = biquad(noise(len(out), rnd), "lp", 110, 0.8, wrap=True)
    add(out, rumble, 0, 0.5)
    return normalise(soft(scale(out, 1.4 / peak(out)), 1.0), 0.85)


def steam_idle():
    """An engine standing: steam sighing from the cylinder cocks and the air pump's double knock."""
    rnd = random.Random(32)
    seconds = 3.2
    n = int(seconds * SR)
    hiss = biquad(noise(n, rnd), "bp", 3200, 0.6, wrap=True)
    low = biquad(noise(n, rnd), "lp", 260, 0.7, wrap=True)
    out = []
    for i in range(n):
        t = i / SR
        breath = 0.55 + 0.45 * math.sin(TAU * t / seconds) ** 2
        out.append(hiss[i] * 0.30 * breath + low[i] * 0.55)
    for t0 in (0.35, 0.62, 1.95, 2.22):
        k = env(biquad(noise(int(0.09 * SR), rnd), "bp", 240, 2.0), 0.002, 0.07)
        add(out, k, int(t0 * SR), 2.2, wrap=True)
        add(out, partial(int(0.09 * SR), 95, 0.5, 0.03), int(t0 * SR), 1.0, wrap=True)
    return normalise(out, 0.6)


def whistle_tone(seconds, rnd, chime=(1.0, 1.26, 1.498), base=392.0):
    """A chime whistle: three pipes on one valve. Each speaks a little flat and comes up to its
    note as the steam reaches it, and is half breath."""
    n = int(seconds * SR)
    out = [0.0] * n
    for k, ratio in enumerate(chime):
        f = base * ratio * (1 + rnd.uniform(-0.004, 0.004))
        lag = 0.05 + 0.03 * k
        bend = lambda t, lag=lag: 1 - 0.055 * math.exp(-t / lag) + 0.003 * math.sin(TAU * 5.3 * t)
        tone = partial(n, f, 0.55, None, rnd.random() * TAU, bend)
        add(out, tone)
        add(out, partial(n, f * 2, 0.16, None, rnd.random() * TAU, bend))
        add(out, partial(n, f * 3, 0.07, None, rnd.random() * TAU, bend))
        breath = biquad(noise(n, rnd), "bp", f * 1.01, 14)
        add(out, breath, 0, 2.2)
    air = biquad(noise(n, rnd), "bp", 2600, 0.5)
    add(out, air, 0, 0.10)
    return env(out, 0.09, 0.22, 1.5)


def whistle(pattern, seed):
    """pattern: seconds of each blast; 0.16 s between them. Heard across open country."""
    rnd = random.Random(seed)
    total = sum(pattern) + 0.16 * (len(pattern) - 1) + 1.2
    out = [0.0] * int(total * SR)
    t = 0.0
    for seconds in pattern:
        add(out, whistle_tone(seconds, rnd), int(t * SR))
        t += seconds + 0.16
    out = echo(out, 0.31, 0.38, 0.22)
    out = biquad(out, "lp", 5200, 0.7)
    return env(normalise(out, 0.85), 0.0, 0.4)


def telegraph():
    """A sounder rattling out GOLD in Morse, and a pause."""
    rnd = random.Random(40)
    dot = 0.075
    code = {"G": "--.", "O": "---", "L": ".-..", "D": "-.."}
    events, t = [], 0.3
    for letter in "GOLD":
        for mark in code[letter]:
            length = dot if mark == "." else 3 * dot
            events.append((t, t + length))
            t += length + dot
        t += 2 * dot
    out = [0.0] * int((t + 1.4) * SR)
    for down, up in events:
        click = env(biquad(noise(int(0.02 * SR), rnd), "bp", 2300, 3.0), 0.0005, 0.016)
        add(out, click, int(down * SR), 3.0)
        add(out, partial(int(0.03 * SR), 1750, 0.5, 0.006), int(down * SR))
        clack = env(biquad(noise(int(0.02 * SR), rnd), "bp", 1300, 3.0), 0.0005, 0.016)
        add(out, clack, int(up * SR), 2.2)
        add(out, partial(int(0.03 * SR), 980, 0.4, 0.007), int(up * SR))
    return normalise(room(out, wrap=True), 0.6)


# ---------------------------------------------------------------------------- the town

def bell():
    """One stroke of a church bell: the partials a cast bell has, each dying at its own pace."""
    rnd = random.Random(50)
    n = int(5.0 * SR)
    f = 311.0
    out = [0.0] * n
    for ratio, amp, decay in ((0.5, 0.55, 3.2), (1.0, 1.0, 2.2), (1.19, 0.75, 1.5), (1.5, 0.35, 1.1), (2.0, 0.85, 1.0),
                              (2.51, 0.30, 0.6), (3.01, 0.28, 0.45), (4.07, 0.20, 0.3), (5.43, 0.12, 0.2)):
        add(out, partial(n, f * ratio * (1 + rnd.uniform(-0.002, 0.002)), amp, decay, rnd.random() * TAU))
        add(out, partial(n, f * ratio * 1.004, amp * 0.5, decay * 0.9, rnd.random() * TAU))   # the bell's slow beat
    strike = env(biquad(noise(int(0.03 * SR), rnd), "bp", 2800, 1.0), 0.0005, 0.025)
    add(out, strike, 0, 2.0)
    out = echo(out, 0.23, 0.3, 0.15)
    return env(normalise(out, 0.8), 0.001, 1.2)


def anvil_hit(rnd, strength):
    n = int(0.5 * SR)
    out = [0.0] * n
    for f, amp, decay in ((2140, 1.0, 0.16), (3420, 0.7, 0.11), (4830, 0.5, 0.08), (6110, 0.3, 0.05), (870, 0.25, 0.04)):
        add(out, partial(n, f * (1 + rnd.uniform(-0.01, 0.01)), amp * strength, decay, rnd.random() * TAU))
    tick = env(biquad(noise(int(0.01 * SR), rnd), "hp", 3000, 0.7), 0.0003, 0.008)
    add(out, tick, 0, 1.2 * strength)
    return out


def smithy():
    """A smith at the anvil: two light taps to settle the hammer, then the blow, over a breathing fire."""
    rnd = random.Random(60)
    seconds = 3.6
    n = int(seconds * SR)
    fire = biquad(noise(n, rnd), "lp", 420, 0.7, wrap=True)
    out = [fire[i] * (0.35 + 0.25 * math.sin(TAU * i / n) ** 2) for i in range(n)]
    for t, strength in ((0.20, 0.45), (0.42, 0.40), (0.78, 1.0), (1.55, 0.95), (2.05, 0.45), (2.27, 0.40), (2.62, 1.0), (3.15, 0.6)):
        add(out, anvil_hit(rnd, strength), int(t * SR), 1.0, wrap=True)
    return normalise(room(out, wrap=True), 0.75)


def sawmill():
    """A frame saw working up and down through a log, and the engine that drives it."""
    rnd = random.Random(61)
    stroke_s, strokes = 0.62, 4
    n = int(stroke_s * strokes * SR)
    rasp = biquad(noise(n, rnd), "bp", 2300, 0.9, wrap=True)
    grit = biquad(noise(n, rnd), "bp", 5200, 1.5, wrap=True)
    low = biquad(noise(n, rnd), "lp", 150, 0.8, wrap=True)
    out = []
    for i in range(n):
        ph = (i / SR / stroke_s) % 1.0
        if ph < 0.56:                                  # the cut
            a = math.sin(math.pi * ph / 0.56) ** 0.7
            teeth = 0.65 + 0.35 * math.sin(TAU * 46 * ph / 0.56)
            v = (rasp[i] * 1.0 + grit[i] * 0.5) * a * teeth
        else:                                          # the lift
            a = math.sin(math.pi * (ph - 0.56) / 0.44)
            v = rasp[i] * 0.28 * a
        out.append(v + low[i] * 0.9)
    return normalise(out, 0.7)


def logging():
    """An axe in standing timber: three strokes and a rest."""
    rnd = random.Random(62)
    n = int(3.4 * SR)
    out = [0.0] * n
    for t, strength in ((0.25, 1.0), (1.15, 0.9), (2.05, 1.0)):
        m = int(0.4 * SR)
        thock = [0.0] * m
        add(thock, partial(m, 190 + rnd.uniform(-15, 15), 1.0, 0.035))
        add(thock, partial(m, 410 + rnd.uniform(-30, 30), 0.5, 0.022))
        crack = env(biquad(noise(int(0.05 * SR), rnd), "hp", 1400, 0.7), 0.0005, 0.045)
        add(thock, crack, 0, 0.9)
        add(out, thock, int(t * SR), strength)
    out = echo(out, 0.19, 0.3, 0.25, wrap=True)        # the woods answer
    return normalise(out, 0.75)


# ---------------------------------------------------------------------------- the country

def crickets():
    """A summer night: a dozen crickets, each with its own pitch and its own pace, across the
    width of the country. The loop is as long as all their paces need to come round together."""
    rnd = random.Random(70)
    seconds = 12.0
    n = int(seconds * SR)
    left, right = [0.0] * n, [0.0] * n
    for k in range(12):
        f = rnd.uniform(3900, 5100)
        chirps = rnd.choice((18, 20, 21, 24, 25, 27))      # in the loop
        period = seconds / chirps
        pulses = rnd.choice((2, 3, 3, 4))
        loud = rnd.uniform(0.25, 1.0)
        pan = rnd.random()
        offset = rnd.random() * period
        m = int(0.011 * SR)
        pulse = env(partial(m, f, 1.0, None), 0.003, 0.004)
        for c in range(chirps):
            if rnd.random() < 0.12:                          # now and then one misses a beat
                continue
            for p in range(pulses):
                at = int((offset + c * period + p * 0.021) * SR)
                add(left, pulse, at, loud * (1 - pan), wrap=True)
                add(right, pulse, at, loud * pan, wrap=True)
    bed = biquad(noise(n, rnd), "bp", 6200, 1.2, wrap=True)
    add(left, bed, 0, 0.05)
    add(right, bed[n // 2:] + bed[:n // 2], 0, 0.05)
    g = 0.5 / max(peak(left), peak(right))
    return scale(left, g), scale(right, g)


def howl(rnd, seconds, f_low, f_top):
    n = int(seconds * SR)
    out = []
    ph = [0.0] * 5
    for i in range(n):
        t = i / n
        if t < 0.22:
            f = f_low + (f_top - f_low) * math.sin(math.pi / 2 * t / 0.22)      # up to the note
        elif t < 0.75:
            f = f_top * (1 - 0.03 * (t - 0.22))
        else:
            f = f_top * (1 - 0.016 - 0.30 * ((t - 0.75) / 0.25) ** 1.6)        # falling away
        f *= 1 + 0.012 * math.sin(TAU * 5.6 * i / SR)
        a = min(1.0, t / 0.08) * min(1.0, (1 - t) / 0.30)
        v = 0.0
        for h, amp in enumerate((1.0, 0.55, 0.28, 0.12, 0.05)):
            ph[h] += TAU * f * (h + 1) / SR
            v += amp * math.sin(ph[h])
        out.append(v * a)
    return out


def yip(rnd, f):
    n = int(0.11 * SR)
    out = []
    ph = 0.0
    for i in range(n):
        t = i / n
        ph += TAU * f * (1 + 0.45 * t) / SR
        out.append((math.sin(ph) + 0.4 * math.sin(2 * ph)) * math.sin(math.pi * t) ** 0.8)
    return out


def coyote(which):
    """A coyote a long way off. 0: one long howl. 1: three yips, then the howl, then another answers."""
    rnd = random.Random(80 + which)
    out = [0.0] * int(6.5 * SR)
    if which == 0:
        add(out, howl(rnd, 2.9, 420, 760), int(0.1 * SR))
    else:
        for k in range(3):
            add(out, yip(rnd, 640 + 60 * k), int((0.1 + 0.19 * k) * SR), 0.8)
        add(out, howl(rnd, 2.2, 520, 830), int(0.75 * SR))
        add(out, howl(rnd, 1.9, 380, 610), int(2.9 * SR), 0.45)
    out = biquad(out, "lp", 2400, 0.7)                 # the air takes the edge off it
    out = echo(out, 0.37, 0.45, 0.35)
    return env(normalise(out, 0.7), 0.0, 0.8)


def hawk():
    """A red-tailed hawk: one hoarse falling scream."""
    rnd = random.Random(90)
    n = int(1.25 * SR)
    rough = biquad(noise(n, rnd), "lp", 90, 0.7)
    g = 1.0 / peak(rough)
    out = []
    ph = 0.0
    for i in range(n):
        t = i / n
        f = 3300 - 1000 * t ** 0.8 - 300 * max(0.0, t - 0.8) / 0.2
        ph += TAU * f / SR
        a = min(1.0, t / 0.04) * min(1.0, (1 - t) / 0.35) ** 0.8
        rasp = 0.55 + 0.45 * rough[i] * g                 # hoarseness
        out.append((math.sin(ph) + 0.5 * math.sin(2 * ph + 0.4) + 0.2 * math.sin(3 * ph)) * a * rasp)
    air = biquad(noise(n, rnd), "bp", 2800, 2.0)
    add(out, env(air, 0.04, 0.4), 0, 0.6)
    out = echo(out, 0.21, 0.3, 0.2)
    return normalise(out, 0.7)


def hoof(seed):
    rnd = random.Random(seed)
    n = int(0.16 * SR)
    out = [0.0] * n
    add(out, partial(n, 82 + rnd.uniform(-12, 12), 1.0, 0.03))
    dirt = env(biquad(noise(n, rnd), "lp", 600 + rnd.uniform(-100, 100), 0.7), 0.001, 0.12)
    add(out, dirt, 0, 1.4)
    return env(normalise(out, 0.6), 0.001, 0.05)


def grunt(seed):
    """A buffalo's grunt: a slow pulse low in the chest, through a long throat."""
    rnd = random.Random(seed)
    seconds = rnd.uniform(0.5, 0.75)
    n = int(seconds * SR)
    f0 = rnd.uniform(52, 64)
    out = []
    ph = 0.0
    for i in range(n):
        t = i / n
        ph += f0 * (1 + 0.12 * math.sin(math.pi * t)) / SR
        saw = 2 * (ph % 1.0) - 1
        out.append(saw * math.sin(math.pi * t) ** 0.6 + (rnd.random() - 0.5) * 0.25)
    a = biquad(out, "bp", 210, 2.5)
    b = biquad(out, "bp", 480, 3.0)
    mixed = [a[i] * 1.0 + b[i] * 0.6 for i in range(n)]
    return env(normalise(mixed, 0.7), 0.03, 0.12)


def snort(seed):
    """A horse blowing through its nose: a flutter of breath."""
    rnd = random.Random(seed)
    seconds = rnd.uniform(0.55, 0.8)
    n = int(seconds * SR)
    x = biquad(noise(n, rnd), "bp", 900, 0.6)
    y = biquad(noise(n, rnd), "bp", 2600, 0.9)
    rate = rnd.uniform(24, 30)
    out = []
    for i in range(n):
        t = i / n
        flutter = 0.35 + 0.65 * (0.5 + 0.5 * math.sin(TAU * rate * (1 - 0.35 * t) * i / SR)) ** 2
        a = min(1.0, t / 0.05) * (1 - t) ** 1.3
        out.append((x[i] + 0.5 * y[i]) * flutter * a)
    return normalise(out, 0.6)


# ---------------------------------------------------------------------------- writing

SOUNDS = {
    "piano": piano,
    "chuff": chuff,
    "steam-idle": steam_idle,
    "whistle-1": lambda: whistle((1.5,), 33),
    "whistle-2": lambda: whistle((0.42, 0.42, 1.3), 34),
    "telegraph": telegraph,
    "bell": bell,
    "smithy": smithy,
    "sawmill": sawmill,
    "logging": logging,
    "crickets": crickets,
    "coyote-1": lambda: coyote(0),
    "coyote-2": lambda: coyote(1),
    "hawk": hawk,
    "hoof-1": lambda: hoof(101), "hoof-2": lambda: hoof(102), "hoof-3": lambda: hoof(103),
    "grunt-1": lambda: grunt(111), "grunt-2": lambda: grunt(112),
    "snort-1": lambda: snort(121), "snort-2": lambda: snort(122),
}


def write(name, data):
    os.makedirs(OUT, exist_ok=True)
    chans = data if isinstance(data, tuple) else (data,)
    n = len(chans[0])
    frames = array.array("h")
    for i in range(n):
        for ch in chans:
            frames.append(int(max(-1.0, min(1.0, ch[i])) * 32767))
    tmp = os.path.join(OUT, name + ".wav")
    with wave.open(tmp, "wb") as w:
        w.setnchannels(len(chans))
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(frames.tobytes())
    ogg = os.path.join(OUT, name + ".ogg")
    subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-i", tmp, "-map_metadata", "-1", "-fflags", "+bitexact",
                    "-c:a", "libvorbis", "-q:a", "4", ogg], check=True)
    os.remove(tmp)
    return ogg


def make(name):
    data = SOUNDS[name]()
    write(name, data)
    chans = data if isinstance(data, tuple) else (data,)
    n = len(chans[0])
    rms = math.sqrt(sum(v * v for v in chans[0]) / n)
    return f"{name}: {n / SR:.2f} s, peak {peak(chans[0]):.2f}, rms {rms:.3f}"


def main(names):
    for name in names or list(SOUNDS):
        print(make(name))


if __name__ == "__main__":
    main(sys.argv[1:])
