#!/usr/bin/env python3
"""Builds the North America map data for Gold Rush.

Reads Natural Earth 1:50m land, lakes and rivers (public domain, in art/mapsrc/), projects them
with an Albers equal-area conic at 1 tile = 1 km, and writes scripts/mapdata.lua:
  - land: for every row of tiles, the runs of land
  - mountains: the same on a coarse grid, from the ranges listed below
The gold field (the Mother Lode, east of Sacramento) is tile (0, 0).
Usage: python3 art/make_map.py [preview.png]
"""
import json, math, os, re, sys
import cairo

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC = os.path.join(ROOT, "art", "mapsrc")

R = 6371.0
P1, P2, P0, L0 = (math.radians(v) for v in (20.0, 60.0, 40.0, -100.0))
N = (math.sin(P1) + math.sin(P2)) / 2
CC = math.cos(P1) ** 2 + 2 * N * math.sin(P1)
RHO0 = R * math.sqrt(CC - 2 * N * math.sin(P0)) / N
ORIGIN = (38.73, -120.40)   # lat, lon of the gold field
MOUNTAIN_CELL = 8


def albers(lat, lon):
    rho = R * math.sqrt(max(0.0, CC - 2 * N * math.sin(math.radians(lat)))) / N
    th = N * (math.radians(lon) - L0)
    return rho * math.sin(th), RHO0 - rho * math.cos(th)


OX, OY = albers(*ORIGIN)


def tile(lat, lon):
    x, y = albers(lat, lon)
    return x - OX, -(y - OY)


# Canvas, in tiles.
X0 = int(tile(60, -168)[0]) - 150
X1 = int(tile(47, -52)[0]) + 100
Y0 = int(tile(73, -100)[1]) - 20
Y1 = int(tile(7.5, -80)[1]) + 40
W, H = X1 - X0, Y1 - Y0

# Mountain ranges: (half-width in km, [(lat, lon), ...]).
RANGES = [
    (35, [(40.3, -121.3), (39.3, -120.3), (38.5, -119.9), (37.7, -119.2), (36.6, -118.4), (35.6, -118.2)]),      # Sierra Nevada
    (35, [(49.0, -121.3), (47.5, -121.3), (46.2, -121.7), (44.5, -121.9), (43.0, -122.1), (41.4, -122.2), (40.5, -121.6)]),  # Cascades
    (18, [(41.5, -123.6), (40.0, -123.3), (38.9, -122.9)]),                                                    # Coast Ranges, north
    (20, [(36.8, -121.5), (35.5, -120.8), (34.7, -119.7)]),                                                    # Coast Ranges, south
    (20, [(34.4, -119.0), (34.3, -117.5), (34.1, -116.8), (33.3, -116.6), (32.5, -116.2)]),                      # Transverse and Peninsular
    (20, [(32.0, -116.0), (30.0, -115.3), (27.5, -113.2), (25.0, -111.3)]),                                      # Baja California
    (25, [(47.8, -123.7), (47.6, -123.3)]),                                                                    # Olympics
    (20, [(49.6, -125.6), (50.3, -127.0)]),                                                                    # Vancouver Island
    (60, [(49.5, -123.0), (51.5, -125.5), (54.0, -129.0), (57.0, -132.5), (59.5, -135.5), (60.5, -139.0), (61.0, -142.5)]),  # Coast Mountains
    (30, [(61.0, -146.0), (60.7, -149.0)]),                                                                    # Chugach
    (50, [(61.5, -153.0), (62.8, -151.0), (63.3, -147.0), (63.0, -144.0)]),                                      # Alaska Range
    (60, [(68.0, -161.0), (68.2, -152.0), (68.5, -145.0), (68.5, -141.0)]),                                      # Brooks Range
    (70, [(61.0, -126.0), (63.0, -128.5), (65.0, -131.0)]),                                                    # Mackenzie Mountains
    (70, [(59.0, -126.0), (56.0, -123.0), (53.5, -119.0), (51.5, -116.2), (49.5, -114.5)]),                      # Canadian Rockies
    (80, [(49.5, -114.5), (47.5, -113.5), (46.0, -113.0), (44.8, -111.5), (43.5, -110.5)]),                      # Northern Rockies
    (70, [(47.5, -115.8), (46.0, -115.0), (44.8, -114.8), (43.8, -114.5)]),                                      # Bitterroots
    (45, [(43.5, -110.5), (42.5, -109.2)]),                                                                    # Wind River
    (25, [(44.9, -107.5), (43.8, -107.0)]),                                                                    # Bighorns
    (22, [(44.4, -103.9), (43.7, -103.6)]),                                                                    # Black Hills
    (75, [(41.0, -106.3), (40.3, -105.8), (39.3, -106.0), (38.3, -106.3), (37.3, -106.8), (36.2, -105.6), (35.6, -105.6)]),  # Southern Rockies
    (25, [(41.8, -111.6), (40.6, -111.6), (39.5, -111.4), (38.2, -112.2)]),                                      # Wasatch
    (25, [(40.8, -111.0), (40.8, -109.5)]),                                                                    # Uintas
    (12, [(40.6, -115.4), (40.0, -115.6)]),                                                                    # Ruby Mountains
    (12, [(39.5, -117.1), (38.8, -117.3)]),                                                                    # Toiyabe Range
    (12, [(37.8, -118.3), (37.3, -118.2)]),                                                                    # White Mountains
    (35, [(35.2, -112.2), (34.3, -111.0), (33.8, -109.5), (33.4, -108.6)]),                                      # Mogollon Rim
    (70, [(31.0, -108.8), (28.5, -107.8), (26.0, -106.8), (23.5, -105.2), (21.5, -104.0)]),                      # Sierra Madre Occidental
    (45, [(27.0, -101.5), (25.0, -100.3), (23.0, -99.5), (20.5, -98.3), (19.2, -97.2)]),                         # Sierra Madre Oriental
    (40, [(19.5, -103.5), (19.3, -100.0), (19.2, -97.5)]),                                                     # Trans-Mexican belt
    (40, [(18.3, -102.0), (17.2, -99.0), (16.5, -96.5)]),                                                      # Sierra Madre del Sur
    (40, [(16.5, -93.0), (15.2, -91.2), (14.5, -89.5)]),                                                       # Chiapas highlands
    (55, [(34.0, -85.5), (35.2, -84.0), (36.0, -82.5), (37.3, -81.0), (38.5, -79.8), (39.7, -78.6), (40.7, -77.5), (41.5, -76.0)]),  # Appalachians
    (30, [(42.3, -74.6), (42.0, -74.2)]),                                                                      # Catskills
    (45, [(44.3, -74.4), (43.9, -74.0)]),                                                                      # Adirondacks
    (35, [(43.0, -72.9), (44.3, -71.5), (45.5, -70.3), (46.2, -68.9)]),                                          # Green and White Mountains
    (30, [(48.5, -67.0), (48.9, -65.5)]),                                                                      # Gaspe
    (40, [(46.5, -75.0), (47.5, -71.5)]),                                                                      # Laurentians
    (30, [(58.5, -64.0), (59.8, -64.3)]),                                                                      # Torngats
    (40, [(36.2, -93.5), (37.0, -92.0), (37.5, -91.0)]),                                                       # Ozarks
    (25, [(34.6, -95.0), (34.6, -93.2)]),                                                                      # Ouachitas
    (50, [(60.5, -140.0), (60.8, -143.0)]),                                                                    # St Elias
]


def bbox(coords):
    lons = [p[0] for ring in coords for p in ring]
    lats = [p[1] for ring in coords for p in ring]
    return min(lons), max(lons), min(lats), max(lats)


def wanted(coords):
    lo0, lo1, la0, la1 = bbox(coords)
    if lo1 > -30 or lo0 > -50 or lo1 < -180 or la1 < 5:
        return False                       # Eurasia, Africa, Greenland, Iceland, the far south
    if lo1 < -140 and la1 < 50:
        return False                       # Hawaii and other Pacific islands
    return True


def path(c, ring):
    first = True
    for lon, lat in ring:
        x, y = tile(lat, lon)
        if first:
            c.move_to(x - X0, y - Y0); first = False
        else:
            c.line_to(x - X0, y - Y0)


def polygons(feature):
    g = feature["geometry"]
    return [g["coordinates"]] if g["type"] == "Polygon" else g["coordinates"]


def rasterize():
    surf = cairo.ImageSurface(cairo.FORMAT_A8, W, H)
    c = cairo.Context(surf)
    c.set_antialias(cairo.ANTIALIAS_NONE)
    c.set_fill_rule(cairo.FILL_RULE_EVEN_ODD)
    land = json.load(open(os.path.join(SRC, "ne_50m_land.geojson")))
    c.set_source_rgba(0, 0, 0, 1)
    for f in land["features"]:
        for poly in polygons(f):
            if wanted(poly):
                for ring in poly:
                    path(c, ring); c.close_path()
                c.fill()
    c.set_operator(cairo.OPERATOR_CLEAR)
    lakes = json.load(open(os.path.join(SRC, "ne_50m_lakes.geojson")))
    for f in lakes["features"]:
        for poly in polygons(f):
            lo0, lo1, la0, la1 = bbox(poly)
            if lo1 < -30 and lo0 > -180 and la1 > 5:
                for ring in poly:
                    path(c, ring); c.close_path()
                c.fill()
    rivers = json.load(open(os.path.join(SRC, "ne_50m_rivers_lake_centerlines.geojson")))
    c.set_line_cap(cairo.LINE_CAP_ROUND)
    c.set_line_join(cairo.LINE_JOIN_ROUND)
    for f in rivers["features"]:
        g = f["geometry"]
        if not g:
            continue
        rank = f["properties"].get("scalerank") or 6
        lines = g["coordinates"] if g["type"] == "MultiLineString" else [g["coordinates"]]
        for line in lines:
            lons = [p[0] for p in line]
            if max(lons) > -30 or min(lons) < -180:
                continue
            path(c, line)
            c.set_line_width(5 if rank <= 2 else 4 if rank <= 4 else 3)
            c.stroke()
    surf.flush()
    return surf


def mountains():
    mw, mh = W // MOUNTAIN_CELL + 1, H // MOUNTAIN_CELL + 1
    surf = cairo.ImageSurface(cairo.FORMAT_A8, mw, mh)
    c = cairo.Context(surf)
    c.set_antialias(cairo.ANTIALIAS_NONE)
    c.set_line_cap(cairo.LINE_CAP_ROUND)
    c.set_line_join(cairo.LINE_JOIN_ROUND)
    c.set_source_rgba(0, 0, 0, 1)
    for half, pts in RANGES:
        first = True
        for lat, lon in pts:
            x, y = tile(lat, lon)
            px, py = (x - X0) / MOUNTAIN_CELL, (y - Y0) / MOUNTAIN_CELL
            if first:
                c.move_to(px, py); first = False
            else:
                c.line_to(px, py)
        c.set_line_width(2 * half / MOUNTAIN_CELL)
        c.stroke()
    surf.flush()
    return surf


def runs(surf):
    """For each row, the [start, end) column runs of set pixels."""
    w, h, stride = surf.get_width(), surf.get_height(), surf.get_stride()
    data = bytes(surf.get_data())
    pat = re.compile(b"[^\x00]+")
    return [[(m.start(), m.end()) for m in pat.finditer(data[y * stride:y * stride + w])] for y in range(h)]


def lua_rows(rows):
    out = []
    for r in rows:
        out.append("{" + ",".join(f"{a},{b}" for a, b in r) + "}")
    return "{\n" + ",\n".join(out) + "\n}"


def main():
    land = rasterize()
    land_rows = runs(land)
    mtn = mountains()
    mtn_rows = runs(mtn)
    with open(os.path.join(ROOT, "scripts", "mapdata.lua"), "w") as f:
        f.write("-- Generated by art/make_map.py from Natural Earth data (public domain). Do not edit by hand.\n")
        f.write("-- Each row lists its runs of land as start,end pairs (end exclusive), counted from x0.\n")
        f.write("return {\n")
        f.write(f"  x0 = {X0}, y0 = {Y0}, width = {W}, height = {H},\n")
        f.write(f"  projection = {{radius = {R}, n = {N!r}, c = {CC!r}, rho0 = {RHO0!r}, lon0 = {math.degrees(L0)!r}, ox = {OX!r}, oy = {OY!r}}},\n")
        f.write(f"  land = {lua_rows(land_rows)},\n")
        f.write(f"  mountain_cell = {MOUNTAIN_CELL},\n")
        f.write(f"  mountains = {lua_rows(mtn_rows)},\n")
        f.write("}\n")
    n_runs = sum(len(r) for r in land_rows)
    print(f"map {W} x {H} tiles, x {X0}..{X1}, y {Y0}..{Y1}; {n_runs} land runs; origin at pixel {-X0},{-Y0}")
    if len(sys.argv) > 1:
        from PIL import Image
        im = Image.frombuffer("L", (W, H), bytes(land.get_data()), "raw", "L", land.get_stride(), 1)
        m = Image.frombuffer("L", (mtn.get_width(), mtn.get_height()), bytes(mtn.get_data()), "raw", "L", mtn.get_stride(), 1).resize((W, H))
        rgb = Image.merge("RGB", (
            Image.eval(im, lambda v: 90 if v else 40),
            Image.eval(im, lambda v: 120 if v else 70),
            Image.eval(im, lambda v: 60 if v else 120)))
        brown = Image.new("RGB", (W, H), (150, 120, 90))
        mask = Image.composite(m, Image.new("L", (W, H), 0), im)
        rgb = Image.composite(brown, rgb, mask)
        scale = int(os.environ.get("SCALE", "6"))
        crop = os.environ.get("CROP")
        if crop:
            cx, cy, r = (int(v) for v in crop.split(","))
            rgb = rgb.crop((cx - X0 - r, cy - Y0 - r, cx - X0 + r, cy - Y0 + r))
        else:
            rgb = rgb.resize((W // scale, H // scale), Image.LANCZOS)
        rgb.save(sys.argv[1])


if __name__ == "__main__":
    main()
