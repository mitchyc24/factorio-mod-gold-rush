#!/usr/bin/env python3
"""Upload dist/GoldRush_<version>.zip to the Factorio mod portal.
Usage: python3 tools/publish.py            (asks the portal which case applies)

The key is read from .env (FACTORIO_MOD_API=...) and is never printed. A mod that is not on the
portal yet is published (needs a key with "ModPortal: Publish Mods"); one that is there gets a new
release (needs "ModPortal: Upload Mods"). The description, category and licence are only sent
when the mod is first published.
"""
import json
import os
import sys

import requests

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
PORTAL = "https://mods.factorio.com"


def key():
    for line in open(os.path.join(ROOT, ".env")):
        name, _, value = line.strip().partition("=")
        if name.strip() == "FACTORIO_MOD_API":
            return value.strip().strip('"').strip("'")
    sys.exit("no FACTORIO_MOD_API in .env")


def main():
    info = json.load(open(os.path.join(ROOT, "info.json")))
    name = info["name"]
    path = os.path.join(ROOT, "dist", f"{name}_{info['version']}.zip")
    if not os.path.exists(path):
        sys.exit(f"{path} is missing: run tools/package.py first")
    headers = {"Authorization": "Bearer " + key()}
    exists = requests.get(f"{PORTAL}/api/mods/{name}", timeout=30).status_code == 200
    step = "releases/init_upload" if exists else "init_publish"
    r = requests.post(f"{PORTAL}/api/v2/mods/{step}", data={"mod": name}, headers=headers, timeout=60)
    if not r.ok:
        sys.exit(f"{step} refused: {r.status_code} {r.text}")
    extra = {}
    if not exists:
        extra = {"description": open(os.path.join(ROOT, "tools", "portal-description.md")).read(),
                 "category": "overhaul", "license": "default_mit"}
    with open(path, "rb") as f:
        r = requests.post(r.json()["upload_url"], files={"file": (os.path.basename(path), f)}, data=extra, timeout=600)
    if not r.ok or not r.json().get("success"):
        sys.exit(f"upload refused: {r.status_code} {r.text}")
    print(f"{'new release' if exists else 'published'}: {PORTAL}/mod/{name}  ({os.path.basename(path)})")


if __name__ == "__main__":
    main()
