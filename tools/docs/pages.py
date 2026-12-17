"""The documentation's pages. Every figure comes from the facts (tools/docs/facts.py); the only
things written here are headings and the sentences that join the figures up.

The pages are made twice. docs/ is the working copy for whoever is changing the mod: it says which
file every figure comes from and how to run the tools. site/ (Pages(..., public=True)) is the same
pages for players, to be put online as the mod's homepage: the overview becomes a front page, and
whatever only makes sense with the project folder to hand (the tests, the release steps, the list
of cross-checks) is left out."""
import html
import json
import os
import re

from facts import ROOT

NAV = [("index.html", "Overview"), ("map.html", "Map & land"), ("towns.html", "Towns"), ("market.html", "Market"),
       ("trains.html", "Trains"), ("industry.html", "Industry"), ("books.html", "The books"), ("art.html", "Art"),
       ("code.html", "Code"), ("changelog.html", "Changelog"), ("config-editor.html", "Tuning editor")]
ICONS = {"locomotive": "steam-locomotive", "cargo-wagon": "boxcar", "cliff-explosives": "dynamite", "gr-depot": "freight-depot",
         "gr-trading-post": "trading-post"}
PORTAL = "https://mods.factorio.com/mod/"
FONTS = "https://fonts.googleapis.com/css2?family=IBM+Plex+Mono:wght@400;600&family=IBM+Plex+Serif:ital,wght@0,400;0,600;1,400&family=Rye&display=swap"
PARCEL_HEX = {"gold": "#ffd228", "coal": "#191919", "iron": "#4682c8", "copper": "#e67832", "stone": "#b9a98c", "timber": "#226830",
              "hub": "#d8d8d8"}


def esc(s):
    return html.escape(str(s), quote=True)


def num(v, places=None):
    if v is None:
        return "—"
    if places is not None:
        return f"{v:,.{places}f}"
    if isinstance(v, int) or float(v).is_integer():
        return f"{int(v):,}"
    return f"{v:,.4g}" if abs(v) < 1000 else f"{v:,.0f}"


def money(v):
    if float(v).is_integer():
        return f"${int(v):,}"
    return f"${v:,.2f}"


def ticks(t):
    s = t / 60
    if s < 120:
        return f"{num(round(s, 2))} s"
    return f"{num(round(s / 60, 2))} min"


def table(head, rows, cls="", ident=None, row_attrs=None):
    """head: labels, a label ending in '#' is a column of figures. rows: lists of cells; a cell
    is HTML, or (HTML, sort value)."""
    numeric = [h.endswith("#") for h in head]
    out = [f'<div class="table-scroll"><table class="{cls}"' + (f' id="{ident}"' if ident else "") + "><thead><tr>"]
    for h, n in zip(head, numeric):
        out.append(f'<th{" class=num" if n else ""}>{esc(h.rstrip("#"))}</th>')
    out.append("</tr></thead><tbody>")
    for i, row in enumerate(rows):
        out.append("<tr" + (" " + row_attrs[i] if row_attrs else "") + ">")
        for j, (cell, n) in enumerate(zip(row, numeric)):
            sort = ""
            if isinstance(cell, tuple):
                cell, v = cell
                sort = f' data-v="{esc(v)}"'
            css = "num" if n else ("name" if j == 0 else "")
            out.append(f'<td{" class=" + css if css else ""}{sort}>{cell}</td>')
        out.append("</tr>")
    out.append("</tbody></table></div>")
    return "".join(out)


class Pages:
    def __init__(self, facts, images, status, public=False):
        self.f = facts
        self.img = images
        self.status = status
        self.public = public
        self.portal = PORTAL + facts["info"]["name"]
        self.home = (facts["info"].get("homepage") or "").rstrip("/")
        self.C = facts["config"]
        self.town = {t["id"]: t for t in facts["towns"]}

    # ---------------------------------------------------------------- pieces

    def name(self, key):
        return self.f["names"].get(key, key)

    def icon(self, key):
        art = ICONS.get(key, key[3:] if key.startswith("gr-") else key)
        rel = self.img.get("icon/" + art)
        return f'<img class="icon" src="{rel}" alt="" width="24" height="24">' if rel else ""

    def good(self, key):
        return self.icon(key) + esc(self.name(key))

    def kinds(self, keys):
        return ", ".join(esc(self.f["kinds"][k]["label"]) for k in keys) or "—"

    def source(self, text):
        """Where a page's figures come from. Players are not told: it is of use only with the files open."""
        return "" if self.public else f'<p class="source">{text}</p>'

    def file(self, rel):
        """A made file's name as the reader will find it: under docs/ in the project, at the top of the site."""
        return rel if self.public else "docs/" + rel

    def shell(self, slug, title, body, source, styles=(), scripts=(), describe=None):
        if self.public:
            return self.public_shell(slug, title, body, styles, scripts, describe)
        info = self.f["info"]
        nav = "".join(f'<a href="{href}"{" aria-current=page" if href == slug else ""}>{esc(label)}</a>' for href, label in NAV)
        return f"""<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>{esc(title)} · Gold Rush {esc(info["version"])}</title>
<link rel="stylesheet" href="docs.css">{"".join(f'<link rel="stylesheet" href="{x}">' for x in styles)}
<link rel="icon" href="img/icons/gold-bar.png">
</head>
<body>
<!-- Generated by tools/make_docs.py. Do not edit by hand: change the mod and run it again. -->
<header class="bar"><div class="bar-inner">
<a class="brand" href="index.html">Gold Rush<small>{esc(info["version"])}</small></a>
<nav aria-label="Pages">{nav}</nav>
</div></header>
<main>
{body}
</main>
<footer>Gold Rush {esc(info["version"])} · made by <code>python3 tools/make_docs.py</code> from {source} · do not edit these pages by hand</footer>
<script src="docs.js"></script>{"".join(f'<script src="{x}"></script>' for x in scripts)}
</body>
</html>
"""

    def public_shell(self, slug, title, body, styles, scripts, describe):
        info = self.f["info"]
        nav = "".join(f'<a href="{href}"{" aria-current=page" if href == slug else ""}>{esc(label)}</a>' for href, label in NAV)
        describe = describe or info["description"]
        full = f'{info["title"]}: a Wild West rail-and-trade mod for Factorio' if slug == "index.html" else f'{title} · {info["title"]}'
        there = ""
        if self.home:
            # Other sites need whole addresses to show a link with its picture.
            there = (f'\n<link rel="canonical" href="{esc(self.home)}/{"" if slug == "index.html" else slug}">'
                     f'\n<meta property="og:url" content="{esc(self.home)}/{"" if slug == "index.html" else slug}">'
                     f'\n<meta property="og:image" content="{esc(self.home)}/{self.img["map-labelled"]}">'
                     '\n<meta name="twitter:card" content="summary_large_image">')
        return f"""<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>{esc(full)}</title>
<meta name="description" content="{esc(describe)}">
<meta property="og:type" content="website">
<meta property="og:site_name" content="{esc(info["title"])}">
<meta property="og:title" content="{esc(full)}">
<meta property="og:description" content="{esc(describe)}">{there}
<link rel="preconnect" href="https://fonts.googleapis.com"><link rel="preconnect" href="https://fonts.gstatic.com" crossorigin>
<link rel="stylesheet" href="{FONTS}">
<link rel="stylesheet" href="docs.css">{"".join(f'<link rel="stylesheet" href="{x}">' for x in styles)}
<link rel="icon" href="img/icons/gold-bar.png">
</head>
<body class="public">
<header class="bar"><div class="bar-inner">
<a class="brand" href="index.html">{esc(info["title"])}<small>{esc(info["version"])}</small></a>
<nav aria-label="Pages">{nav}</nav>
<a class="get" href="{self.portal}">Get the mod</a>
</div></header>
<main>
{body}
</main>
<footer>{esc(info["title"])} {esc(info["version"])} for Factorio {esc(info["factorio_version"])} · by {esc(info["author"])} · MIT licence ·
<a href="{self.portal}">mod portal</a> · <a href="{self.portal}/discussion">questions and reports</a><br>
These pages are written by a script from the mod's own files, so the figures are the ones the game uses. Map data: Natural Earth (public domain).
A fan-made mod: not made or endorsed by Wube Software, the makers of Factorio.</footer>
<script src="docs.js"></script>{"".join(f'<script src="{x}"></script>' for x in scripts)}
</body>
</html>
"""

    # ---------------------------------------------------------------- pages

    def front(self):
        """The public overview: the mod's homepage. What it is, how to start, and the way into the
        other pages. The sentences follow the mod portal text; the figures come from the facts."""
        f, c, info, C = self.f, self.f["counts"], self.f["info"], self.C
        G, W = C["GROWTH"], C["WATER"]
        latest = f["changelog"][0]
        hundreds = lambda v: round(v / 100) * 100
        tens = lambda v: round(v / 10) * 10
        engines = {e["key"]: e for e in f["engines"]}
        street = ["general-store", "bank", "saloon", "land-office", "freight-depot", "cabin", "water-tower"]
        street = "".join(f'<img src="{self.img["building/" + b]}" alt="">' for b in street if "building/" + b in self.img)
        train = "".join(f'<img src="{self.img["rolling/" + v]}" alt="">' for v in ("boxcar", "ore-car", "tender", "steam-locomotive") if "rolling/" + v in self.img)
        tiles = [(c["towns"], "real towns"), (c["parcels"], f'parcels: {c["ore_parcels"]} ore, {c["timber_parcels"]} timber'),
                 (c["goods"], "goods traded"), (c["engines"], "classes of engine"), (c["cars"], "kinds of car, and the tender"),
                 (c["buildings"], "buildings drawn"), (hundreds(c["sf_ny_km"]), "tiles, San Francisco to New York")]
        features = [
            ("map.html", "North America, one tile to the kilometre",
             f'Real coastlines, lakes and rivers; {c["towns"]} real towns; {c["ore_parcels"]} ore parcels and {c["timber_parcels"]} stands of timber where history put them.'),
            ("towns.html", "Towns with moving prices",
             f'Each town makes some goods and uses others. Prices follow stock, treasuries are finite, and a town that is kept supplied grows and pays a purse of up to {money(G["purse"][str(len(G["minutes"]) + 1)])} to the companies that fed it.'),
            ("market.html", "Gold-backed money",
             f'Every bank trades gold bars at {money(C["GOLD_PEG"])}. Banks lend against your land and railroad. {c["goods"]} goods are bought and sold.'),
            ("trains.html", "Steam",
             f'Engines burn coal and drink water. There are {c["engines"]} classes of engine, a tender, water towers along the line, and water barrels for the engine that runs dry anyway. Three cars: boxcar, ore car, express car.'),
            ("map.html#parcels", "Land",
             "Parcels sold by deed, and by auction when there is a rival to bid against. No ground holds one ore alone, and nobody knows what a parcel holds until they have prospected it. Land tax, and open range where anyone may lay track."),
            ("industry.html", "A little industry",
             "Logging camps, sawmills and smithies on land you own turn timber and iron into lumber, tools and rails."),
            ("books.html", "Companies",
             "Anyone's train may run on anyone's track for a toll. Every town has a ready-made station. Freight depots are player stores with their own price lists. A ledger ranks every company by net worth."),
            ("books.html", "Fair play",
             "You compete with money, not sabotage: demurrage and towing for trains left in the way, deeds sold only at the price shown, no signals on someone else's line."),
            ("market.html", "Nothing is random",
             "No events, no bandits. If a price moved, a player moved it."),
        ]
        cards = [
            ("map.html", "Map & land", f'Where every town and parcel stands, the {c["parcels"]} deeds and what they cost.'),
            ("towns.html", "Towns", f'The {c["kinds"]} kinds of town, what each makes and wants, and all {c["towns"]} town plans.'),
            ("market.html", "Market", "Usual prices, how a price moves with stock, and what the country makes and uses."),
            ("trains.html", "Trains", "Engines, cars, water and coal."),
            ("industry.html", "Industry", "The start, digging and smelting, the works and their recipes."),
            ("books.html", "The books", "Every charge, rate and time limit in the rules."),
            ("art.html", "Art", "Every building, vehicle, animal and icon drawn for the mod."),
            ("code.html", "Code", "For modders: the files, the console command and the remote interface."),
            ("changelog.html", "Changelog", "What changed in each version."),
            ("config-editor.html", "Tuning editor", "Every number in the rules as a form. Change one and see what it does."),
        ]
        news = "".join(f"<h3>{esc(s['title'])}</h3><ul>" + "".join(f"<li>{esc(i)}</li>" for i in s["items"]) + "</ul>" for s in latest["sections"])
        pictures = [("img/map-labelled.png", "The map with every town and parcel named"), ("img/map.png", "The bare map"),
                    ("img/buildings-sheet.png", "Every building on one sheet"), ("img/rolling-sheet.png", "The engines and cars, side on"),
                    ("img/baron.png", "The baron: standing, running, swinging a pick"), ("img/wildlife.png", "Buffalo, wild horses and a hawk"),
                    ("img/scenery.png", "What grows on the range"), ("img/night.jpg", "A town after dark"), ("img/thumbnail.png", "The mod's thumbnail"),
                    ("data/facts.json", "Every figure in these pages, for other tools to read")]
        body = f"""
<section class="hero">
  <div class="hero-text">
    <p class="eyebrow">A mod for Factorio {esc(info["factorio_version"])} · beta · version {esc(info["version"])}</p>
    <h1>{esc(info["title"])}</h1>
    <p class="hero-lede">Factorio with the factory taken out and the trains left in. Start in Sacramento with a little cash and a horse and buggy, buy land and prospect it, buy a steam engine, lay track between real frontier towns, and trade at prices that move with supply and demand.</p>
    <p class="hero-go"><a class="button primary" href="{self.portal}">Get it on the mod portal</a> <a class="button" href="#start">How to start</a></p>
    <p class="hero-note">The base game is all it needs. For one player, or for rival railroad companies on the same map. No research, no electricity, no biters.</p>
  </div>
  <div class="street" aria-hidden="true">{street}</div>
  <div class="track" aria-hidden="true">{train}</div>
</section>
<ul class="tiles">{"".join(f"<li><b>{num(n)}</b><span>{esc(label)}</span></li>" for n, label in tiles)}</ul>

<h2>What it is</h2>
<p>There is no research, no electricity, no biters and almost no crafting. You start in Sacramento with a little cash, a horse and buggy and no land: borrow at the bank, buy or bid for a first parcel, prospect it, dig and smelt what it holds, and spend the money on rails and a steam engine. After that the money is in carrying the right thing to the right town before somebody else does.</p>
<p>It is made for multiplayer: every player runs their own railroad company on the same map. It also plays solo. Every building, engine, car and icon is drawn for the mod.</p>
<ul class="cards features">{"".join(f'<li><h3><a href="{h}">{esc(t)}</a></h3><p>{esc(d)}</p></li>' for h, t, d in features)}</ul>

<h2>The map</h2>
<p>San Francisco to New York is about {num(hundreds(c["sf_ny_km"]))} tiles of track that somebody has to lay. Small, cheap parcels of coal, iron, copper and timber lie near the gold field; the big ones are where history put them.</p>
<a class="plate" href="map.html"><img src="{self.img["map-labelled"]}" alt="Map of North America with the mod's {c["towns"]} towns and {c["parcels"]} parcels marked; each is listed on the map page" loading="lazy"></a>
<p class="note">Every town and parcel is listed on the <a href="map.html">map page</a>, and each town's plan is on the <a href="towns.html">towns page</a>.</p>

<h2 id="start">How to start</h2>
<ol class="steps">
<li>In Factorio, open <b>Mods</b>, choose <b>Install</b>, search for <b>{esc(info["title"])}</b> and install it; or download it from the <a href="{self.portal}">mod portal</a>. Then start a <b>new</b> game. The base game is all it needs, and it also loads alongside Space Age.</li>
<li>You are in Sacramento with {money(C["START"]["cash"])} and a horse and buggy. Open the trading post: borrow at the bank (up to {money(C["LOAN"]["base_limit"])} to begin with), buy a first parcel at the land office, and a drill, a furnace and coal at the store. Ride out, prospect your land, and bring back what you dig. Every bank pays {money(C["GOLD_PEG"])} for a gold bar.</li>
<li>Open the ledger (top left) and read "How to play". Then buy rails and a Switcher ({money(engines["gr-switcher"]["price"])}) and lay your first line.</li>
</ol>
<div class="banner"><b>Gold Rush is a total conversion.</b> It replaces the map, the recipes and the research. Start a new game for it, and switch it off before loading any other save.</div>

<h2>The whole of it, in figures</h2>
<p>The rest of these pages is the mod's reference: every town, price, engine, charge and picture, written out by a script from the mod's own files, so they can't fall behind the game.</p>
<ul class="cards">{"".join(f'<li><h3><a href="{h}">{esc(t)}</a></h3><p>{esc(d)}</p></li>' for h, t, d in cards)}</ul>

<h2>State of the beta</h2>
<p>The rules are covered by an automated test, but most of the game has been played by very few people. Expect rough edges, above all in how the windows look, and numbers that want tuning. Reports are welcome on the <a href="{self.portal}/discussion">discussion page</a>: what broke, what was confusing, what was too cheap or too dear. The <a href="config-editor.html">tuning editor</a> shows every number that could be argued about.</p>
<p>Not built yet: a telegraph for far-off prices, shared companies, and a western-looking inserter.</p>

<h2>How it is made</h2>
<p>Gold Rush is my design, and I want to be open about how it is built: the code, the scripts that draw every picture, the tests and these pages are written with Claude, an AI from Anthropic, working from that design. I decide what goes in, play it, and bring back what needs fixing. The <a href="changelog.html">changelog</a> lists every change in each version and says plainly when one breaks anything from an older version.</p>

<h2>Latest changes: {esc(latest["version"])} <small class="note">{esc(latest["date"] or "")}</small></h2>
{news}
<p><a href="changelog.html">All versions</a></p>

<h2>Pictures and figures to use</h2>
<p>For anyone writing about the mod or building on it. The mod and everything on these pages is under the MIT licence.</p>
{table(["File", "What it is"], [[f'<a href="{p}"><code>{p}</code></a>', esc(d)] for p, d in pictures])}
"""
        return self.shell("index.html", "Overview", body, "")

    def index(self):
        if self.public:
            return self.front()
        f, c, info = self.f, self.f["counts"], self.f["info"]
        tiles = [(c["towns"], "towns"), (c["parcels"], f'parcels: {c["ore_parcels"]} ore, {c["timber_parcels"]} timber'),
                 (c["goods"], "goods traded"), (c["engines"], "classes of engine"), (c["cars"], "kinds of car, and the tender"),
                 (c["buildings"], "buildings drawn"), (c["pictures"] + c["icons"], "sprite sheets and icons"),
                 (c["messages"], "messages and labels"), (c["remote_functions"], "remote interface functions")]
        cards = [
            ("map.html", "Map & land", f'Where every town and parcel stands, the {c["parcels"]} deeds and what they cost.'),
            ("towns.html", "Towns", f'The {c["kinds"]} kinds of town, what each makes and wants, and all {c["towns"]} town plans.'),
            ("market.html", "Market", "Base prices, how a price moves with stock, and what the country makes and uses."),
            ("trains.html", "Trains", "Engines, cars, water and coal."),
            ("industry.html", "Industry", "The start, digging and smelting, the works and their recipes."),
            ("books.html", "The books", "Every charge, rate and time limit in the rules."),
            ("art.html", "Art", "Every building, vehicle and icon, and the script that draws it."),
            ("code.html", "Code", "Source files, the remote interface, tests and release steps."),
            ("config-editor.html", "Tuning editor", "Change the numbers in scripts/config.lua and data.lua in a form, and see what they do."),
        ]
        st = self.status
        stale = [x for x in st["claims"] if not x["ok"]] + [{"file": "", "text": p} for p in st["problems"]]
        if stale:
            banner = f'<div class="banner"><b>{len(stale)} thing{"s" if len(stale) != 1 else ""} out of step</b> when these pages were made. See the list below.</div>'
        else:
            banner = f'<div class="banner ok"><b>Everything is in step.</b> {len(st["claims"])} figures quoted in the hand-written texts were checked against the mod, and all of them agree.</div>'
        checks = "".join(
            f'<li class="{"ok" if x["ok"] else "stale"}"><code>{esc(x["file"])}</code> {esc(x["text"])}</li>' for x in
            sorted(st["claims"], key=lambda x: (x["ok"], x["file"])))
        checks += "".join(f'<li class="stale">{esc(p)}</li>' for p in st["problems"])
        latest = f["changelog"][0]
        news = "".join(f"<h3>{esc(s['title'])}</h3><ul>" + "".join(f"<li>{esc(i)}</li>" for i in s["items"]) + "</ul>" for s in latest["sections"])
        exports = [("img/map-labelled.png", "The map with every town and parcel named"), ("img/map.png", "The bare map"),
                   ("img/buildings-sheet.png", "Every building on one sheet"), ("img/rolling-sheet.png", "The engines and cars, side on"),
                   ("img/baron.png", "The baron: standing, running, swinging a pick"), ("img/wildlife.png", "Buffalo, wild horses and a hawk"),
                   ("img/scenery.png", "What grows on the range"), ("img/track.png", "The track"), ("img/fittings.png", "Poles, lamp, drill, furnace, crate"),
                   ("img/conveyor.png", "The conveyor"), ("img/water.png", "Pipes and the wind pump"),
                   ("img/night.jpg", "A town after dark"), ("img/towns/", f'{c["towns"]} town plans, one picture each'),
                   ("img/buildings/", "Each building on its own"), ("img/rolling/", "Each engine and car, side on and turning"),
                   ("data/facts.json", "Every figure in these pages, for other tools to read")]
        body = f"""
<div style="display:flex;gap:22px;align-items:flex-start;flex-wrap:wrap">
  <img src="{self.img["thumbnail"]}" alt="The mod's thumbnail: a map of North America with a rail line across it" width="144" height="144" style="border-radius:6px;border:1px solid var(--rule)">
  <div style="flex:1;min-width:280px">
    <h1>{esc(info["title"])}</h1>
    <p class="lede">{esc(info["description"])}</p>
    <p class="note">Version {esc(info["version"])} ({esc(latest["date"] or "")}) · Factorio {esc(info["factorio_version"])} · by {esc(info["author"])} ·
      <a href="https://mods.factorio.com/mod/{esc(info["name"])}">mod portal</a></p>
  </div>
</div>
{banner}
<ul class="tiles">{"".join(f"<li><b>{num(n)}</b><span>{esc(label)}</span></li>" for n, label in tiles)}</ul>
<h2>What is in these pages</h2>
<p>These pages are written by a script from the mod's own files: the tuning numbers, the prototypes as the game loads them, the town plans, the sprites. Nothing in them is typed in by hand, so they can't fall behind the mod. Run <code>python3 tools/make_docs.py</code> after any change.</p>
<ul class="cards">{"".join(f'<li><h3><a href="{h}">{esc(t)}</a></h3><p>{esc(d)}</p></li>' for h, t, d in cards)}</ul>
<h2>Kept in step</h2>
<p>The design notes, the pitch page, the mod portal text and the in-game guide are written by hand and quote figures from the mod. Each figure listed here is looked up in the mod and compared every time the pages are made, and again by <code>python3 tools/make_docs.py --check</code>, which the test run and the packaging script both call.</p>
<ul class="checks">{checks}</ul>
<h2>Files to hand round</h2>
{table(["File", "What it is"], [[f'<a href="{p}"><code>docs/{p}</code></a>', esc(d)] for p, d in exports])}
<h2>Latest changes: {esc(latest["version"])}</h2>
{news}
<p><a href="changelog.html">All versions</a></p>
"""
        return self.shell("index.html", "Overview", body, "info.json, changelog.txt and everything below")

    def map(self):
        f, C, m = self.f, self.C, self.f["map"]

        def xy(tile):
            return (tile["x"] - m["x0"]) / m["scale"], (tile["y"] - m["y0"]) / m["scale"]

        marks = []
        for kind in PARCEL_HEX:
            marks.append(f'<g data-kind="{kind}">')
            for p in f["parcels"]:
                if p["kind"] != kind:
                    continue
                x, y = xy(p["tile"])
                r = (4, 6, 8)[p["size"] - 1]
                marks.append(f'<a href="#p-{p["id"]}"><rect x="{x - r:.1f}" y="{y - r:.1f}" width="{2 * r}" height="{2 * r}" fill="{PARCEL_HEX[kind]}" stroke="#fff"><title>{esc(p["name"])}: {kind}, {money(p["price"])}</title></rect></a>')
            marks.append("</g>")
        gx, gy = xy({"x": 0, "y": 0})
        marks.append(f'<circle cx="{gx:.1f}" cy="{gy:.1f}" r="6" fill="#e23c3c" stroke="#fff"><title>The gold field, tile (0, 0)</title></circle>')
        marks.append('<g data-kind="town">')
        for t in f["towns"]:
            x, y = xy(t["tile"])
            marks.append(f'<a href="towns.html#{t["id"]}"><circle cx="{x:.1f}" cy="{y:.1f}" r="5" fill="#fff" stroke="#000"><title>{esc(t["name"])}: {esc(t["kind_label"])}</title></circle></a>'
                         f'<text x="{x + 8:.1f}" y="{y + 4:.1f}">{esc(t["name"])}</text>')
        marks.append("</g>")
        layers = '<label><input type="checkbox" checked data-layer="town"> Towns</label>' + "".join(
            f'<label><input type="checkbox" checked data-layer="{k}"> <i style="background:{h};width:11px;height:11px;display:inline-block;border:1px solid var(--ink)"></i> {k.capitalize()} ({f["counts"]["parcels_by_kind"][k]})</label>'
            for k, h in PARCEL_HEX.items())
        rows, attrs = [], []
        for p in f["parcels"]:
            near = self.town[p["near"]]
            rows.append([esc(p["name"]), f'<i style="background:{PARCEL_HEX[p["kind"]]};width:10px;height:10px;display:inline-block;border:1px solid var(--ink);margin-right:6px"></i>{p["kind"]}',
                         ("small", "medium", "large")[p["size"] - 1] and (("small", "medium", "large")[p["size"] - 1], p["size"]),
                         (money(p["price"]), p["price"]), (money(p["tax"]), p["tax"]),
                         (f'{p["tile"]["x"]}, {p["tile"]["y"]}', p["tile"]["x"]), num(round(p["from_field_km"])),
                         (f'<a href="towns.html#{near["id"]}">{esc(near["name"])}</a>, {num(round(p["near_km"]))} km', round(p["near_km"])),
                         num(round(p["moved"]))])
            attrs.append(f'id="p-{p["id"]}" data-kind="{p["kind"]}"')
        sizes = []
        for i, s in enumerate(C["PARCEL_SIZES"]):
            # Hubs are their own sizes of land and hold no ore, and a starter parcel has a
            # deposit of its own (C.PARCELS, `ore`): neither is what this row describes.
            n = sum(1 for p in f["parcels"] if p["size"] == i + 1 and p["kind"] != "hub" and not p.get("ore"))
            sizes.append([("Small", "Medium", "Large")[i], num(n), f'{2 * s["half"]} × {2 * s["half"]}', num(s["radius"]), num(s["amount"]),
                          num(s["gold"]), f'{num(C["PROSPECT"]["time"][i] / 3600)} min'])
        hubs = [p for p in f["parcels"] if p["kind"] == "hub"]
        starters = [p for p in f["parcels"] if p.get("ore")]
        hub_sides = ", ".join(str(2 * h) for h in C["HUB"]["halves"])
        D, V = C["DEED"], C["VEIN"]
        DEP, PRO, AU = C["DEPOSIT"], C["PROSPECT"], C["AUCTION"]
        body = f"""
<h1>Map &amp; land</h1>
<p class="lede">North America at one tile to the kilometre: {num(m["width"] * m["scale"])} tiles across and {num(m["height"] * m["scale"])} down. {f["counts"]["towns"]} towns and {f["counts"]["parcels"]} parcels stand where the game puts them, which is not always where their latitude says: the game moves anything that would stand in water or crowd a town.</p>
{self.source("From scripts/mapdata.lua, scripts/config.lua (C.TOWNS, C.PARCELS) and a new game started by the docs probe")}
<div class="tools">{layers}</div>
<div class="map"><div class="map-inner">
<img src="{self.img["map"]}" alt="Map of North America: land, water and mountain ranges" width="{m["width"]}" height="{m["height"]}">
<svg viewBox="0 0 {m["width"]} {m["height"]}" role="img" aria-label="Towns and parcels on the map; each is listed in the tables on this page">{"".join(marks)}</svg>
</div></div>
<ul class="legend" style="margin-top:10px">
<li><i class="dot" style="background:#e23c3c"></i>The gold field</li><li><i class="dot" style="background:#fff"></i>Towns</li>
{"".join(f'<li><i style="background:{h}"></i>{k.capitalize()}</li>' for k, h in PARCEL_HEX.items())}
<li><i style="background:#967c60"></i>Mountains</li></ul>
<p class="note">The same map as one picture, with names: <a href="{self.img["map-labelled"]}">{self.file(self.img["map-labelled"])}</a>.</p>

<h2>Parcels</h2>
<p>Sold by the land office: at its price while one company is in the game, and by auction when there are two or more. The first bid is the price or more and is announced to everyone; the bidding runs {ticks(AU["time"])}, a bid must beat the standing one by {num(AU["raise"] * 100)}%, and a bid with less than {ticks(AU["extend"])} left puts the clock back to {ticks(AU["extend"])}. Holding a deed costs {num(D["tax_rate"] * 100)}% of the parcel's price every {ticks(D["tax_period"])}; the land office takes cleared land back for {num(D["sell_back"] * 100)}% of what it was paid.</p>
<p>"Kind" is the ore a parcel's district is known for. No ground holds one ore alone, and none holds them all: every deposit is three ores, and the mix is different in every game. The district's own ore is the main one, with what the others leave; a second ore is {num(DEP["second"][0] * 100)}% to {num(DEP["second"][1] * 100)}% of the tiles; the third is a trace, under {num(DEP["third_under"] * 100)}%. Gold is never the main ore: in gold country it is always the second, under stone, coal, copper or iron, and anywhere else it is the trace at most, in about one deposit in {num(1 / DEP["gold_third"])}. The tiles hold {num(DEP["richness"][0] * 100)}% to {num(DEP["richness"][1] * 100)}% of the usual amount for the size. Nobody knows a parcel's mix until it is prospected: one of the company's people on the land for the time in the table below, or a town's surveyor at once for {num(PRO["fee"] * 100)}% of the parcel's price (at least {money(PRO["min_fee"])}). The ore is put in the ground when the company that holds the deed has prospected it. A drill digs {num(C["MINING"]["speed"] * 60)} ore a minute, ten from one tile and then ten from the next.</p>
<div class="tools">
<input type="search" placeholder="Find a parcel or a town" aria-label="Find a parcel" data-filter="#parcels">
<select aria-label="Kind of parcel" data-filter="#parcels" data-col="kind"><option value="">Every kind</option>{"".join(f'<option value="{k}">{k.capitalize()}</option>' for k in PARCEL_HEX)}</select>
<span data-count="#parcels"></span></div>
{table(["Parcel", "Kind", "Size", "Price#", "Tax a period#", "Tile#", "km from gold field#", "Nearest town", "Moved, tiles#"], rows, "sortable", "parcels", attrs)}
<p class="note">"Moved" is how far the game shifted the parcel from the spot its latitude and longitude give.</p>

<h2>Sizes of parcel</h2>
{table(["Size", "Parcels#", "Land, tiles#", "Deposit radius#", "Ore a tile#", "Gold a tile, in gold country#", "To prospect on foot"], sizes)}
<p class="note">Timber parcels are the same sizes of land, planted with trees {num(C["TIMBER"]["spacing"])} tiles apart round a clearing {2 * C["TIMBER"]["yard"]} tiles square. Not counted above: the {len(hubs)} hub parcels, which are bare ground {hub_sides} tiles square with no ore under them and nothing to prospect, and the {len(starters)} starter parcels near the gold field, which are small parcels with a smaller deposit of their own.</p>

<h2>Claims and limits</h2>
<dl class="figures">
<dt>A claim, in a game begun before 0.9.0</dt><dd>{2 * C["CLAIM_HALF"]} × {2 * C["CLAIM_HALF"]} tiles, at least {C["CLAIM_SPACING"]} tiles from the next</dd>
<dt>Its gold vein</dt><dd>{V["w"]} × {V["h"]} tiles, {num(V["amount"])} ore a tile ({num(V["w"] * V["h"] * V["amount"])} ore, or {num(V["w"] * V["h"] * V["amount"] / f["smelting"]["ore"])} bars)</dd>
<dt>Town limits</dt><dd>Nothing may be built within {num(C["TOWN_HALF"])} tiles of a town's centre</dd>
<dt>Parcels and towns</dt><dd>A parcel is kept at least {C["PARCEL_TOWN_GAP"]} tiles from any town</dd>
<dt>Open range</dt><dd>Only {", ".join(sorted(k.replace("-", " ") for k in list(C["RANGE_TYPES"]) + [self.name(n).lower() for n in C["RANGE_NAMES"]]))}</dd>
</dl>
"""
        return self.shell("map.html", "Map & land", body, "scripts/config.lua, scripts/mapdata.lua")

    def goods_chips(self, goods, sign):
        items = [(k, g) for k, g in goods.items() if (g["rate"] > 0) == (sign > 0)]
        items.sort(key=lambda kg: self.C["GOODS_ORDER"].index(kg[0]))
        cls = "makes" if sign > 0 else "uses"
        return "".join(f'<span class="chip {cls}" title="holds {num(g["target"])}">{esc(self.name(k))} {num(abs(g["rate"]))}/min</span>' for k, g in items) or "—"

    def towns(self):
        f, C = self.f, self.C
        kinds = []
        for key, k in sorted(f["kinds"].items(), key=lambda kv: kv[1]["label"]):
            n = sum(1 for t in f["towns"] if t["kind"] == key)
            trade = {g: {"target": v[0], "rate": v[1]} for g, v in k["goods"].items()}
            supplies = sum(1 for g in trade.values() if g["rate"] > 0)
            kinds.append([esc(k["label"]), num(n), money(k["treasury"]), money(k["cap"]), money(k["income"]), money(k["dues"]),
                          self.goods_chips({g: v for g, v in trade.items() if v["rate"] < 0}, -1),
                          f'{supplies} goods' if supplies > 8 else self.goods_chips({g: v for g, v in trade.items() if v["rate"] > 0}, 1)])
        rows, attrs = [], []
        for t in f["towns"]:
            rows.append([f'<a href="#{t["id"]}">{esc(t["name"])}</a>', esc(t["kind_label"]), num(t["size"]),
                         "bank" + (", land office" if t.get("land_office") else "") if t.get("bank") else "",
                         (f'{t["tile"]["x"]}, {t["tile"]["y"]}', t["tile"]["x"]), money(t["treasury"]), money(t["treasury_cap"]),
                         money(t["income"]), money(t["dues"]), num(t["buildings"])])
            attrs.append(f'data-kind="{t["kind"]}"')
        cards = []
        for t in f["towns"]:
            near = sorted((p for p in f["parcels"] if p["near"] == t["id"]), key=lambda p: p["near_km"])[:6]
            cards.append(f"""<article class="town" id="{t["id"]}">
<img loading="lazy" src="{self.img["town/" + t["id"]]}" alt="Plan of {esc(t["name"])} from above: its buildings inside the station loop" width="400" height="400">
<div><h3>{esc(t["name"])}</h3>
<span class="sub">{esc(t["kind_label"])}{", size " + num(t["size"]) if t["size"] != 1 else ""}{" · bank" if t.get("bank") else ""}{" · land office" if t.get("land_office") else ""} · tile {t["tile"]["x"]}, {t["tile"]["y"]} · {t["buildings"]} buildings</span>
<dl><dt>Makes</dt><dd>{self.goods_chips(t["goods"], 1)}</dd>
<dt>Uses</dt><dd>{self.goods_chips(t["goods"], -1)}</dd>
<dt>Treasury</dt><dd>{money(t["treasury"])} to start, {money(t["treasury_cap"])} at most, {money(t["income"])} a minute of its own</dd>
<dt>Station dues</dt><dd>{money(t["dues"])} a second</dd>
<dt>Parcels nearest</dt><dd>{", ".join(f'<a href="map.html#p-{p["id"]}">{esc(p["name"])}</a> ({p["kind"]}, {num(round(p["near_km"]))} km)' for p in near) or "none"}</dd></dl>
</div></article>""")
        G = C["GROWTH"]
        body = f"""
<h1>Towns</h1>
<p class="lede">{f["counts"]["towns"]} towns of {f["counts"]["kinds"]} kinds. A town's kind decides what it makes and uses; its size multiplies its stocks, rates, treasury and income. Each town is built to its own plan of {f["counts"]["buildings_min"]} to {f["counts"]["buildings_max"]} buildings.</p>
{self.source("From scripts/config.lua (C.KINDS, C.TOWNS, C.GROWTH) and scripts/townplans.lua")}
<h2>Kinds of town</h2>
{table(["Kind", "Towns#", "Treasury#", "At most#", "Income a minute#", "Dues a second#", "Uses", "Makes"], kinds)}
<p class="note">Figures are for a town of size 1 at level 1. Rates are a minute; hover a good for the stock the town wants to hold.</p>
<h2>Growth</h2>
<p>A town grows while every good it uses is stocked to at least {num(G["supplied"] * 100)}% of its target. Levels 2 to {len(G["minutes"]) + 1} take {", ".join(num(x) for x in G["minutes"])} supplied minutes. Each level adds {num(G["per_level"] * 100)}% to its rates, targets, income and treasury cap, and pays a purse of {", ".join(money(G["purse"][str(i)]) for i in range(2, len(G["minutes"]) + 2))} times the town's size, shared among the companies that supplied it.</p>
<h2>Every town</h2>
<div class="tools">
<input type="search" placeholder="Find a town" aria-label="Find a town" data-filter="#towns">
<select aria-label="Kind of town" data-filter="#towns" data-col="kind"><option value="">Every kind</option>{"".join(f'<option value="{k}">{esc(v["label"])}</option>' for k, v in sorted(f["kinds"].items(), key=lambda kv: kv[1]["label"]))}</select>
<span data-count="#towns"></span></div>
{table(["Town", "Kind", "Size#", "", "Tile#", "Treasury#", "At most#", "Income a minute#", "Dues a second#", "Buildings#"], rows, "sortable", "towns", attrs)}
<h2>Town by town</h2>
{"".join(cards)}
"""
        return self.shell("towns.html", "Towns", body, "scripts/config.lua, scripts/townplans.lua, graphics/towns.lua")

    def market(self):
        f, C = self.f, self.C
        rows = []
        for g in f["goods"]:
            net = g["made_per_minute"] - g["used_per_minute"]
            rows.append([self.good(g["key"]), (money(g["price"]), g["price"]), (f'{money(g["floor"])} to {money(g["ceiling"])}', g["floor"]),
                         num(g["stack"]), self.kinds(g["made_in"]), self.kinds(g["used_in"]),
                         num(g["made_per_minute"]) if g["made_per_minute"] else "—", num(g["used_per_minute"]) if g["used_per_minute"] else "—",
                         (f'<span class="{"pos" if net > 0 else "neg" if net < 0 else ""}">{"+" if net > 0 else "−" if net < 0 else ""}{num(abs(net))}</span>', net)])
        chart = {"rule": {"elasticity": C["ELASTICITY"], "spread": C["SPREAD"], "floor": C["PRICE_FLOOR"], "ceiling": C["PRICE_CEILING"], "cap": C["STOCK_CAP"]},
                 "goods": {g["key"]: {"name": g["name"], "base": g["price"]} for g in f["goods"]}}
        short = [g for g in f["goods"] if g["used_per_minute"] > g["made_per_minute"]]
        short.sort(key=lambda g: (g["made_per_minute"] - g["used_per_minute"]) * g["price"])
        body = f"""
<h1>Market</h1>
<p class="lede">{f["counts"]["goods"]} goods are traded in the towns. A price depends only on how much of the good a town holds, so nothing here is random.</p>
{self.source("From scripts/config.lua (C.GOODS, C.KINDS, C.ELASTICITY, C.SPREAD, C.PRICE_FLOOR, C.PRICE_CEILING, C.STOCK_CAP) and scripts/economy.lua")}
<h2>How a price moves</h2>
<p>The middle price is the usual price times (target ÷ stock) to the power {num(C["ELASTICITY"])}, kept between {num(C["PRICE_FLOOR"])} and {num(C["PRICE_CEILING"])} times the usual price. The town charges {num(C["SPREAD"] * 50)}% over the middle and pays {num(C["SPREAD"] * 50)}% under it, a spread of {num(C["SPREAD"] * 100)}%. Goods a town makes pile up to {num(C["STOCK_CAP"])} times its target; stocks move every {ticks(C["ECONOMY_INTERVAL"])}. Every bank trades gold bars at a fixed {money(C["GOLD_PEG"])}.</p>
<div class="tools"><label>Good <select id="pick-good">{"".join(f'<option value="{g["key"]}"{" selected" if g["key"] == "coal" else ""}>{esc(g["name"])}</option>' for g in f["goods"])}</select></label></div>
<div class="viz" data-price-chart="{esc(json.dumps(chart))}" data-pick="#pick-good"></div>
<h2>Goods</h2>
<p>"Made" and "used" add up every town's rate at level 1. Where more is used than made, companies have to mine, fell or make the difference. The largest gaps by value: {", ".join(f"{esc(g['name'])} ({num(g['used_per_minute'] - g['made_per_minute'])} a minute)" for g in short[:5])}.</p>
<div class="tools"><input type="search" placeholder="Find a good" aria-label="Find a good" data-filter="#goods"><span data-count="#goods"></span></div>
{table(["Good", "Usual price#", "Price range#", "Stack#", "Made in", "Used in", "Made a minute#", "Used a minute#", "Net#"], rows, "sortable", "goods")}
<p class="note">A freight depot can also deal in {" and ".join(esc(self.name(k)) for k in C["STORE_ITEMS"][:2])}.</p>
"""
        return self.shell("market.html", "Market", body, "scripts/config.lua, scripts/economy.lua")

    def trains(self):
        f, C = self.f, self.C
        W, DM, T = C["WATER"], C["DEMURRAGE"], C["TOLL"]

        def pic(v, alt):
            im = self.img["rolling/" + v["art"]]
            return f'<span class="ground"><img src="{im}" alt="{esc(alt)}" style="width:140px"></span>'

        engines = [[pic(e, e["name"] + ", side on"), esc(e["name"]), (f'{num(round(e["kmh"]))} km/h<small>{num(e["speed"])} tiles a tick</small>', e["kmh"]),
                    (f'{num(e["power_kw"])} kW', e["power_kw"]), (f'{num(e["weight"])}<small>braking {num(e["braking"])} · health {num(e["health"])}</small>', e["weight"]),
                    (f'{num(e["tank"])}<small>thirst {num(e["thirst"])}: {num(round(e["range_km"]))} km</small>', e["range_km"]),
                    (f'+{num(round(e["tender_km"]))} km', e["tender_km"]), (f'{num(round(e["coal"], 2))}×', e["coal"]),
                    (money(e["price"]), e["price"]), self.kinds(e["sold_in"])] for e in f["engines"]]
        cars = [[pic(c, c["name"] + ", side on"), esc(c["name"]), num(c["slots"]), num(c["weight"]), num(c["friction"]), num(c["health"]),
                 (money(c["price"]), c["price"]), self.kinds(c["sold_in"])] for c in f["cars"]]
        turns = "".join(f'<h3>{esc(v["name"])}</h3><div class="strip"><img loading="lazy" src="{self.img["turn/" + v["art"]]}" alt="{esc(v["name"])} from eight sides"></div>'
                        for v in f["engines"] + f["cars"])
        body = f"""
<h1>Trains</h1>
<p class="lede">{f["counts"]["engines"]} classes of engine and {f["counts"]["cars"]} kinds of car, bought in towns. Engines burn coal and use water; a train runs at the average top speed of its engines.</p>
{self.source("From the game's prototypes (data.lua over the base game), scripts/config.lua (C.ENGINES, C.WATER, C.COUPLE, C.GOODS) and graphics/rolling-stock.lua")}
<h2>Engines</h2>
{table(["", "Engine", "Top speed#", "Power#", "Weight#", "Water tank#", "A tender adds#", "Coal burned#", "Usual price#", "Sold in"], engines, "sortable")}
<p class="note">Water is measured in kilometres of travel at thirst 1, so range is tank ÷ thirst. "Coal burned" is for the same work as the Switcher. Each tender adds {num(W["per_tender"])} to the train's tanks, shared between its engines. The firebox holds one stack of coal and is topped up from the tender when it holds fewer than {C["TENDER_FEED_BELOW"]}.</p>
<h2>Cars</h2>
{table(["", "Car", "Slots#", "Weight#", "Friction#", "Health#", "Usual price#", "Sold in"], cars, "sortable")}
<h2>Water</h2>
<dl class="figures">
<dt>Water tower</dt><dd>An engine stopped within {W["tower_radius"]} tiles takes on {num(W["fill"])} a second. The tower holds {num(f["water_tower"])}. Someone else's tower charges {money(W["fee"])} a unit.</dd>
<dt>Running dry</dt><dd>The train brakes to a stop and relights once a tank is {num(W["relight"] * 100)}% full.</dd>
<dt>Water barrel</dt><dd>{money(C["GOODS"]["gr-water-barrel"])} in every town. Pours {num(W["barrel"])} into an engine within {W["barrel_reach"]} tiles of where it lands.</dd>
</dl>
<h2>Coupling</h2>
<dl class="figures">
<dt>Coupling on</dt><dd>A train driven by hand up to an engine or car of its own company at {num(round(C["COUPLE"]["speed"] * 216))} km/h or less couples on to it, without striking it. Faster than that it strikes the car, as in the base game. A train running on its schedule never couples on.</dd>
<dt>Parting</dt><dd>The window of any engine or car lists its train from the front, with a switch at every coupling. Flipping one parts the train there; the train must be standing still. A car left standing close by is listed with its switch off, and flipping it couples the car on again.</dd>
<dt>Whose train</dt><dd>Only a company's own cars couple. Cars of two companies that get coupled together are parted again at once.</dd>
</dl>
<h2>On other companies' track</h2>
<dl class="figures">
<dt>Toll</dt><dd>{money(T["default"])} a tile unless the owner sets another rate, {money(T["cap"])} at most. A raise takes effect after {ticks(T["notice"])}.</dd>
<dt>Demurrage</dt><dd>A train left standing for {ticks(DM["grace"])} pays {money(DM["rate"])} a second for each engine and car. A train on a schedule that can't get on pays only after {ticks(DM["grace_lost"])}.</dd>
<dt>Towing</dt><dd>After {ticks(DM["tow"])} standing, a train can be towed to the nearest town's yard. Everyone is told after {ticks(DM["shout"])}.</dd>
</dl>
<h2>From every side</h2>
<p class="note">Each vehicle is drawn from {f["graphics"]["rolling"]["boxcar"]["direction_count"]} angles; these are eight of them, in the default paint.</p>
{turns}
"""
        return self.shell("trains.html", "Trains", body, "data.lua, scripts/config.lua, graphics/rolling-stock.lua")

    def industry(self):
        f, C = self.f, self.C
        recipes = {r["key"]: r for r in f["recipes"]}

        def side(items):
            return " + ".join(f'{num(i["amount"])} {esc(i["name"].lower())}' for i in items) or "nothing"

        works = []
        for w in f["works"]:
            made = "<br>".join(f'{side(recipes[r]["ingredients"])} → {side(recipes[r]["results"])} <small style="display:inline">({num(recipes[r]["seconds"])} s)</small>' for r in w["recipes"])
            burns = f'Coal, {num(round(w["coal_per_minute"], 2))} a minute, or wood, {num(round(w["coal_per_minute"] * 2, 2))}' if "coal_per_minute" in w else f'Tools: one set lasts {num(round(w["tool_minutes"], 2))} minutes'
            art = {"stone-furnace": None}.get(w["key"], w["key"][3:])
            im = f'<span class="ground"><img src="{self.img["building/" + art]}" alt="{esc(w["name"])}" style="width:90px"></span>' if art else ""
            works.append([im, esc(w["name"]), f'{w["size"][0]} × {w["size"][1]}', (money(w["price"]), w["price"]), burns, made, self.kinds(w["sold_in"])])
        d, s, cv = f["drill"], f["smelting"], f["conveyor"]
        start = ", ".join(f'{num(n)} {esc(self.name(k).lower())}' for k, n in C["START_ITEMS"].items())
        body = f"""
<h1>Industry</h1>
<p class="lede">There is no research and nothing is made by hand. A company smelts what its land yields, can set up three works on land it holds, and can carry goods about that land by conveyor. Everything else is bought.</p>
{self.source("From the game's prototypes (data.lua, data-final-fixes.lua) and scripts/config.lua (C.START_ITEMS, C.GOODS, C.TIMBER)")}
<h2>The start, and digging</h2>
<dl class="figures">
<dt>A new player has</dt><dd>{money(C["START"]["cash"])}, {start}, and no land</dd>
<dt>A burner drill</dt><dd>Digs {num(round(d["gold_per_minute"], 3))} gold ore a minute</dd>
<dt>Smelting</dt><dd>{s["ore"]} gold ore make a bar in {num(s["seconds"])} seconds; a bar is worth {money(C["GOLD_PEG"])} at any bank</dd>
<dt>So one drill earns</dt><dd>{money(round(d["gold_per_minute"] / s["ore"] * C["GOLD_PEG"], 2))} a minute, before coal</dd>
</dl>
<h2>Fuel</h2>
<p>Coal is the fuel, and the only one an engine burns. Where coal is short, wood burns too, at half the heat ({esc(C["WOOD_FUEL"]["value"])} a piece), in whatever stands still: the furnace, the burner drill, the burner inserter, the sawmill and the smithy. At the usual prices ({money(C["GOODS"]["coal"])} for coal, {money(C["GOODS"]["wood"])} for wood) bought wood costs a third more for the same heat.</p>
<h2>The conveyor</h2>
<dl class="figures">
<dt>Carries</dt><dd>{num(cv["per_second"])} things a second, half what the base game's belt does: {num(round(cv["per_second"] * 60 / d["gold_per_minute"]))} drills' worth of gold ore</dd>
<dt>Usual price</dt><dd>{money(cv["price"])} a length, in {self.kinds(cv["sold_in"])}</dd>
<dt>Or made</dt><dd>At a smithy: {side(recipes["gr-conveyor"]["ingredients"])} → {side(recipes["gr-conveyor"]["results"])} ({num(recipes["gr-conveyor"]["seconds"])} s)</dd>
<dt>Where</dt><dd>On your own claim and parcels only, like everything that is not railroad. There is one kind: nothing goes underground and nothing splits</dd>
<dt>Whose</dt><dd>What rides on a conveyor is its company's. A rival's inserter takes nothing off it, and what a rival picks up by hand is put back</dd>
</dl>
<h2>Works</h2>
{table(["", "Works", "Tiles", "Usual price#", "Burns", "Makes", "Sold in"], works)}
<p class="note">A logging camp fells one tree for every load, on the parcel or claim it stands on, and stops when none is left.</p>
<h2>Every recipe left in the game</h2>
{table(["Recipe", "Takes", "Gives", "Seconds#"], [[esc(r["name"]), side(r["ingredients"]), side(r["results"]), num(r["seconds"])] for r in f["recipes"]], "sortable")}
"""
        return self.shell("industry.html", "Industry", body, "data.lua, data-final-fixes.lua, scripts/config.lua")

    def books(self):
        f, C = self.f, self.C
        L, D, T, DM, W, G, S, DP = C["LOAN"], C["DEED"], C["TOLL"], C["DEMURRAGE"], C["WATER"], C["GROWTH"], C["STATION"], C["DEPOT"]
        c = f["counts"]
        rows = [
            ["Gold bar", "Every bank buys and sells bars at one fixed price", money(C["GOLD_PEG"]), "C.GOLD_PEG"],
            ["Smelting", "Gold ore to a bar, in a coal furnace", f'{f["smelting"]["ore"]} ore, {num(f["smelting"]["seconds"])} s', "data.lua"],
            ["Town prices", "Swing with stock, between these multiples of the usual price", f'{num(C["PRICE_FLOOR"])}× to {num(C["PRICE_CEILING"])}×', "C.PRICE_FLOOR, C.PRICE_CEILING"],
            ["Spread", "Gap between what a town pays and what it charges", f'{num(C["SPREAD"] * 100)}%', "C.SPREAD"],
            ["Price sharpness", "The power in the price rule: higher means prices react more to stock", num(C["ELASTICITY"]), "C.ELASTICITY"],
            ["Town stocks", "Moved by production and consumption this often", ticks(C["ECONOMY_INTERVAL"]), "C.ECONOMY_INTERVAL"],
            ["Land tax", f'On every deed held, each {ticks(D["tax_period"])}', f'{num(D["tax_rate"] * 100)}% of price', "C.DEED"],
            ["Handing land back", "What the land office pays for cleared land", f'{num(D["sell_back"] * 100)}% of price', "C.DEED.sell_back"],
            ["Bank loan", f'Credit limit, plus {num(L["collateral"] * 100)}% of land and property', money(L["base_limit"]) + " +", "C.LOAN"],
            ["Loan interest", f'On what is owed, each {ticks(L["period"])}. Missed interest is added to the loan', f'{num(L["rate"] * 100)}%', "C.LOAN.rate"],
            ["Toll", "A tile on someone else's track. The owner sets it, up to a cap", f'{money(T["default"])} to {money(T["cap"])}', "C.TOLL"],
            ["Toll notice", "How long before a raised toll takes effect", ticks(T["notice"]), "C.TOLL.notice"],
            ["Station dues", "For every second a train is inside a town's loop, by kind of town", f'{money(c["dues_min"])} to {money(c["dues_max"])}', "C.KINDS"],
            ["Idle at a platform", "A train with no business is sent on after this long", ticks(S["idle"]), "C.STATION.idle"],
            ["Demurrage", f'For every second a train stands on a rival\'s track after the first {ticks(DM["grace"])}, for each engine and car', money(DM["rate"]), "C.DEMURRAGE"],
            ["Towing", "How long a train must stand in the way before it can be towed", ticks(DM["tow"]), "C.DEMURRAGE.tow"],
            ["Water barrel", "Sold in every town; what one pours into an engine", f'{money(C["GOODS"]["gr-water-barrel"])}, {num(W["barrel"])} km', "C.WATER.barrel"],
            ["Water fee", "A unit of water from someone else's tower", money(W["fee"]), "C.WATER.fee"],
            ["Growth purse", f'Paid when a town gains a level, times its size', f'{money(G["purse"]["2"])} to {money(G["purse"][str(len(G["minutes"]) + 1)])}', "C.GROWTH.purse"],
            ["Supplied", "Share of its target a town must hold of everything it uses, to count as supplied", f'{num(G["supplied"] * 100)}%', "C.GROWTH.supplied"],
            ["Freight depot", f'Slots; served by its company\'s station within {DP["reach"]} tiles', num(f["depot_slots"]), "C.DEPOT"],
            ["Store price settling", "A store price that got worse can't be traded on by hand for this long", ticks(DP["settle"]), "C.DEPOT.settle"],
            ["Trading by train", f'{C["DOCK_BATCH"]} items an order', f'every {ticks(C["DOCK_INTERVAL"])}', "C.DOCK_BATCH, C.DOCK_INTERVAL"],
            ["Trading by hand", "How close a player must stand", f'{C["REACH"]} tiles', "C.REACH"],
            ["Typed numbers", "A typed price takes effect this long after the last keystroke", ticks(C["EDIT_DELAY"]), "C.EDIT_DELAY"],
            ["Leaderboard", "Net worth is worked out this often", ticks(C["NETWORTH_INTERVAL"]), "C.NETWORTH_INTERVAL"],
        ]
        body = f"""
<h1>The books</h1>
<p class="lede">Every charge, rate and time limit in the rules, with the name of the number that sets it.</p>
{'<p class="note">"Set by" names the number in the mod&#x27;s <code>scripts/config.lua</code>. The <a href="config-editor.html">tuning editor</a> shows them all as a form, and what a change would do.</p>' if self.public else '<p class="source">From scripts/config.lua. To change one, use the <a href="config-editor.html">tuning editor</a> or edit the file.</p>'}
{table(["Item", "How it works", "Figure#", "Set by"], [[esc(a), esc(b), esc(c_), f"<code>{esc(d)}</code>"] for a, b, c_, d in rows], "sortable")}
"""
        return self.shell("books.html", "The books", body, "scripts/config.lua")

    def art(self):
        f = self.f
        icons = "".join(f'<li><span class="ground"><img src="{rel}" alt="" width="64" height="64"></span><br>{esc(key[5:])}</li>'
                        for key, rel in sorted(self.img.items()) if key.startswith("icon/"))
        builds = "".join(
            f'<li><div class="ground"><img loading="lazy" src="{self.img["building/" + b["key"]]}" alt="{esc(b["title"])}" style="max-height:170px;width:auto"></div>'
            f'<div class="cap"><b>{esc(b["title"])}</b><span>{(str(b["w"]) + "×" + str(b["d"]) + " tiles · ") if "w" in b else ""}{b["width"]}×{b["height"]} px<br>in {b["used"]} town{"s" if b["used"] != 1 else ""} · {esc(b["by"])}</span></div></li>'
            for b in f["buildings"])
        scripts = [[f"<code>{esc(s['file'])}</code>", esc(s["summary"])] for s in f["sources"] if s["file"].startswith("art/")
                   and not (self.public and "Usage:" in s["summary"])]     # the helpers that only matter with the project to hand
        lede = ("Every sprite and icon is drawn from scratch for the mod, by scripts rather than by hand: nothing is a base-game picture with a tint."
                if self.public else "Every sprite and icon is drawn from scratch by the scripts in <code>art/</code>.")
        body = f"""
<h1>Art</h1>
<p class="lede">{lede} This page shows the files the game loads: {f["counts"]["pictures"]} sprite sheets and {f["counts"]["icons"]} icons.</p>
{self.source("From graphics/sprites.lua, graphics/towns.lua, graphics/rolling-stock.lua, graphics/character.lua, graphics/scenery.lua, graphics/wildlife.lua, graphics/rails.lua and the pictures they name")}
<h2>Icons</h2>
<ul class="icons">{icons}</ul>
<h2>Buildings</h2>
<p class="note">{f["counts"]["buildings"]} buildings. Whole sheet: <a href="{self.img["sheet/buildings"]}">{self.file(self.img["sheet/buildings"])}</a>.</p>
<ul class="gallery">{builds}</ul>
<h2>Rolling stock</h2>
<div class="strip"><img loading="lazy" src="{self.img["sheet/rolling"]}" alt="The four engines, three cars and the tender, side on, in their default paint"></div>
<p class="note">More angles are on the <a href="trains.html">trains page</a>.</p>
<h2>The baron</h2>
<span class="ground"><img src="{self.img["baron"]}" alt="The player's character, a railroad baron in a top hat: standing, running and swinging a pick" style="width:420px;image-rendering:pixelated"></span>
<h2>The country</h2>
<p class="note">What stands and grows on the open range, by the part of the country: saguaro and prickly pear in the Sonoran desert, rock pillars in the canyon lands, sagebrush in the Great Basin, poppies and lupines in California, grass and sunflowers on the plains. None of it can be walked into or picked up, and whatever stands where a company builds is cleared away.</p>
<div class="strip"><img loading="lazy" src="{self.img["scenery"]}" alt="Saguaro, prickly pear, rock pillars, dead trees, bones, a wrecked wagon, sagebrush, grass, wildflowers and stones"></div>
<h2>Wildlife</h2>
<p class="note">Buffalo on the plains and wild horses in the West, grazing and running, and a hawk overhead. They are there to be looked at: they cannot be hurt or caught, and they are in the way of nothing.</p>
<div class="strip"><img loading="lazy" src="{self.img["wildlife"]}" alt="Buffalo and wild horses, grazing and running, and a hawk seen from above"></div>
<h2>Track</h2>
<p class="note">An earth-and-gravel roadbed, dark ties, iron rails, and a timber stop where the line ends. The track keeps the base game's outlines, so that every piece lines up as it always did; the material that fills them is the mod's own.</p>
<div class="strip"><img loading="lazy" src="{self.img["track"]}" alt="Straight, diagonal and curved track, and three ends of line with their timber stops"></div>
<h2>Along the line and on the claim</h2>
<p class="note">Telegraph poles (one for each way a line can run), a street lamp, the steam drill, the furnace and the crate. The drill, furnace and crate are the base game's burner mining drill, stone furnace and wooden chest, redrawn: what they do is unchanged.</p>
<div class="strip"><img loading="lazy" src="{self.img["fittings"]}" alt="Four telegraph poles, a street lamp, the steam drill from two sides, the brick furnace and a crate"></div>
<h2>The conveyor</h2>
<p class="note">A canvas belt with leather edges and laced joints, running between two timber stringers on short posts, with a wooden drum and a sill where a run starts and stops. It is the base game's transport belt, redrawn, and it runs at half the speed. The canvas moves: a joint crosses it every half tile.</p>
<div class="strip"><img loading="lazy" src="{self.img["conveyor"]}" alt="A conveyor with two bends, a straight run with a drum at each end, and a ring"></div>
<h2>Water</h2>
<p class="note">Riveted sheet-iron pipe with bolted flanges, lying on timber sleepers; a buried pipe that turns down into a timber-curbed hole and comes up again further on; and the wind pump, a timber tower on a staging over the water, from its four sides. The wheel turns, and always faces the same wind. They are the base game's pipe, underground pipe and offshore pump, redrawn: what they do is unchanged. Buried pipe is of the period: towns laid cast-iron and bored-log mains underground, and a railroad buried the pipe from its pump to its tank.</p>
<div class="strip"><img loading="lazy" src="{self.img["water"]}" alt="A run of iron pipe with elbows, a tee and a cross, a pipe going underground, and a wind pump seen from four sides"></div>
<h2>After dark</h2>
<p class="note">{esc(f["towns"][0]["name"])} at night, put together from the same files the game uses: the night colour table, each building's lit windows, and the street lamps. Only the game itself shows how it really looks.</p>
<img loading="lazy" src="{self.img["night"]}" alt="A town at night: dark blue, with lit windows and pools of lamplight in the streets" style="max-width:100%;border-radius:6px">
<h2>The scripts that draw it</h2>
{'<p class="note">The scripts are the author&#x27;s tools. The mod download holds the finished pictures, not the scripts.</p>' if self.public else ""}
{table(["Script", "What it draws"], scripts)}
"""
        return self.shell("art.html", "Art", body, "graphics/, art/")

    def code(self):
        f = self.f
        shipped = lambda path: not path.startswith(("art/", "tools/", "tests/"))       # what is in the download
        sources = [[f"<code>{esc(s['file'])}</code>", esc(s["summary"]) or "—"] for s in f["sources"]
                   if (shipped(s["file"]) if self.public else not s["file"].startswith("art/"))]
        groups, order = {}, []
        for r in f["remote"]:
            if r["group"] not in groups:
                groups[r["group"]] = []
                order.append(r["group"])
            groups[r["group"]].append(r)
        remote = "".join(f"<h3>{esc(g)}</h3>" + table(["Function", "Notes"], [[f'<code>{esc(r["name"])}({esc(r["args"])})</code>', esc(r["note"])] for r in groups[g]]) for g in order)
        commands = table(["Command", "What it does"], [[f"<code>{esc(c['usage'])}</code>", esc(c["note"])] for c in f["commands"]])
        if self.public:
            body = f"""
<h1>Code</h1>
<p class="lede">For modders and scenario writers: where things are in the mod's files, and how another mod can talk to this one.</p>
<p>The mod is plain Lua under the MIT licence. Its files are in the download from the <a href="{self.portal}">mod portal</a>: unzip it to read them.</p>
<h2>Source files</h2>
{table(["File", "What it is for"], sources, "sortable")}
<h2>Console commands</h2>
{commands}
<h2>Remote interface</h2>
<p>Other mods and scenario scripts call these as <code>remote.call("{esc(f["info"]["name"])}", "name", ...)</code>. There are {f["counts"]["remote_functions"]}. Many exist for the mod's own tests, and the interface may change while the mod is in beta.</p>
{remote}
"""
            return self.shell("code.html", "Code", body, "", describe="For modders: Gold Rush's source files, console command and remote interface.")
        body = f"""
<h1>Code</h1>
<p class="lede">Where things are, how other mods can talk to this one, and the commands that test, document, package and publish it.</p>
<p class="source">From the first lines of each source file and from control.lua</p>
<h2>Commands</h2>
{table(["Run", "What it does"], [
    ["<code>tests/core/run.sh 7000</code>", "The quick headless test, about twenty seconds. It ends by checking that these pages and the quoted figures are current."],
    ["<code>tests/core/run.sh 78100</code>", "The full test, about two minutes."],
    ["<code>DLC=1 tests/core/run.sh 78100</code>", "The same with Space Age, Quality, Elevated Rails and the recycler switched on."],
    ["<code>python3 tools/make_docs.py</code>", "Makes these pages and pictures again from the mod, and site/, the same pages for players."],
    ["<code>python3 tools/make_docs.py --check</code>", "Says whether the pages are current and whether every quoted figure still agrees. Fast; needs no game."],
    ["<code>python3 tools/make_docs.py --fix</code>", "Also rewrites stale figures in the hand-written texts."],
    ["<code>python3 tools/package.py</code>", "Builds dist/GoldRush_&lt;version&gt;.zip. Refuses if the pages are stale."],
    ["<code>python3 tools/publish.py</code>", "Uploads that zip to the mod portal."],
    ["<code>python3 tools/portal.py show</code>", "Says whether the portal page's homepage, summary and description agree with the project. <code>details</code> sends them; <code>pictures</code> makes and uploads the gallery."],
    ["<code>npx netlify-cli deploy --dir site --prod</code>", f"Puts site/ online{' at ' + esc(f['info']['homepage']) if f['info'].get('homepage') else ''}. Deploy that folder only, never the project's top folder."],
])}
<h2>Source files</h2>
{table(["File", "What it is for"], sources, "sortable")}
<h2>Console commands</h2>
{commands}
<h2>Remote interface</h2>
<p>Other mods, scenario scripts and the tests call these as <code>remote.call("GoldRush", "name", ...)</code>. There are {f["counts"]["remote_functions"]}.</p>
{remote}
"""
        return self.shell("code.html", "Code", body, "control.lua, scripts/, tools/, tests/")

    def changelog(self):
        parts = []
        for e in self.f["changelog"]:
            parts.append(f'<h2 id="v{esc(e["version"])}">{esc(e["version"])} <small class="note">{esc(e["date"] or "")}</small></h2>')
            for s in e["sections"]:
                parts.append(f"<h3>{esc(s['title'])}</h3><ul>" + "".join(f"<li>{esc(i)}</li>" for i in s["items"]) + "</ul>")
        body = f"""
<h1>Changelog</h1>
{self.source("From changelog.txt, which the game also shows")}
{"".join(parts)}
"""
        return self.shell("changelog.html", "Changelog", body, "changelog.txt")

    def editor(self):
        """The tuning editor. The page carries the two files it edits, as they were when the
        pages were made, and says how each should be shown."""
        f = self.f
        files = [
            {"path": "scripts/config.lua", "text": open(os.path.join(ROOT, "scripts", "config.lua"), encoding="utf-8").read(),
             "profile": {"previews": True, "code": ["gr-water-barrel"],
                         "hints": [{"path": r"goods|SUPPLIES", "cols": ["stock to hold", "a minute (+ makes, − uses)"], "row": "good"},
                                   {"path": r"PARCEL_SIZES", "cols": ["", "", ""]}]}},
            {"path": "data.lua", "text": open(os.path.join(ROOT, "data.lua"), encoding="utf-8").read(),
             "profile": {"only": [r"^CLASSES$", r"^CARS$", r"^works\{", r"^ore\.minable$", r"^tender\.inventory_size$", r"^depot\.inventory_size$",
                                  r"^depot\.max_health$", r"^tower\.fluid_box\.volume$", r"^tools\.fuel_value$",
                                  r"^loco\.energy_source\.fuel_inventory_size$", r'^data:extend\(\{\s*\{type = "recipe-category"',
                                  r'^data:extend\(\{\s*\{type = "item", name = "gr-gold-ore"'],
                         "hints": []}},
        ]
        data = {"version": f["info"]["version"], "files": files, "names": f["names"], "sf_ny_km": f["counts"]["sf_ny_km"], "public": self.public}
        howto = """
<details class="howto"><summary>Playing with changed numbers</summary>
<p>This page holds a copy of the two files as they are in version """ + esc(f["info"]["version"]) + """. Changing a field here changes nothing in your game: the panel on the right shows what the change would do.</p>
<ol>
<li>Find the mod in Factorio's <code>mods</code> folder and unzip it there, so that the folder <code>""" + esc(f["info"]["name"]) + "_" + esc(f["info"]["version"]) + """</code> stands beside the zip. Then delete or move the zip.</li>
<li>Change numbers here, press <b>Download changed file</b>, and put the file in place of the one in that folder: <code>scripts/config.lua</code>, or <code>data.lua</code> at the top. Or press <b>Open file from disk</b>, pick the file in that folder, and <b>Save</b> writes it in place (in browsers that can).</li>
<li>Load a game for <code>scripts/config.lua</code> to take effect; restart Factorio for <code>data.lua</code>.</li>
</ol>
<p>In multiplayer every player needs the same files, or the game will refuse to join. An update of the mod from the portal brings the usual numbers back.</p>
</details>""" if self.public else ""
        embedded = json.dumps(data, ensure_ascii=False).replace("<", "\\u003c")
        body = f"""
<h1>Tuning editor</h1>
<p class="lede">Every number in <code>scripts/config.lua</code>, and the engine, car and recipe figures in <code>data.lua</code>, as a form. Only the numbers you change are rewritten; comments and layout stay as they are.</p>{howto}
<div class="editor-bar">
  <div class="rowline">
    <span id="tabs" role="group" aria-label="File"></span>
    <button type="button" id="open">Open file from disk…</button>
    <button type="button" id="save" class="primary" disabled>Save</button>
    <button type="button" id="download" disabled>Download changed file</button>
    <button type="button" id="revert" disabled>Undo all</button>
    <span id="count" role="status"></span>
    <input type="search" id="find" placeholder="Find a setting" aria-label="Find a setting">
    <input type="file" id="picker" accept=".lua" hidden>
  </div>
  <p id="origin" class="origin"></p>
</div>
<div id="message" class="banner" role="status" hidden></div>
<div class="editor">
  <nav id="jump-box" aria-label="Settings"><ul id="jump"></ul></nav>
  <div id="form"></div>
  <aside id="side">
    <div id="changes-box" class="card" hidden><h2>Not saved yet</h2><ul id="changes"></ul></div>
    <div id="means"><h2>What the numbers do</h2>
      <div class="tools"><label>Good <select id="means-good"></select></label></div>
      <div class="viz" id="means-chart"></div>
      <div id="means-body"></div>
    </div>
  </aside>
</div>
<script type="application/json" id="embedded">{embedded}</script>
"""
        return self.shell("config-editor.html", "Tuning editor", body, "scripts/config.lua and data.lua",
                          styles=("editor.css",), scripts=("luaedit.js", "editor.js"),
                          describe="Every number in Gold Rush's rules as a form: change one and see what it does to prices, loans, tolls and water.")

    def missing(self):
        """The public site's page for an address that is not there."""
        body = """
<h1>No such page</h1>
<p class="lede">There is nothing at this address. The pages of this site are listed along the top, and the <a href="index.html">overview</a> is the place to start.</p>
"""
        return self.shell("404.html", "No such page", body, "")

    def all(self):
        return {"config-editor.html": self.editor(), "index.html": self.index(), "map.html": self.map(), "towns.html": self.towns(), "market.html": self.market(),
                "trains.html": self.trains(), "industry.html": self.industry(), "books.html": self.books(), "art.html": self.art(),
                "code.html": self.code(), "changelog.html": self.changelog()}
