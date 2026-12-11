#!/usr/bin/env python3
"""Writes the documentation in docs/ from the mod itself, and checks that everything written by
hand still agrees with the mod.

  python3 tools/make_docs.py            make docs/ again: pages, pictures, the tuning editor
  python3 tools/make_docs.py --fix      the same, and correct stale figures in the hand-written texts
  python3 tools/make_docs.py --check [results.log]
                                        change nothing; say whether docs/ is current and whether
                                        every quoted figure agrees. Exit status 1 if not. With a
                                        test run's results.log, PASS/FAIL lines are added to it.

What goes in: scripts/config.lua and the other Lua tables (read with luajit), the prototypes and
names as the game loads them (a headless Factorio, about fifteen seconds), the sprites, info.json,
changelog.txt. What comes out: docs/*.html, docs/img/, docs/data/facts.json. Nothing in docs/ is
loaded by the game or packaged. The pieces are in tools/docs/.

The same run writes site/: the same pages for players, to go online as the mod's homepage. Its
overview is a front page, and what only makes sense with this folder to hand (the tests, the
release steps, the list of cross-checks) is left out. site/ is a folder of plain files that any
web host will serve; "homepage" in info.json is the address it is served at.

Making the pages needs luajit, Factorio (FACTORIO=/path if it is not the Steam install) and
Python with Pillow. --check needs only Python.
"""
import json
import os
import shutil
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "docs"))

import facts as F          # noqa: E402
import sync                # noqa: E402

ROOT = F.ROOT
DOCS = os.path.join(ROOT, "docs")
SITE = os.path.join(ROOT, "site")
STATIC = os.path.join(HERE, "docs", "static")


def check(log):
    """Fast, and safe to run anywhere: reads files and compares."""
    lines = []
    stale = sync.stale(DOCS, SITE)
    lines.append(("docs: the pages in docs/ and site/ are current", not stale, "; ".join(stale) + ("; run python3 tools/make_docs.py" if stale else "")))
    path = os.path.join(DOCS, "data", "facts.json")
    if os.path.exists(path):
        result = sync.check(json.load(open(path, encoding="utf-8")))
        bad = [f'{c["file"]}: {c["text"]}' for c in result["claims"] if not c["ok"]]
        lines.append(("docs: figures quoted in the hand-written texts agree with the mod", not bad,
                      " | ".join(bad) if bad else f'{len(result["claims"])} figures'))
        lines.append(("docs: changelog.txt is in the game's format", not result["problems"], " | ".join(result["problems"])))
    for name, ok, detail in lines:
        if not ok or not log:
            print(f"{'PASS' if ok else 'FAIL'} {name} {detail}".rstrip())
    if log:
        with open(log, "a", encoding="utf-8") as f:
            for name, ok, detail in lines:
                f.write(f"{'PASS' if ok else 'FAIL'} {name} {detail}".rstrip() + "\n")
    return all(ok for _, ok, _ in lines)


def selftest():
    """Open the tuning editor in a headless browser and let it try itself: read both files, make
    an edit, save it. The page is served from this machine for the moment, because a browser lets
    a page opened straight from disk do less. Returns its PASS and FAIL lines, or None where there
    is no Chrome to try it in."""
    import functools
    import http.server
    import tempfile
    import threading
    chrome = shutil.which("google-chrome") or shutil.which("chromium") or shutil.which("chromium-browser")
    if not chrome:
        return None
    told = threading.Event()
    result = []

    class Handler(http.server.SimpleHTTPRequestHandler):
        def log_message(self, *args):
            pass

        def do_POST(self):
            result.append(self.rfile.read(int(self.headers.get("Content-Length", 0))).decode("utf-8", "replace"))
            self.send_response(204)
            self.end_headers()
            told.set()

    server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), functools.partial(Handler, directory=DOCS))
    threading.Thread(target=server.serve_forever, daemon=True).start()
    profile = tempfile.mkdtemp(prefix="goldrush-docs-chrome-")
    url = f"http://127.0.0.1:{server.server_address[1]}/config-editor.html#selftest"
    browser = subprocess.Popen([chrome, "--headless=new", "--disable-gpu", "--no-first-run", "--user-data-dir=" + profile, url],
                               stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    try:
        told.wait(60)
    finally:
        browser.terminate()
        try:
            browser.wait(10)
        except subprocess.TimeoutExpired:
            browser.kill()
        server.shutdown()
        shutil.rmtree(profile, ignore_errors=True)
    if not result:
        return ["FAIL the tuning editor did not start in the browser"]
    lines = result[0].split("\n")
    if not any("Save writes the file in place" in line for line in lines):
        lines.append("FAIL the tuning editor could not try saving: " + " ".join(l for l in lines if l.startswith("NOTE")))
    return lines


def write_site(facts, made, status):
    """site/: the public pages. Everything in it is written here; whatever else is found there is
    removed, except dot-files, which belong to whatever puts the folder online."""
    import pages
    written = set()

    def put(rel, text=None, source=None):
        path = os.path.join(SITE, rel)
        os.makedirs(os.path.dirname(path), exist_ok=True)
        if source:
            shutil.copyfile(source, path)
        else:
            with open(path, "w", encoding="utf-8") as f:
                f.write(text)
        written.add(rel)

    public = pages.Pages(facts, made, status, public=True)
    for name, text in public.all().items():
        put(name, text)
    put("404.html", public.missing())
    for rel in sorted(set(made.values())):
        put(rel, source=os.path.join(DOCS, rel))
    for name in sorted(os.listdir(STATIC)):
        put(name, source=os.path.join(STATIC, name))
    put(os.path.join("data", "facts.json"), source=os.path.join(DOCS, "data", "facts.json"))
    for folder, dirs, names in os.walk(SITE):
        dirs[:] = [d for d in dirs if not d.startswith(".")]
        for name in names:
            rel = os.path.relpath(os.path.join(folder, name), SITE)
            if rel not in written and not name.startswith("."):
                os.remove(os.path.join(folder, name))
                print("removed", os.path.join("site", rel))
    return written


def build(fix):
    import images
    import pages
    print("reading the mod (luajit, then a headless Factorio) …")
    facts = F.gather()
    status = sync.check(facts, fix=fix)

    old = set()
    manifest_path = os.path.join(DOCS, "data", "manifest.json")
    if os.path.exists(manifest_path):
        old = set(json.load(open(manifest_path, encoding="utf-8"))["outputs"])
    print("drawing the map, the towns and the rolling stock …")
    made = images.export(facts, DOCS)
    print("writing the pages …")
    written = set(made.values())
    for name, text in pages.Pages(facts, made, status).all().items():
        with open(os.path.join(DOCS, name), "w", encoding="utf-8") as f:
            f.write(text)
        written.add(name)
    for name in sorted(os.listdir(STATIC)):
        shutil.copyfile(os.path.join(STATIC, name), os.path.join(DOCS, name))
        written.add(name)
    os.makedirs(os.path.join(DOCS, "data"), exist_ok=True)
    with open(os.path.join(DOCS, "data", "facts.json"), "w", encoding="utf-8") as f:
        json.dump(facts, f, indent=1, sort_keys=True, ensure_ascii=False)
        f.write("\n")
    written.add(os.path.join("data", "facts.json"))
    # Pages and pictures of things that no longer exist (a town that was taken out).
    for rel in sorted(old - written):
        path = os.path.join(DOCS, rel)
        if os.path.exists(path):
            os.remove(path)
            print("removed", os.path.join("docs", rel))
    write_site(facts, made, status)
    manifest = {"version": facts["info"]["version"], "inputs": sync.input_hashes(), "outputs": sync.output_hashes(DOCS),
                "site": sync.output_hashes(SITE)}
    with open(manifest_path, "w", encoding="utf-8") as f:
        json.dump(manifest, f, indent=1, sort_keys=True)
        f.write("\n")

    size = sum(os.path.getsize(os.path.join(d, n)) for d, _, names in os.walk(DOCS) for n in names)
    print(f"docs/: {len(manifest['outputs'])} files, {size / 1e6:.1f} MB. Open docs/index.html")
    print(f"site/: {len(manifest['site'])} files, the same pages for players" + (f", to be served at {facts['info']['homepage']}" if facts["info"].get("homepage") else ""))
    problems = [f'{c["file"]}: {c["text"]}' for c in status["claims"] if not c["ok"]] + status["problems"]
    tested = selftest()
    if tested is None:
        print("note: no Chrome found, so the tuning editor was not tried in a browser")
    else:
        problems += [line for line in tested if line.startswith("FAIL")]
        print(f"tuning editor: {sum(1 for line in tested if line.startswith('PASS'))} checks passed in a headless Chrome, saving a file among them")
    if status["fixed"]:
        print(f"corrected {status['fixed']} stale figure{'s' if status['fixed'] != 1 else ''} in the hand-written texts:")
        for c in status["claims"]:
            if "now corrected" in c["text"]:
                print("  " + c["file"] + ": " + c["text"])
    if problems:
        print(f"\n{len(problems)} thing{'s' if len(problems) != 1 else ''} out of step" + ("" if fix else " (python3 tools/make_docs.py --fix corrects stale figures)") + ":")
        for p in problems:
            print("  " + p)
        return False
    print(f"in step: {len(status['claims'])} figures quoted in DESIGN.md, the pitch, the portal text and the game's guide agree with the mod")
    return True


def main():
    args = sys.argv[1:]
    if args and args[0] == "--check":
        sys.exit(0 if check(args[1] if len(args) > 1 else None) else 1)
    if args and args[0] not in ("--fix",):
        sys.exit(__doc__)
    sys.exit(0 if build(fix="--fix" in args) else 1)


if __name__ == "__main__":
    main()
