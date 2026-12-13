#!/usr/bin/env python3
"""Checks the mod's locale keys. Appends PASS/FAIL lines to a results log.

1. Every "gold-rush.<key>" written out in the Lua sources exists in locale/en/goldrush.cfg.
2. Every key the window tests actually showed (the LOCALE line in the log, "key:params") exists,
   and its text asks for no more parameters than it was given.
3. Every entity, item, fluid, recipe and decorative the mod defines has a name in the locale file.
4. Every other language under locale/ has the same keys as English, with the same parameters.
Usage: check_locale.py <results.log>
"""
import glob, os, re, sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))


def read_cfg(path):
    out, section = {}, ""
    for line in open(path, encoding="utf-8"):
        line = line.rstrip("\n")
        if line.startswith("[") and line.endswith("]"):
            section = line[1:-1]
        elif "=" in line and not line.startswith(";"):
            k, v = line.split("=", 1)
            out[f"{section}.{k}"] = v
    return out


def main():
    log = sys.argv[1]
    cfg = read_cfg(os.path.join(ROOT, "locale", "en", "goldrush.cfg"))
    lines = []

    def check(name, ok, detail=""):
        lines.append(f"{'PASS' if ok else 'FAIL'} {name} {detail}".rstrip())

    sources = glob.glob(os.path.join(ROOT, "scripts", "*.lua")) + [os.path.join(ROOT, "control.lua")]
    written = set()
    for path in sources:
        if path.endswith("mapdata.lua"):
            continue
        for key in re.findall(r'"(gold-rush\.[a-z0-9-]+)"', open(path, encoding="utf-8").read()):
            written.add(key)
    missing = sorted(k for k in written if k not in cfg and not k.endswith("-"))
    check("locale: every message written in the code has its text", not missing, ", ".join(missing) or f"{len(written)} keys")

    shown = {}
    for line in open(log, encoding="utf-8"):
        if line.startswith("LOCALE "):
            for part in line.split()[1:]:
                key, n = part.rsplit(":", 1)
                shown[key] = int(n)
    bad = []
    for key, n in sorted(shown.items()):
        if "." not in key:
            continue
        if key.split(".")[0] in ("item-name", "entity-name", "fluid-name", "recipe-name") and not key.split(".", 1)[1].startswith("gr-"):
            continue   # base game names
        if key not in cfg:
            bad.append(key + " (no text)")
            continue
        asks = max([int(i) for i in re.findall(r"__(\d+)__", cfg[key])] or [0])
        if asks > n:
            bad.append(f"{key} (text uses __{asks}__, given {n})")
    check("locale: every message the windows showed has its text and parameters", bool(shown) and not bad,
          ", ".join(bad) or f"{len(shown)} keys")

    named = []
    for path in [os.path.join(ROOT, "data.lua")] + glob.glob(os.path.join(ROOT, "prototypes", "*.lua")):
        if not os.path.exists(path):
            continue
        for line in open(path, encoding="utf-8"):
            if "-category" in line or "item-subgroup" in line:
                continue   # these are never shown by name
            if re.search(r'type = "(sound|sprite|animation|collision-layer)"', line) or re.search(r'^local [A-Z_]+ = "gr-', line):
                continue   # nor are these
            # things made by a helper: prop("gr-saguaro", ...), ground(...), animal(...)
            for n in re.findall(r'^(?:prop|ground|animal)\("(gr-[a-z0-9-]+)"', line):
                named.append((None, n))
            kind = "item-name" if re.search(r'type = "(item|item-with-entity-data|capsule|tool)"', line) else None
            for n in re.findall(r'name = "(gr-[a-z0-9-]+)"', line):
                named.append((kind, n))
    names = {}
    for k in cfg:
        section, key = k.split(".", 1)
        if section in ("item-name", "entity-name", "fluid-name", "recipe-name", "controls", "decorative-name"):
            names.setdefault(key, set()).add(section)
    # an item must have an item name; anything else needs a name of some kind
    unnamed = sorted({n for kind, n in named if n not in names or (kind and kind not in names[n])})
    check("locale: everything the mod adds has a name", not unnamed, ", ".join(unnamed) or f"{len(set(named))} prototypes")

    # every other language: no text for a key English lacks, none left out, the same parameters
    marks = lambda v: sorted(set(re.findall(r"__[A-Za-z0-9_.-]+?__|\\n", v)))
    for path in sorted(glob.glob(os.path.join(ROOT, "locale", "*", "goldrush.cfg"))):
        lang = os.path.basename(os.path.dirname(path))
        if lang == "en":
            continue
        other = read_cfg(path)
        wrong = [k + " (not in English)" for k in other if k not in cfg]
        wrong += [k + " (no text)" for k in cfg if k not in other]
        wrong += [k + " (parameters differ)" for k in other if k in cfg and marks(other[k]) != marks(cfg[k])]
        check(f"locale: {lang} has every text English has, with the same parameters", not wrong,
              ", ".join(sorted(wrong)) or f"{len(other)} keys")

    with open(log, "a", encoding="utf-8") as f:
        f.write("\n".join(lines) + "\n")
    for line in lines:
        if line.startswith("FAIL"):
            print(line)


if __name__ == "__main__":
    main()
