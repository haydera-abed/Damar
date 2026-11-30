#!/usr/bin/env python3
"""تنزيل خامات الأرض والمواد من Poly Haven (رخصة CC0 — ملكية عامة).

الاستخدام:  python3 tools/fetch_textures.py [--res 1k]
تُحفظ في assets/textures/<name>/{diff,nor,arm}.jpg
الدقة 1k مناسبة للهاتف وتبقي حجم APK صغيراً.
"""
import argparse
import json
import os
import urllib.request

API = "https://api.polyhaven.com/files/"
ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "assets", "textures")

TEXTURES = [
    "gravelly_sand",      # الأرض الأساسية
    "dry_ground_01",      # بقع أرض جافة
    "rocky_trail",        # الطرق الترابية
    "rock_boulder_dry",   # الصخور والتلال
    "burned_ground_01",   # آثار الانفجارات
    "metal_plate",        # المركبات والمعدن
    "corrugated_iron",    # أسقف المباني
    "concrete_wall_008",  # جدران المباني
    "snow_field_aerial",  # خريطة الجبال المثلجة
    "aerial_grass_rock",  # عشب الواحة
    "asphalt_02",         # شوارع المدينة
    "forest_ground_04",   # أرض الغابة
    "sparse_grass",       # المراعي الخضراء
    "aerial_sand",        # كثبان الصحراء الكبرى
    "muddy_tracks",       # طرق الغابة الموحلة
    "snow_02",            # ثلج الجبال
    "mossy_rock",         # صخور الغابة
]
MAPS = {"diff": "Diffuse", "nor": "nor_gl", "arm": "arm"}
# الأرض لا تحتاج خريطة الخشونة؛ المواد (معدن، خرسانة، صفيح) تحتاج الثلاث
FULL = {"metal_plate", "corrugated_iron", "concrete_wall_008"}
DIFF_ONLY = {"dry_ground_01", "burned_ground_01"}
HEADERS = {"User-Agent": "Mozilla/5.0 (compatible; texture-fetch)"}


def get(url: str) -> bytes:
    return urllib.request.urlopen(urllib.request.Request(url, headers=HEADERS)).read()


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--res", default="1k")
    args = ap.parse_args()
    for name in TEXTURES:
        info = json.loads(get(API + name))
        out = os.path.join(ROOT, name)
        os.makedirs(out, exist_ok=True)
        maps = MAPS if name in FULL else ({"diff": "Diffuse"} if name in DIFF_ONLY else {"diff": "Diffuse", "nor": "nor_gl"})
        for short, key in maps.items():
            url = info[key][args.res]["jpg"]["url"]
            dst = os.path.join(out, short + ".jpg")
            if not os.path.exists(dst):
                with open(dst, "wb") as f:
                    f.write(get(url))
            print(name, short, os.path.getsize(dst) // 1024, "KB")


if __name__ == "__main__":
    main()
