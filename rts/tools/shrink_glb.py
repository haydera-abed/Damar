#!/usr/bin/env python3
"""يصغّر الخامات المضمّنة في ملف GLB (مثلاً 2048 -> 1024) لتخفيف حجم اللعبة على الهاتف.

الاستخدام:  python3 tools/shrink_glb.py model.glb [--max 1024] [--quality 85]
يعدّل الملف في مكانه. يحتاج مكتبة Pillow.
"""
import argparse
import io
import json
import struct

from PIL import Image


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("path")
    ap.add_argument("--max", type=int, default=1024)
    ap.add_argument("--quality", type=int, default=85)
    ap.add_argument("--jpeg-all", action="store_true", help="حوّل كل الخامات إلى JPEG حتى ذات قناة الشفافية")
    a = ap.parse_args()
    data = open(a.path, "rb").read()
    jlen = struct.unpack_from("<I", data, 12)[0]
    j = json.loads(data[20:20 + jlen])
    boff = 20 + jlen
    blen = struct.unpack_from("<I", data, boff)[0]
    binb = data[boff + 8:boff + 8 + blen]
    views = j["bufferViews"]
    image_views = {img["bufferView"]: img for img in j.get("images", []) if "bufferView" in img}
    new_bin = bytearray()
    for i, v in enumerate(views):
        chunk = binb[v.get("byteOffset", 0):v.get("byteOffset", 0) + v["byteLength"]]
        if i in image_views:
            im = Image.open(io.BytesIO(chunk))
            if max(im.size) > a.max:
                im.thumbnail((a.max, a.max), Image.LANCZOS)
            out = io.BytesIO()
            if not a.jpeg_all and im.mode in ("RGBA", "LA") and image_views[i].get("mimeType") == "image/png":
                im.save(out, "PNG", optimize=True)
            else:
                im.convert("RGB").save(out, "JPEG", quality=a.quality)
                image_views[i]["mimeType"] = "image/jpeg"
            chunk = out.getvalue()
        while len(new_bin) % 4:
            new_bin.append(0)
        v["byteOffset"] = len(new_bin)
        v["byteLength"] = len(chunk)
        new_bin += chunk
    while len(new_bin) % 4:
        new_bin.append(0)
    j["buffers"][0]["byteLength"] = len(new_bin)
    js = json.dumps(j, separators=(",", ":")).encode()
    while len(js) % 4:
        js += b" "
    total = 12 + 8 + len(js) + 8 + len(new_bin)
    with open(a.path, "wb") as f:
        f.write(struct.pack("<III", 0x46546C67, 2, total))
        f.write(struct.pack("<II", len(js), 0x4E4F534A) + js)
        f.write(struct.pack("<II", len(new_bin), 0x004E4942) + bytes(new_bin))
    print(a.path, "->", total // 1024, "KB")


if __name__ == "__main__":
    main()
