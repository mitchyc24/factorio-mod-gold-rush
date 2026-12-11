#!/usr/bin/env python3
"""Build the zip the mod portal and the game want: dist/GoldRush_<version>.zip, holding one folder
of that name with only what the game loads. Usage: python3 tools/package.py

Left out on purpose: art/ (the scripts that draw the pictures), tests/, pitch/, tools/, docs/, site/, dist/,
the design notes, and every dot-file (.env holds the mod portal key and must never be shipped).
"""
import json
import os
import subprocess
import sys
import zipfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
FILES = ["info.json", "control.lua", "data.lua", "data-final-fixes.lua", "settings.lua", "thumbnail.png", "changelog.txt", "LICENSE.txt"]
DIRS = ["scripts", "prototypes", "locale", "graphics", "sound"]
KEEP = (".lua", ".cfg", ".png", ".json", ".txt", ".ogg")


def main():
    # A release goes out with its documentation: the pages in docs/ must be current and every
    # figure quoted in DESIGN.md, the pitch and the portal text must agree with the mod.
    if subprocess.run([sys.executable, os.path.join(ROOT, "tools", "make_docs.py"), "--check"]).returncode != 0:
        sys.exit("not packaged: run python3 tools/make_docs.py (add --fix to correct stale figures), then package again")
    info = json.load(open(os.path.join(ROOT, "info.json")))
    top = f"{info['name']}_{info['version']}"
    out = os.path.join(ROOT, "dist", top + ".zip")
    os.makedirs(os.path.dirname(out), exist_ok=True)
    paths = [f for f in FILES if os.path.exists(os.path.join(ROOT, f))]
    for d in DIRS:
        for folder, _, names in os.walk(os.path.join(ROOT, d)):
            for name in sorted(names):
                rel = os.path.relpath(os.path.join(folder, name), ROOT)
                if name.startswith(".") or not name.endswith(KEEP):
                    sys.exit(f"unexpected file, not packaged: {rel}")
                paths.append(rel)
    with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED) as z:
        for rel in sorted(paths):
            z.write(os.path.join(ROOT, rel), f"{top}/{rel}")
    print(f"{out}: {len(paths)} files, {os.path.getsize(out) / 1e6:.1f} MB")


if __name__ == "__main__":
    main()
