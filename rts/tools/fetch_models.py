#!/usr/bin/env python3
"""تنزيل مجسمات زينة ساحة المعركة من Poly Haven (CC0) بصيغة glTF.

الاستخدام:  python3 tools/fetch_models.py [--res 1k]
تُحفظ في assets/models/<name>/
"""
import argparse
import json
import os
import urllib.request

API = "https://api.polyhaven.com/files/"
ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "assets", "models")
HEADERS = {"User-Agent": "Mozilla/5.0 (compatible; texture-fetch)"}

MODELS = [
    # خفيفة بما يكفي للهاتف (أقل من 25 ألف مثلث)
    "Barrel_01", "old_military_crate", "wooden_military_crate", "old_tyre",
]


def get(url: str) -> bytes:
    return urllib.request.urlopen(urllib.request.Request(url, headers=HEADERS)).read()


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--res", default="1k")
    args = ap.parse_args()
    for name in MODELS:
        info = json.loads(get(API + name))["gltf"][args.res]["gltf"]
        out = os.path.join(ROOT, name)
        os.makedirs(out, exist_ok=True)
        files = {os.path.basename(info["url"]): info["url"]}
        for rel, inc in info.get("include", {}).items():
            files[rel] = inc["url"]
        for rel, url in files.items():
            dst = os.path.join(out, rel)
            os.makedirs(os.path.dirname(dst), exist_ok=True)
            if not os.path.exists(dst):
                with open(dst, "wb") as f:
                    f.write(get(url))
        print(name, len(files), "files")


if __name__ == "__main__":
    main()
