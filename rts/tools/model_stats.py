#!/usr/bin/env python3
"""يقيس متوسط سطوع وتشبّع ألوان خامة كل نموذج GLB (لتوحيد الأسلوب الفني).

الاستخدام:  python3 tools/model_stats.py assets/units/*.glb ...
يطبع: الاسم، السطوع، التشبّع
"""
import colorsys
import io
import json
import os
import struct
import sys

from PIL import Image


def stats(path: str):
    data = open(path, "rb").read()
    jlen = struct.unpack_from("<I", data, 12)[0]
    j = json.loads(data[20:20 + jlen])
    boff = 20 + jlen
    binb = data[boff + 8:]
    mats = j.get("materials", [])
    tex_ids = set()
    for m in mats:
        pbr = m.get("pbrMetallicRoughness", {})
        if "baseColorTexture" in pbr:
            tex_ids.add(j["textures"][pbr["baseColorTexture"]["index"]]["source"])
    lum = sat = n = 0.0
    for i in tex_ids:
        img = j["images"][i]
        v = j["bufferViews"][img["bufferView"]]
        raw = binb[v.get("byteOffset", 0):v.get("byteOffset", 0) + v["byteLength"]]
        im = Image.open(io.BytesIO(raw)).convert("RGBA").resize((64, 64))
        for r, g, b, a in im.getdata():
            if a < 128:
                continue
            h, l, s = colorsys.rgb_to_hls(r / 255, g / 255, b / 255)
            lum += 0.3 * r / 255 + 0.59 * g / 255 + 0.11 * b / 255
            sat += s
            n += 1
    return (lum / n, sat / n) if n else (0.5, 0.0)


# أهداف الأسلوب الموحّد: الوحدات أغمق قليلاً من المباني
TARGET_L = {"units": 0.34, "buildings": 0.40, "map": 0.42}
TARGET_S = 0.17


def gd_table(paths) -> str:
    """جدول GDScript: النوع -> [مضاعف السطوع، مضاعف التشبّع] (تصحيح جزئي حتى لا تتشابه النماذج تماماً)"""
    out = ["class_name ModelStyle", "extends RefCounted",
           "## مولَّد بـ tools/model_stats.py --gd: تصحيح سطوع وتشبّع كل نموذج ليبدو الجميع من عالم واحد", "",
           "const K := {"]
    for p in paths:
        l, s = stats(p)
        group = os.path.basename(os.path.dirname(p))
        b = max(0.72, min(1.35, (TARGET_L.get(group, 0.38) / max(l, 0.05)) ** 0.65))
        sk = max(0.7, min(1.35, (TARGET_S / max(s, 0.02)) ** 0.45))
        out.append('\t"%s": [%.2f, %.2f],' % (os.path.basename(p)[:-4], b, sk))
    out += ["}", "", "", "static func bright(kind: String) -> float:", "\treturn K.get(kind, [1.0, 1.0])[0]", "", "",
            "static func sat(kind: String) -> float:", "\treturn K.get(kind, [1.0, 1.0])[1]", ""]
    return "\n".join(out)


if __name__ == "__main__":
    args = sys.argv[1:]
    if args and args[0] == "--gd":
        print(gd_table(args[1:]))
    else:
        for p in args:
            l, s = stats(p)
            print("%s %.3f %.3f" % (os.path.basename(p)[:-4], l, s))
