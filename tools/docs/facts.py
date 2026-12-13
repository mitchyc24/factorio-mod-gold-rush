"""Everything the documentation says about the mod, read from the mod itself.

Three sources, none of them written by hand for the docs:
  - the mod's own Lua tables (scripts/config.lua, scripts/townplans.lua, graphics/*.lua), run with
    luajit by tools/docs/dump.lua;
  - the prototypes as the game ends up with them, from a headless `factorio --dump-data`, so that
    values the mod inherits from the base game (the American's speed, a boxcar's 40 slots) are
    the real ones;
  - info.json, changelog.txt, the locale file and control.lua, read as text.
"""
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
HERE = os.path.dirname(os.path.abspath(__file__))


def fail(message):
    sys.exit("make_docs: " + message)


def lua_dump(what):
    luajit = shutil.which("luajit") or shutil.which("lua")
    if not luajit:
        fail("needs luajit (or lua) to read the mod's Lua tables: sudo dnf install luajit")
    run = subprocess.run([luajit, os.path.join("tools", "docs", "dump.lua"), what], cwd=ROOT, capture_output=True, text=True)
    if run.returncode != 0:
        fail(f"dump.lua {what} failed:\n{run.stderr.strip()}")
    return json.loads(run.stdout)


def factorio_dump():
    """The prototypes and their English names, from the game itself. Uses an isolated write
    directory, as tests/core/run.sh does, so the real ~/.factorio is never touched."""
    factorio = os.environ.get("FACTORIO", os.path.expanduser("~/.local/share/Steam/steamapps/common/Factorio"))
    exe = os.path.join(factorio, "bin", "x64", "factorio")
    if not os.path.exists(exe):
        fail(f"Factorio not found at {factorio}; set FACTORIO=/path/to/Factorio")
    work = os.environ.get("WORK", os.path.join(tempfile.gettempdir(), "goldrush-docs"))
    shutil.rmtree(work, ignore_errors=True)
    os.makedirs(os.path.join(work, "config"))
    os.makedirs(os.path.join(work, "mods"))
    with open(os.path.join(work, "config", "config.ini"), "w") as f:
        f.write(f"[path]\nread-data={factorio}/data\nwrite-data={work}\n[other]\ncheck-updates=false\nenable-crash-log-uploading=false\n")
    mods = [{"name": n, "enabled": n in ("base", "GoldRush", "gr-docs")}
            for n in ("base", "space-age", "quality", "elevated-rails", "recycler", "GoldRush", "gr-docs")]
    with open(os.path.join(work, "mods", "mod-list.json"), "w") as f:
        json.dump({"mods": mods}, f)
    os.symlink(ROOT, os.path.join(work, "mods", "GoldRush"))
    os.symlink(os.path.join(HERE, "mods", "gr-docs"), os.path.join(work, "mods", "gr-docs"))
    base = [exe, "-c", os.path.join(work, "config", "config.ini"), "--mod-directory", os.path.join(work, "mods"), "--disable-audio"]
    # The third run starts a new game with the probe mod (tools/docs/mods/gr-docs), which logs
    # where the game really puts the towns and parcels.
    for flag in (["--dump-data"], ["--dump-prototype-locale"], ["--create", os.path.join(work, "probe.zip")]):
        flag, run = flag[0], subprocess.run(base + flag, capture_output=True, text=True)
        if run.returncode != 0:
            lines = [l for l in run.stdout.splitlines() if re.search(r"rror|ailed", l)]
            fail(f"factorio {flag} failed:\n" + "\n".join(lines[-12:] or run.stdout.splitlines()[-12:]))
    out = os.path.join(work, "script-output")
    raw = json.load(open(os.path.join(out, "data-raw-dump.json"), encoding="utf-8"))
    names = {}
    for kind in ("item", "entity", "recipe"):
        names[kind] = json.load(open(os.path.join(out, kind + "-locale.json"), encoding="utf-8"))
    placed = None
    for line in open(os.path.join(work, "factorio-current.log"), encoding="utf-8", errors="replace"):
        if "GRDOCS " in line:
            placed = json.loads(line.split("GRDOCS ", 1)[1])
    if not placed:
        fail("the probe mod logged no positions; see " + os.path.join(work, "factorio-current.log"))
    return raw, names, placed


def tidy(x):
    """Numbers as the docs print them: no binary dust such as 0.22000000000000003."""
    if isinstance(x, float):
        r = float(f"{x:.10g}")
        return int(r) if r == int(r) and abs(r) < 1e15 else r
    if isinstance(x, dict):
        return {k: tidy(v) for k, v in x.items()}
    if isinstance(x, list):
        return [tidy(v) for v in x]
    return x


def watts(text):
    m = re.fullmatch(r"([\d.]+)\s*([kMG]?)(W|J)", text)
    return float(m.group(1)) * {"": 1, "k": 1e3, "M": 1e6, "G": 1e9}[m.group(2)]


def read_changelog():
    entries, cur, section = [], None, None
    for line in open(os.path.join(ROOT, "changelog.txt"), encoding="utf-8"):
        line = line.rstrip("\n")
        if set(line) == {"-"}:
            cur = {"version": None, "date": None, "sections": []}
            entries.append(cur)
        elif line.startswith("Version: "):
            cur["version"] = line[9:].strip()
        elif line.startswith("Date: "):
            cur["date"] = line[6:].strip()
        elif re.fullmatch(r"  \S.*:", line):
            section = {"title": line.strip()[:-1], "items": []}
            cur["sections"].append(section)
        elif line.startswith("    - "):
            section["items"].append(line[6:])
        elif line.startswith("      ") and section and section["items"]:
            section["items"][-1] += " " + line.strip()
    return entries


def changelog_problems():
    """The game is strict about changelog.txt; a slip makes it ignore the whole file."""
    bad = []
    lines = open(os.path.join(ROOT, "changelog.txt"), encoding="utf-8").read().split("\n")
    for n, line in enumerate(lines, 1):
        if not line:
            continue
        ok = (line == "-" * 99 or re.fullmatch(r"Version: \d+\.\d+\.\d+", line) or re.fullmatch(r"Date: \d{4}-\d{2}-\d{2}", line)
              or re.fullmatch(r"  [A-Z][A-Za-z ]*:", line) or re.fullmatch(r"    - \S.*", line) or re.fullmatch(r"      \S.*", line))
        if not ok:
            bad.append(f"changelog.txt:{n}: not in the game's changelog format: {line[:60]!r}")
        if line != line.rstrip():
            bad.append(f"changelog.txt:{n}: trailing space")
    return bad


def read_locale():
    out, section = {}, ""
    for line in open(os.path.join(ROOT, "locale", "en", "goldrush.cfg"), encoding="utf-8"):
        line = line.rstrip("\n")
        if line.startswith("[") and line.endswith("]"):
            section = line[1:-1]
        elif "=" in line and not line.startswith(";"):
            k, v = line.split("=", 1)
            out[f"{section}.{k}"] = v
    return out


def read_remote():
    """The remote interface other mods (and the tests) can call, from control.lua."""
    text = open(os.path.join(ROOT, "control.lua"), encoding="utf-8").read()
    start = text.index('remote.add_interface("GoldRush"')
    out, group, note = [], "Money, towns and trading", []
    for line in text[start:].split("\n")[1:]:
        if line.startswith("})"):
            break
        m = re.match(r"  -- (.*)", line)
        if m:
            words = m.group(1)
            # A short comment with no full stop heads a group of functions; a sentence describes the next one.
            if not words.endswith("."):
                group = words
            else:
                note.append(words)
            continue
        m = re.match(r"  ([a-z_]+) = function\(([^)]*)\)(.*)", line)
        if m:
            tail = re.search(r"--\s*(.*)$", m.group(3))
            out.append({"name": m.group(1), "args": m.group(2), "group": group,
                        "note": " ".join(note + ([tail.group(1)] if tail else []))})
            note = []
    commands = [{"name": m.group(1), "note": m.group(2)} for m in re.finditer(r"-- /([a-z-]+)[^:\n]*: ([^\n]+)\ncommands\.add_command", text)]
    usage = {m.group(1): m.group(0)[3:].split(":")[0] for m in re.finditer(r"-- /([a-z-]+)[^:\n]*:", text)}
    for c in commands:
        c["usage"] = usage.get(c["name"], "/" + c["name"])
    return out, commands


SOURCE_FOLDERS = [("", (".lua",)), ("scripts", (".lua",)), ("art", (".py",)), ("tools", (".py",)), ("tools/docs", (".py", ".lua")),
                  ("tests/core", (".sh",)), ("tests/tools", (".py",)), ("tests/core/mods/gr-test", (".lua",))]


def summary_of(path):
    """What a source file says it is for: the comment or docstring it opens with."""
    text = open(path, encoding="utf-8").read()
    if path.endswith(".py"):
        m = re.search(r'"""(.*?)"""', text, re.S)
        summary = m.group(1).strip().split("\n\n")[0] if m else ""
    else:
        got = []
        for line in text.split("\n"):
            if line.startswith("#!"):
                continue
            m = re.match(r"(?:--|#) ?(.*)", line)
            if not m or not m.group(1).strip():
                break
            got.append(m.group(1).strip())
        summary = " ".join(got)
    summary = re.sub(r"\s+", " ", summary)
    if len(summary) > 260:
        cut = summary[:260]
        summary = cut[:cut.rfind(". ") + 1] if ". " in cut else cut.rsplit(" ", 1)[0] + " …"
    return summary


def read_sources():
    """Each source file with what it says it is for."""
    out = []
    for folder, exts in SOURCE_FOLDERS:
        base = os.path.join(ROOT, folder)
        for name in sorted(os.listdir(base)):
            if name.endswith(exts):
                out.append({"file": os.path.join(folder, name) if folder else name, "summary": summary_of(os.path.join(base, name))})
    return out


def gather():
    info = json.load(open(os.path.join(ROOT, "info.json"), encoding="utf-8"))
    C = lua_dump("config")
    plans = lua_dump("plans")
    graphics = lua_dump("graphics")
    raw, names, placed = factorio_dump()
    # config.lua gives latitude and longitude; the game moves a town or parcel that would stand
    # in water or too near another. `tile` is where the game put it, `plotted` where the map says.
    for kind in ("towns", "parcels"):
        for x in C[kind.upper()]:
            x["plotted"] = x["tile"]
            x["tile"] = {"x": placed[kind][x["id"]]["x"], "y": placed[kind][x["id"]]["y"]}
            x["moved"] = ((x["tile"]["x"] - x["plotted"]["x"]) ** 2 + (x["tile"]["y"] - x["plotted"]["y"]) ** 2) ** 0.5

    def item_name(key):
        return names["item"]["names"].get(key) or names["entity"]["names"].get(key) or key

    def proto(group, key, fields):
        e = raw[group][key]
        return {f: e.get(f) for f in fields}

    kinds = C["KINDS"]
    towns = C["TOWNS"]

    # Which kinds of town, and which towns, sell or want each good.
    def sellers(item):
        ks = [k for k, v in kinds.items() if item in v["goods"] and v["goods"][item][1] > 0]
        return sorted(ks, key=lambda k: kinds[k]["label"])

    def buyers(item):
        ks = [k for k, v in kinds.items() if item in v["goods"] and v["goods"][item][1] < 0]
        return sorted(ks, key=lambda k: kinds[k]["label"])

    goods = []
    stack = {}
    for group in ("item", "item-with-entity-data", "capsule", "rail-planner", "tool"):
        for key, e in raw.get(group, {}).items():
            stack[key] = e.get("stack_size")
    for key in C["GOODS_ORDER"]:
        made = sum(t["goods"][key]["rate"] for t in towns if key in t["goods"] and t["goods"][key]["rate"] > 0)
        used = -sum(t["goods"][key]["rate"] for t in towns if key in t["goods"] and t["goods"][key]["rate"] < 0)
        base = C["GOODS"][key]
        goods.append({
            "key": key, "name": item_name(key), "price": base, "stack": stack.get(key),
            "floor": base * C["PRICE_FLOOR"], "ceiling": base * C["PRICE_CEILING"],
            "made_in": sellers(key), "used_in": buyers(key),
            "towns_making": [t["id"] for t in towns if key in t["goods"] and t["goods"][key]["rate"] > 0],
            "towns_using": [t["id"] for t in towns if key in t["goods"] and t["goods"][key]["rate"] < 0],
            "made_per_minute": made, "used_per_minute": used,
        })

    engines = []
    for key in ("gr-switcher", "locomotive", "gr-consolidation", "gr-mastodon"):
        e = raw["locomotive"][key]
        water = C["ENGINES"][key]
        art = "steam-locomotive" if key == "locomotive" else key[3:]
        engines.append({
            "key": key, "name": item_name(key), "art": art,
            "speed": e["max_speed"], "kmh": e["max_speed"] * 60 * 3.6, "power_kw": watts(e["max_power"]) / 1000,
            "weight": e["weight"], "braking": e["braking_force"], "health": e["max_health"],
            "effectivity": e["energy_source"]["effectivity"], "coal": 1 / e["energy_source"]["effectivity"],
            "tank": water["tank"], "thirst": water["thirst"], "range_km": water["tank"] / water["thirst"],
            "tender_km": C["WATER"]["per_tender"] / water["thirst"],
            "price": C["GOODS"][key], "sold_in": sellers(key), "paint": graphics["rolling"][art + "-paint"],
        })
    cars = []
    for key in ("cargo-wagon", "gr-ore-car", "gr-express-car", "gr-tender"):
        e = raw["cargo-wagon"][key]
        art = "boxcar" if key == "cargo-wagon" else key[3:]
        cars.append({
            "key": key, "name": item_name(key), "art": art, "slots": e["inventory_size"], "weight": e["weight"],
            "friction": e["friction_force"], "health": e["max_health"], "price": C["GOODS"][key],
            "sold_in": sellers(key), "paint": graphics["rolling"][art + "-paint"],
        })

    def recipe(key):
        r = raw["recipe"][key]
        return {"key": key, "name": names["recipe"]["names"].get(key, key), "seconds": r.get("energy_required", 0.5),
                "ingredients": [{"name": item_name(i["name"]), "key": i["name"], "amount": i["amount"]} for i in (r.get("ingredients") or [])],
                "results": [{"name": item_name(i["name"]), "key": i["name"], "amount": i["amount"]} for i in (r.get("results") or [])],
                "categories": r.get("categories") or [r.get("category", "crafting")]}

    recipes = [recipe(k) for k, r in raw["recipe"].items() if r.get("enabled", True) and not r.get("parameter") and not r.get("hidden")]
    recipes.sort(key=lambda r: r["key"])
    works = []
    coal_j = watts(raw["item"]["coal"]["fuel_value"])
    for group, key in (("furnace", "stone-furnace"), ("assembling-machine", "gr-logging-camp"), ("assembling-machine", "gr-sawmill"),
                       ("assembling-machine", "gr-smithy")):
        e = raw[group][key]
        fuel = e["energy_source"].get("fuel_categories") or ["chemical"]
        power = watts(e["energy_usage"])
        box = e["selection_box"]
        w = {"key": key, "name": item_name(key), "price": C["GOODS"][key], "power_kw": power / 1000, "fuel": fuel[0],
             "size": [round(box[1][0] - box[0][0]), round(box[1][1] - box[0][1])], "sold_in": sellers(key),
             "recipes": [r["key"] for r in recipes if set(r["categories"]) & set(e["crafting_categories"])]}
        if fuel[0] == "chemical":
            w["coal_per_minute"] = power * 60 / coal_j
        else:
            w["tool_minutes"] = watts(raw["item"]["gr-tools"]["fuel_value"]) / power / 60
        works.append(w)
    drill = raw["mining-drill"]["burner-mining-drill"]
    gold = raw["resource"]["gr-gold-ore"]["minable"]

    buildings = []
    for key, s in graphics["sprites"].items():
        if key.endswith(("-shadow", "-glow")) or key == "gold-ore":
            continue
        buildings.append({"key": key, "title": names["entity"]["names"].get("gr-" + key) or key.replace("-", " ").capitalize(),
                          "width": s["width"], "height": s["height"], "by": "art/make_art.py",
                          "used": sum(1 for p in plans.values() for b in p["buildings"] if b[0] == "gr-" + key)})
    for key, b in graphics["towns"].items():
        buildings.append({"key": key, "title": b["title"], "w": b["w"], "d": b["d"], "width": b["picture"]["width"],
                          "height": b["picture"]["height"], "by": "art/make_towns.py",
                          "used": sum(1 for p in plans.values() for x in p["buildings"] if x[0] == "gr-" + key)})
    for b in buildings:
        if b["key"] == "general-store":
            b["title"], b["used"] = "Trading post", len(towns)
    buildings.sort(key=lambda b: b["title"])

    for t in towns:
        t["size"] = t.get("size", 1)
        t["buildings"] = len(plans[t["id"]]["buildings"]) + 1          # and the trading post
        t["ground"] = plans[t["id"]].get("ground")
    parcels = C["PARCELS"]
    for p in parcels:
        p["resource"] = C["PARCEL_RESOURCE"].get(p["kind"], "trees")
        p["tax"] = p["price"] * C["DEED"]["tax_rate"]
        near = min(towns, key=lambda t: (t["tile"]["x"] - p["tile"]["x"]) ** 2 + (t["tile"]["y"] - p["tile"]["y"]) ** 2)
        p["near"] = near["id"]
        p["near_km"] = ((near["tile"]["x"] - p["tile"]["x"]) ** 2 + (near["tile"]["y"] - p["tile"]["y"]) ** 2) ** 0.5
        p["from_field_km"] = (p["tile"]["x"] ** 2 + p["tile"]["y"] ** 2) ** 0.5

    remote, commands = read_remote()
    locale = read_locale()
    by_kind = {}
    for p in parcels:
        by_kind[p["kind"]] = by_kind.get(p["kind"], 0) + 1
    dues = sorted(k["dues"] for k in kinds.values())
    counts = {
        "towns": len(towns), "bank_towns": sum(1 for t in towns if t.get("bank")), "kinds": len(kinds),
        "parcels": len(parcels), "ore_parcels": sum(n for k, n in by_kind.items() if k not in ("timber", "hub")),
        "timber_parcels": by_kind.get("timber", 0), "parcels_by_kind": by_kind,
        "goods": len(C["GOODS_ORDER"]), "engines": len(engines), "cars": 3,
        "town_buildings": len(graphics["towns"]), "buildings": len(buildings),
        "icons": len([f for f in os.listdir(os.path.join(ROOT, "graphics", "icons")) if f.endswith(".png")]),
        "pictures": sum(1 for _, _, names in os.walk(os.path.join(ROOT, "graphics", "entity")) for f in names if f.endswith(".png")),
        "locale_keys": len(locale), "messages": sum(1 for k in locale if k.startswith("gold-rush.")),
        "remote_functions": len(remote),
        "buildings_min": min(t["buildings"] for t in towns), "buildings_max": max(t["buildings"] for t in towns),
        "dues_min": dues[0], "dues_max": dues[-1],
    }
    sf = next(t for t in towns if t["id"] == "san-francisco")["tile"]
    ny = next(t for t in towns if t["id"] == "new-york")["tile"]
    sac = next(t for t in towns if t["id"] == "sacramento")
    counts["sf_ny_km"] = ((sf["x"] - ny["x"]) ** 2 + (sf["y"] - ny["y"]) ** 2) ** 0.5
    counts["sacramento_km"] = (sac["tile"]["x"] ** 2 + sac["tile"]["y"] ** 2) ** 0.5

    facts = {
        "info": info, "changelog": read_changelog(), "config": C, "kinds": kinds, "towns": towns, "parcels": parcels,
        "goods": goods, "engines": engines, "cars": cars, "works": works, "recipes": recipes, "buildings": buildings,
        "plans": plans, "graphics": graphics, "remote": remote, "commands": commands, "counts": counts,
        "smelting": {"ore": next(r for r in recipes if r["key"] == "gr-gold-bar")["ingredients"][0]["amount"],
                     "seconds": next(r for r in recipes if r["key"] == "gr-gold-bar")["seconds"]},
        "drill": {"mining_speed": drill["mining_speed"], "power_kw": watts(drill["energy_usage"]) / 1000,
                  "gold_mining_time": gold["mining_time"], "gold_per_minute": drill["mining_speed"] / gold["mining_time"] * 60},
        "names": {k: item_name(k) for k in sorted(set(C["GOODS_ORDER"]) | set(C["START_ITEMS"]) | {"gr-gold-ore", "gr-gold-bar", "stone", "water"})},
        "water_tower": raw["storage-tank"]["gr-water-tower"]["fluid_box"]["volume"],
        "conveyor": {"per_second": raw["transport-belt"]["transport-belt"]["speed"] * 480, "price": C["GOODS"]["transport-belt"],
                     "sold_in": sellers("transport-belt")},
        "depot_slots": raw["container"]["gr-depot"]["inventory_size"],
        "coal_mj": coal_j / 1e6, "sources": read_sources(),
    }
    return tidy(facts)
