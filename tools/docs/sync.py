"""Keeps the hand-written texts in step with the mod.

DESIGN.md, the pitch page, the mod portal text, the in-game guide and the art notes all quote
figures from the mod: how many towns, what an engine costs, the rate of interest. CLAIMS lists
those places. Each is a pattern with one group for every figure in it, and the value the mod
really has. check() finds the ones that no longer agree; with fix=True it writes the right
figure into the text, in the style the text already uses ($1,100, 50.00, 1.7).

When you write a new sentence that quotes a figure, add it here. When you reword one, the check
says the pattern is no longer found, so that it never goes quiet without anyone noticing.

This module also keeps the manifest (docs/data/manifest.json): the hash of every file the pages
were made from and of every file that was made, which is how `make_docs.py --check` knows the
pages are stale without making them again.
"""
import glob
import hashlib
import json
import os
import re

from facts import ROOT, changelog_problems, read_remote, read_sources


def claims(f):
    """[(file, pattern, [values])]. A space in a pattern matches any run of white space, so a
    sentence may wrap; '.*?' may run across lines."""
    C, c = f["config"], f["counts"]
    D, L, T, DM, W, G, S = C["DEED"], C["LOAN"], C["TOLL"], C["DEMURRAGE"], C["WATER"], C["GROWTH"], C["STATION"]
    eng = {e["key"]: e for e in f["engines"]}
    car = {x["key"]: x for x in f["cars"]}
    price = C["GOODS"]
    purses = [G["purse"][str(i)] for i in range(2, len(G["minutes"]) + 2)]
    coal_parcels = [p["price"] for p in f["parcels"] if p["kind"] == "coal"]
    boom_coal = f["kinds"]["boomtown"]["goods"]["coal"][1]
    tens = lambda v: round(v / 10) * 10
    hundreds = lambda v: round(v / 100) * 100
    num = r"([\d,.]*\d)"
    out = []

    def add(file, pattern, values):
        out.append((file, pattern.replace("#", num), values))

    # DESIGN.md -------------------------------------------------------------------------------
    d = "DESIGN.md"
    add(d, r"\*\*Towns\*\* — # real cities", [c["towns"]])
    add(d, r"Sacramento, # km west of the gold field", [round(c["sacramento_km"])])
    add(d, r"\*\*Parcels\*\* — # in all\. # are deposits", [c["parcels"], c["ore_parcels"]])
    add(d, r"# are stands of timber", [c["timber_parcels"]])
    add(d, r"holding a deed costs #% of its price every # minutes", [D["tax_rate"] * 100, D["tax_period"] / 3600])
    add(d, r"stands for more than # seconds on another company's track", [DM["grace"] / 60])
    add(d, r"pays that company \$# a second for each engine and car", [DM["rate"]])
    add(d, r"engine or car of its own company at # km/h or less couples on", [round(C["COUPLE"]["speed"] * 216)])
    add(d, r"Faster than # km/h the train strikes the car", [round(C["COUPLE"]["speed"] * 216)])
    add(d, r"Banks lend up to \$# plus #% of a company's land and property\. Interest is #% of what is owed every # minutes",
        [L["base_limit"], L["collateral"] * 100, L["rate"] * 100, L["period"] / 3600])
    add(d, r"Sacramento sells a little coal \(# a minute\), enough to start; a small coal parcel costs \$#", [boom_coal, min(coal_parcels)])
    add(d, r"it pays a purse \(\$#, \$#, \$#, \$# for levels", purses)
    add(d, r"inside the loop \(\$# to \$# by kind of town\)", [c["dues_min"], c["dues_max"]])
    add(d, r"A train that has not traded for # seconds is sent on", [S["idle"] / 60])
    add(d, r"takes effect when the typing stops \(# ticks\)", [C["EDIT_DELAY"]])
    add(d, r"train stops within # tiles it is a store", [C["DEPOT"]["reach"]])
    add(d, r"rise as it empties \(to at most # times\) and fall as it fills \(to no less than # times\)", [C["PRICE_CEILING"], C["PRICE_FLOOR"]])
    for key, label in (("gr-switcher", "Switcher 0-6-0"), ("locomotive", "American 4-4-0"), ("gr-consolidation", "Consolidation 2-8-0"),
                       ("gr-mastodon", "Mastodon 4-8-0")):
        e = eng[key]
        add(d, rf"\| {label} \| [^|]* \| # \| # kW \| # \| # \| # \| #× \| \$# \|",
            [e["speed"], e["power_kw"], e["weight"], e["tank"], e["thirst"], e["coal"], e["price"]])
    for key, label in (("cargo-wagon", "Boxcar"), ("gr-ore-car", "Ore car"), ("gr-express-car", "Express car")):
        add(d, rf"\| {label} \| # \| # \| \$# \|", [car[key]["slots"], car[key]["weight"], car[key]["price"]])
    for key, label in (("stone-furnace", "Stone furnace"), ("gr-logging-camp", r"Logging camp \(2×2\)"), ("gr-sawmill", r"Sawmill \(3×3\)"),
                       ("gr-smithy", r"Smithy \(3×3\)")):
        add(d, rf"\| {label} \| \$# \|", [price[key]])
    add(d, r"Each tender adds # to the train's tanks", [W["per_tender"]])
    add(d, r"every town sells them \(\$#\)\. Thrown at a standing engine, a barrel pours # into its tank", [price["gr-water-barrel"], W["barrel"]])
    add(d, r"and the # that fill the towns", [c["town_buildings"]])
    add(d, r"a #×# claim in the gold field", [2 * C["CLAIM_HALF"], 2 * C["CLAIM_HALF"]])
    add(d, r"with a #×# gold vein", [C["VEIN"]["w"], C["VEIN"]["h"]])
    add(d, r"every bank trades gold bars at a fixed \$# both ways", [C["GOLD_PEG"]])
    add(d, r"kept stocked to #% of target in everything it uses gains a level after #, #, # and # supplied minutes; each level adds #% to",
        [G["supplied"] * 100] + G["minutes"] + [G["per_level"] * 100])
    add(d, r"# items per order every # ticks", [C["DOCK_BATCH"], C["DOCK_INTERVAL"]])
    add(d, r"plus # per tender shared", [W["per_tender"]])
    add(d, r"Engines stopped within # tiles of a water tower", [W["tower_radius"]])
    add(d, r"Default \$# a tile, capped at \$#; a cut is immediate, a raise takes # minutes", [T["default"], T["cap"], T["notice"] / 3600])

    # The mod portal text -----------------------------------------------------------------------
    p = "tools/portal-description.md"
    add(p, r"# real towns; # ore parcels and # stands of timber", [c["towns"], c["ore_parcels"], c["timber_parcels"]])
    add(p, r"San Francisco to New York is about # tiles", [hundreds(c["sf_ny_km"])])
    add(p, r"Every bank trades gold bars at \$#", [C["GOLD_PEG"]])
    add(p, r"walk or ride to Sacramento, # km west", [round(c["sacramento_km"])])

    # The pitch page ------------------------------------------------------------------------------
    h = "pitch/index.html"
    add(h, r"So are the # towns, the # ore deposits and the # stands of timber", [c["towns"], c["ore_parcels"], c["timber_parcels"]])
    add(h, r"San Francisco to New York is about # tiles", [hundreds(c["sf_ny_km"])])
    add(h, r"the bank in Sacramento, # km west", [round(c["sacramento_km"])])
    for key, label in (("gr-switcher", "Switcher"), ("locomotive", "American"), ("gr-consolidation", "Consolidation"), ("gr-mastodon", "Mastodon")):
        e = eng[key]
        add(h, rf'<span class="name">{label}</span>.*?<td class="num"># km/h</td><td class="num"># kW</td><td class="num"># km</td><td class="num"><strong>\$#</strong>',
            [e["kmh"], e["power_kw"], tens(e["range_km"]), e["price"]])
    for key, label in (("cargo-wagon", "Boxcar"), ("gr-ore-car", "Ore car"), ("gr-express-car", "Express car")):
        add(h, rf'<span class="name">{label}</span>.*?<td class="num"># stacks</td><td class="num">#</td><td class="num"><strong>\$#</strong>',
            [car[key]["slots"], car[key]["weight"], car[key]["price"]])
    for key, label in (("gr-logging-camp", "Logging camp"), ("gr-sawmill", "Sawmill"), ("gr-smithy", "Smithy")):
        add(h, rf'<span class="name">{label}</span>.*?<td class="num"><strong>\$#</strong>', [price[key]])
    add(h, r"Each tender coupled behind adds # km of water", [W["per_tender"]])
    add(h, r"<td>Gold bar</td>.*?<strong>\$#</strong>", [C["GOLD_PEG"]])
    add(h, r"<td>Smelting</td>.*?# ore, # s</td>", [f["smelting"]["ore"], f["smelting"]["seconds"]])
    add(h, r"<td>Town prices</td>.*?#× to #×</td>", [C["PRICE_FLOOR"], C["PRICE_CEILING"]])
    add(h, r"<td>Spread</td>.*?#%</td>", [C["SPREAD"] * 100])
    add(h, r"<td>Land tax</td><td>On every deed you hold, each # minutes</td><td class=\"num\">#% of price", [D["tax_period"] / 3600, D["tax_rate"] * 100])
    add(h, r"<td>Bank loan</td><td>Credit limit, plus #% of your land and railroad property</td><td class=\"num\">\$# \+", [L["collateral"] * 100, L["base_limit"]])
    add(h, r"<td>Loan interest</td><td>On what you owe, each # minutes.*?<td class=\"num\">#%</td>", [L["period"] / 3600, L["rate"] * 100])
    add(h, r"<td>Toll</td>.*?\$# to \$#</td>", [T["default"], T["cap"]])
    add(h, r"<td>Station dues</td>.*?\$# to \$#</td>", [c["dues_min"], c["dues_max"]])
    add(h, r"<td>Demurrage</td>.*?after the first #\. .*?<td class=\"num\">\$#</td>", [DM["grace"] / 60, DM["rate"]])
    add(h, r"<td>Towing</td>.*?<td class=\"num\"># minutes</td>", [DM["tow"] / 3600])
    add(h, r"<td>Water barrel</td>.*?\$#, # km</td>", [price["gr-water-barrel"], W["barrel"]])
    add(h, r"<td>Store prices</td>.*?#× to #×</td>", [C["PRICE_FLOOR"], C["PRICE_CEILING"]])
    add(h, r"<td>Growth purse</td>.*?\$# to \$#</td>", [purses[0], purses[-1]])
    add(h, r"<td>Engine water</td>.*?A tender adds up to # km</td><td class=\"num\"># to # km</td>",
        [W["per_tender"], tens(min(e["range_km"] for e in f["engines"])), tens(max(e["range_km"] for e in f["engines"]))])

    # The game's own guide --------------------------------------------------------------------------
    g = "locale/en/goldrush.cfg"
    add(g, r"The boxcar holds # stacks\. The ore car holds # but", [car["cargo-wagon"]["slots"], car["gr-ore-car"]["slots"]])
    add(g, r"The express car holds # and is light", [car["gr-express-car"]["slots"]])

    add("art/README.md", r"It draws # more buildings", [c["town_buildings"]])
    add("changelog.txt", r"\A-+\nVersion: (\d+\.\d+\.\d+)", [f["info"]["version"]])
    return out


def as_number(text):
    try:
        return float(text.replace(",", ""))
    except ValueError:
        return None


def agrees(found, want):
    """A quoted figure agrees if it is the mod's value rounded to as many places as the text gives."""
    if isinstance(want, str):
        return found == want
    n = as_number(found)
    if n is None:
        return False
    places = len(found.split(".")[1]) if "." in found else 0
    return abs(n - round(float(want) + 1e-12, places)) < 1e-9


def written(want, like):
    """The mod's value, written the way the text wrote the old one."""
    if isinstance(want, str):
        return want
    places = len(like.split(".")[1]) if "." in like else 0
    want = float(want)
    while places < 4 and abs(round(want, places) - want) > 1e-9 and "." in like:
        places += 1
    if places == 0 and abs(round(want) - want) > 1e-9:
        places = len(f"{want:.4f}".rstrip("0").split(".")[1])
    text = f"{want:,.{places}f}" if ("," in like or want >= 10000) else f"{want:.{places}f}"
    return text


def check(f, fix=False):
    """Returns {"claims": [{file, text, ok}], "problems": [...], "fixed": n}."""
    texts, result, fixed = {}, [], 0
    for file, pattern, values in claims(f):
        path = os.path.join(ROOT, file)
        if file not in texts:
            texts[file] = open(path, encoding="utf-8").read()
        rx = re.compile(pattern.replace(" ", r"\s+"), re.S)
        m = rx.search(texts[file])
        if not m:
            shown = re.sub(r"\\(.)", r"\1", pattern.replace(r"([\d,.]*\d)", "#").replace(".*?", " … "))
            result.append({"file": file, "ok": False, "text": f'no longer says "{shown[:90]}". Reword the pattern in tools/docs/sync.py to match, or drop it.'})
            continue
        wrong = [(i, m.group(i + 1), v) for i, v in enumerate(values) if not agrees(m.group(i + 1), v)]
        line = texts[file].count("\n", 0, m.start(1)) + 1
        quote = re.sub(r"<[^>]+>", " ", m.group(0))
        quote = re.sub(r"\s+", " ", quote).strip().lstrip("- ")
        if len(quote) > 110:
            quote = quote[:70].rsplit(" ", 1)[0] + " … " + quote[-34:].split(" ", 1)[-1]
        if not wrong:
            result.append({"file": f"{file}:{line}", "ok": True, "text": quote})
            continue
        says = ", ".join(f"says {found}, the mod has {written(v, found)}" for _, found, v in wrong)
        if fix:
            text = texts[file]
            for i, found, v in reversed(wrong):
                a, b = m.span(i + 1)
                text = text[:a] + written(v, found) + text[b:]
            texts[file] = text
            with open(path, "w", encoding="utf-8") as out:
                out.write(text)
            fixed += len(wrong)
            result.append({"file": f"{file}:{line}", "ok": True, "text": f"{quote} (was stale: {says}; now corrected)"})
        else:
            result.append({"file": f"{file}:{line}", "ok": False, "text": f"{quote} — {says}"})
    return {"claims": result, "problems": changelog_problems(), "fixed": fixed}


# ---------------------------------------------------------------------------- the manifest

# What the pages are made from. A file listed under WHOLE makes the pages stale when anything
# in it changes. Of every other source file the pages use only the opening comment (and, of
# control.lua, the remote interface), so that is all that is compared: editing the body of
# scripts/gui.lua does not make the documentation stale.
WHOLE = ["info.json", "changelog.txt", "thumbnail.png", "data.lua", "data-final-fixes.lua", "scripts/config.lua", "scripts/townplans.lua",
         "scripts/mapdata.lua", "scripts/geo.lua", "scripts/world.lua", "scripts/station.lua", "locale/en/*.cfg", "graphics/*.lua",
         "graphics/icons/*.png", "graphics/entity/*.png", "tools/make_docs.py", "tools/docs/*.py", "tools/docs/*.lua",
         "tools/docs/static/*", "tools/docs/mods/gr-docs/*"]


def sha(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for block in iter(lambda: f.read(1 << 20), b""):
            h.update(block)
    return h.hexdigest()[:20]


def input_hashes():
    out = {}
    for pattern in WHOLE:
        for path in sorted(glob.glob(os.path.join(ROOT, pattern))):
            if os.path.isfile(path):
                out[os.path.relpath(path, ROOT)] = sha(path)
    for s in read_sources():
        if s["file"] not in out:
            out[s["file"] + " (opening comment)"] = hashlib.sha256(s["summary"].encode()).hexdigest()[:20]
    out["control.lua (remote interface)"] = hashlib.sha256(json.dumps(read_remote(), sort_keys=True).encode()).hexdigest()[:20]
    return out


def output_hashes(docs):
    """Every file under docs (or site). Dot-files are passed over: in site/ they belong to the web host."""
    out = {}
    for folder, dirs, names in os.walk(docs):
        dirs[:] = [d for d in dirs if not d.startswith(".")]
        for name in sorted(names):
            rel = os.path.relpath(os.path.join(folder, name), docs)
            if rel != os.path.join("data", "manifest.json") and not name.startswith("."):
                out[rel] = sha(os.path.join(folder, name))
    return dict(sorted(out.items()))


def stale(docs, site=None):
    """What has changed since the pages were made. An empty list means they are current."""
    path = os.path.join(docs, "data", "manifest.json")
    if not os.path.exists(path):
        return ["the documentation has never been made"]
    manifest = json.load(open(path, encoding="utf-8"))
    now = input_hashes()
    changed = sorted(k for k in set(now) | set(manifest["inputs"]) if now.get(k) != manifest["inputs"].get(k))
    out = []
    if changed:
        out.append(f"{len(changed)} file{'s' if len(changed) != 1 else ''} changed since the pages were made: " + ", ".join(changed[:8])
                   + (" …" if len(changed) > 8 else ""))
    made = output_hashes(docs)
    touched = sorted(k for k in set(made) | set(manifest["outputs"]) if made.get(k) != manifest["outputs"].get(k))
    if touched:
        out.append("edited by hand, missing or left over in docs/: " + ", ".join(touched[:8]) + (" …" if len(touched) > 8 else ""))
    if site:
        made, was = (output_hashes(site) if os.path.isdir(site) else {}), manifest.get("site", {})
        touched = sorted(k for k in set(made) | set(was) if made.get(k) != was.get(k))
        if touched:
            out.append("edited by hand, missing or left over in site/: " + ", ".join(touched[:8]) + (" …" if len(touched) > 8 else ""))
    return out
