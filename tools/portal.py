#!/usr/bin/env python3
"""Keep the mod's page on the Factorio mod portal in step with the project, without a new release.

  python3 tools/portal.py show        what the portal has now, and what would change
  python3 tools/portal.py details     send the homepage (info.json), the summary (info.json's
                                      description) and the long description (tools/portal-description.md)
  python3 tools/portal.py pictures    make the gallery pictures and put them on the page, in order

The key is read from .env (FACTORIO_MOD_API=...) and is never printed. These calls need a key with
"ModPortal: Edit Mods". Uploading a release is tools/publish.py, which this does not touch.

The gallery pictures come from site/ and docs/img/, so run tools/make_docs.py first. A picture that
is already on the page is not added twice (the portal names a picture by its contents). Pictures
put there by hand, such as screenshots from the game, are kept, after these.
"""
import json
import os
import shutil
import subprocess
import sys
import tempfile

import requests

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
PORTAL = "https://mods.factorio.com"
GROUND = (107, 106, 58)        # the game's range colour, as in docs.css (--range)
TOWNS = ["san-francisco", "santa-fe", "sacramento"]      # a port, an adobe town and the founding town


def key():
    for line in open(os.path.join(ROOT, ".env")):
        name, _, value = line.strip().partition("=")
        if name.strip() == "FACTORIO_MOD_API":
            return value.strip().strip('"').strip("'")
    sys.exit("no FACTORIO_MOD_API in .env")


def info():
    return json.load(open(os.path.join(ROOT, "info.json"), encoding="utf-8"))


def live(name):
    # The portal keeps an answer for fifteen minutes; a query it has not seen gets a fresh one.
    r = requests.get(f"{PORTAL}/api/mods/{name}/full", params={"fresh": os.urandom(6).hex()}, timeout=30)
    if not r.ok:
        sys.exit(f"{name} is not on the portal: {r.status_code}")
    return r.json()


def wanted():
    i = info()
    return {"homepage": i.get("homepage", ""), "summary": i["description"],
            "description": open(os.path.join(ROOT, "tools", "portal-description.md"), encoding="utf-8").read().strip()}


def post(path, data):
    r = requests.post(f"{PORTAL}/api/v2/mods/{path}", data=data, headers={"Authorization": "Bearer " + key()}, timeout=60)
    try:
        answer = r.json()
    except ValueError:
        sys.exit(f"{path} refused: {r.status_code} {r.text[:200]}")
    if not r.ok or answer.get("error"):
        hint = ' (the key in .env needs the "ModPortal: Edit Mods" usage: factorio.com/profile)' if answer.get("error") in ("Forbidden", "InvalidApiKey") else ""
        sys.exit(f"{path} refused: {answer.get('error')} {answer.get('message', '')}{hint}")
    return answer


def differences(name):
    now, want = live(name), wanted()
    return {k: v for k, v in want.items() if (now.get(k) or "").strip() != v}, now


def show():
    name = info()["name"]
    diff, now = differences(name)
    print(f"{PORTAL}/mod/{name}: homepage {now.get('homepage') or '(none)'}, {len(now.get('images') or [])} pictures, "
          f"releases {', '.join(r['version'] for r in now['releases'])}")
    for k, v in diff.items():
        print(f"  {k} differs: the portal has {len(now.get(k) or '')} characters, the project {len(v)}")
    if not diff:
        print("  homepage, summary and description agree with the project")


def details():
    name = info()["name"]
    diff, _ = differences(name)
    if not diff:
        print("nothing to send: homepage, summary and description already agree")
        return
    post("edit_details", dict(diff, mod=name))
    left, _ = differences(name)
    if left:
        sys.exit("sent, but the portal still differs in: " + ", ".join(left))
    print(f"updated on {PORTAL}/mod/{name}: " + ", ".join(diff))


def rolling_picture(out):
    """The four engines over the three cars and the tender, each with its name."""
    from PIL import Image, ImageDraw, ImageFont
    facts = json.load(open(os.path.join(ROOT, "docs", "data", "facts.json"), encoding="utf-8"))
    rows = [[(e["name"], e["art"]) for e in facts["engines"]],
            [(c["name"], c["art"]) for c in facts["cars"]] + [(facts["names"].get("gr-tender", "Tender"), "tender")]]
    try:        # whichever bold serif this machine has
        found = subprocess.run(["fc-match", "-f", "%{file}", "serif:bold"], capture_output=True, text=True).stdout.strip()
        font = ImageFont.truetype(found, 24)
    except OSError:
        font = ImageFont.load_default(24)
    cell_w, cell_h, pad = 440, 250, 30
    sheet = Image.new("RGB", (pad * 2 + cell_w * 4, pad * 2 + cell_h * 2), GROUND)
    draw = ImageDraw.Draw(sheet)
    for r, row in enumerate(rows):
        for c, (name, art) in enumerate(row):
            im = Image.open(os.path.join(ROOT, "docs", "img", "rolling", art + ".png")).convert("RGBA")
            x, y = pad + c * cell_w, pad + r * cell_h
            sheet.paste(im, (x + (cell_w - im.width) // 2, y + 190 - im.height), im)
            draw.text((x + cell_w // 2, y + 206), name.split(" (")[0], font=font, fill=(251, 246, 226), anchor="ma")
    sheet.save(out)


def front_picture(out):
    """The top of the homepage, as a browser draws it. None where there is no Chrome."""
    chrome = shutil.which("google-chrome") or shutil.which("chromium") or shutil.which("chromium-browser")
    page = os.path.join(ROOT, "site", "index.html")
    if not chrome or not os.path.exists(page):
        return None
    profile = tempfile.mkdtemp(prefix="goldrush-portal-chrome-")
    try:
        subprocess.run([chrome, "--headless=new", "--disable-gpu", "--hide-scrollbars", "--no-first-run", "--user-data-dir=" + profile,
                        "--window-size=1280,828", "--virtual-time-budget=8000", "--screenshot=" + out, "file://" + page],
                       stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=120)
    finally:
        shutil.rmtree(profile, ignore_errors=True)
    return out if os.path.exists(out) else None


def pictures():
    name = info()["name"]
    img = os.path.join(ROOT, "docs", "img")
    work = tempfile.mkdtemp(prefix="goldrush-portal-")
    try:
        files = []
        front = front_picture(os.path.join(work, "front.png"))
        if front:
            files.append(front)
        files.append(os.path.join(img, "map-labelled.png"))
        files += [os.path.join(img, "towns", t + ".jpg") for t in TOWNS]
        rolling_picture(os.path.join(work, "rolling.png"))
        files += [os.path.join(work, "rolling.png"), os.path.join(img, "buildings-sheet.png")]
        missing = [f for f in files if not os.path.exists(f)]
        if missing:
            sys.exit("missing, run python3 tools/make_docs.py first: " + ", ".join(os.path.relpath(f, ROOT) for f in missing))
        ids = []
        for path in files:
            url = post("images/add", {"mod": name})["upload_url"]
            with open(path, "rb") as f:
                r = requests.post(url, files={"image": (os.path.basename(path), f)}, timeout=300)
            answer = r.json() if r.headers.get("content-type", "").startswith("application/json") else {}
            if not r.ok or not answer.get("id"):
                sys.exit(f"{os.path.basename(path)} refused: {r.status_code} {answer.get('error', '')} {answer.get('message', r.text[:200])}")
            ids.append(answer["id"])
            print(f"  added {os.path.basename(path)}")
        kept = [i["id"] for i in live(name).get("images") or [] if i["id"] not in ids]
        order = list(dict.fromkeys(ids)) + kept
        answer = post("images/edit", {"mod": name, "images": ",".join(order)})
        print(f"{PORTAL}/mod/{name} now shows {len(answer.get('images', order))} pictures" + (f", {len(kept)} of them there before" if kept else ""))
    finally:
        shutil.rmtree(work, ignore_errors=True)


def main():
    todo = {"show": show, "details": details, "pictures": pictures}.get(sys.argv[1] if len(sys.argv) == 2 else "")
    if not todo:
        sys.exit(__doc__)
    todo()


if __name__ == "__main__":
    main()
