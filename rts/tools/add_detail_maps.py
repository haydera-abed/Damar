#!/usr/bin/env python3
"""يضيف خرائط تفاصيل السطح لنموذج GLB من خامة لونه:
- خريطة نتوءات (Normal map): من تباين السطوع المحلي، تُظهر الحواف والمسامير والخدوش مع الضوء.
- خريطة لمعان (Roughness): المناطق الناعمة أكثر لمعاناً قليلاً من المتسخة والمخدوشة.

الاستخدام:  python3 tools/add_detail_maps.py model.glb [--size 512] [--strength 2.2]
يعدّل الملف في مكانه، ويتخطى النماذج التي فيها خرائط بالفعل.
"""
import argparse
import io
import json
import struct

import numpy as np
from PIL import Image, ImageFilter


def load_glb(path):
    data = open(path, "rb").read()
    jlen = struct.unpack_from("<I", data, 12)[0]
    j = json.loads(data[20:20 + jlen])
    boff = 20 + jlen
    blen = struct.unpack_from("<I", data, boff)[0]
    return j, bytearray(data[boff + 8:boff + 8 + blen])


def save_glb(path, j, binb):
    while len(binb) % 4:
        binb.append(0)
    j["buffers"][0]["byteLength"] = len(binb)
    jb = json.dumps(j, separators=(",", ":")).encode()
    while len(jb) % 4:
        jb += b" "
    total = 12 + 8 + len(jb) + 8 + len(binb)
    with open(path, "wb") as f:
        f.write(struct.pack("<III", 0x46546C67, 2, total))
        f.write(struct.pack("<II", len(jb), 0x4E4F534A) + jb)
        f.write(struct.pack("<II", len(binb), 0x004E4942) + bytes(binb))


def detail_maps(img: Image.Image, size: int, strength: float):
    im = img.convert("RGB").resize((size, size), Image.LANCZOS)
    lum = np.asarray(im.convert("L"), dtype=np.float32) / 255.0
    # تمرير عالٍ: نحذف تدرجات الإضاءة الكبيرة المرسومة في الخامة ونُبقي التفاصيل الصغيرة
    low = np.asarray(Image.fromarray((lum * 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(size / 64)),
                     dtype=np.float32) / 255.0
    h = np.asarray(Image.fromarray(np.clip((lum - low) * 255 + 128, 0, 255).astype(np.uint8))
                   .filter(ImageFilter.GaussianBlur(0.8)), dtype=np.float32) / 255.0
    dx = (np.roll(h, -1, 1) - np.roll(h, 1, 1)) * strength
    dy = (np.roll(h, -1, 0) - np.roll(h, 1, 0)) * strength
    nz = np.ones_like(h)
    n = np.stack([-dx, dy, nz], -1)
    n /= np.linalg.norm(n, axis=-1, keepdims=True)
    normal = Image.fromarray(((n * 0.5 + 0.5) * 255).astype(np.uint8), "RGB")
    # اللمعان: التفاصيل الكثيرة (خدوش، اتساخ) أخشن، والأسطح الملساء ألمع قليلاً
    detail = np.abs(h - 0.5)
    detail = np.asarray(Image.fromarray(np.clip(detail * 4 * 255, 0, 255).astype(np.uint8))
                        .filter(ImageFilter.GaussianBlur(2)), dtype=np.float32) / 255.0
    rough = np.clip(0.62 + detail * 0.35, 0, 1)
    rs = size // 2
    mr = np.zeros((size, size, 3), dtype=np.uint8)
    mr[..., 1] = (rough * 255).astype(np.uint8)
    mr[..., 2] = 0
    mr_img = Image.fromarray(mr, "RGB").resize((rs, rs), Image.LANCZOS)
    return normal, mr_img


def add_image(j, binb, pil: Image.Image, quality: int) -> int:
    buf = io.BytesIO()
    pil.save(buf, "JPEG", quality=quality)
    raw = buf.getvalue()
    while len(binb) % 4:
        binb.append(0)
    j["bufferViews"].append({"buffer": 0, "byteOffset": len(binb), "byteLength": len(raw)})
    binb += raw
    j["images"].append({"bufferView": len(j["bufferViews"]) - 1, "mimeType": "image/jpeg"})
    return len(j["images"]) - 1


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("path")
    ap.add_argument("--size", type=int, default=512)
    ap.add_argument("--strength", type=float, default=2.2)
    a = ap.parse_args()
    j, binb = load_glb(a.path)
    done = {}
    changed = False
    for m in j.get("materials", []):
        if "normalTexture" in m:
            continue
        pbr = m.setdefault("pbrMetallicRoughness", {})
        if "baseColorTexture" not in pbr:
            continue
        tex_i = pbr["baseColorTexture"]["index"]
        src_i = j["textures"][tex_i]["source"]
        if src_i not in done:
            img = j["images"][src_i]
            v = j["bufferViews"][img["bufferView"]]
            raw = bytes(binb[v.get("byteOffset", 0):v.get("byteOffset", 0) + v["byteLength"]])
            normal, mr = detail_maps(Image.open(io.BytesIO(raw)), a.size, a.strength)
            ni = add_image(j, binb, normal, 92)
            mi = add_image(j, binb, mr, 90)
            sampler = j["textures"][tex_i].get("sampler")
            for idx in (ni, mi):
                t = {"source": idx}
                if sampler is not None:
                    t["sampler"] = sampler
                j["textures"].append(t)
            done[src_i] = (len(j["textures"]) - 2, len(j["textures"]) - 1)
        nt, mt = done[src_i]
        m["normalTexture"] = {"index": nt, "scale": 1.0}
        pbr["metallicRoughnessTexture"] = {"index": mt}
        pbr["metallicFactor"] = 0.15
        pbr["roughnessFactor"] = 1.0
        changed = True
    if changed:
        save_glb(a.path, j, binb)
    print(a.path, "updated" if changed else "skipped")


if __name__ == "__main__":
    main()
