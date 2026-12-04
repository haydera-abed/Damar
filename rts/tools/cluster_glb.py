#!/usr/bin/env python3
"""يبسّط نموذج GLB ثقيلاً بتجميع الرؤوس (Vertex clustering) مع احترام حواف خامة الأطلس:
رأسان يندمجان فقط إن وقعا في نفس خلية المكان ونفس خلية إحداثيات الخامة.
ويحوّل النماذج "المظلّلة مسبقاً" (اللون في emissive) إلى خامة لون أساسية.

الاستخدام:  python3 tools/cluster_glb.py in.glb out.glb [--grid 90] [--uvq 160] [--tex 1024]
"""
import argparse
import io
import json
import struct

import numpy as np
from PIL import Image


def read_glb(path):
    d = open(path, "rb").read()
    n = struct.unpack_from("<I", d, 12)[0]
    j = json.loads(d[20:20 + n])
    b = d[20 + n + 8:]
    return j, b


def acc(j, b, i):
    a = j["accessors"][i]
    v = j["bufferViews"][a["bufferView"]]
    o = v.get("byteOffset", 0) + a.get("byteOffset", 0)
    comp = {5126: np.float32, 5125: np.uint32, 5123: np.uint16, 5121: np.uint8}[a["componentType"]]
    k = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4}[a["type"]]
    arr = np.frombuffer(b, dtype=comp, count=a["count"] * k, offset=o)
    return arr.reshape(-1, k) if k > 1 else arr


def dilate(im, steps=24):
    """تمديد ألوان جزر الأطلس إلى الفراغ الأسود حولها حتى لا تظهر شقوق سوداء عند الحواف"""
    a = np.asarray(im).astype(np.float32)
    m = (a.max(2) > 6).astype(np.float32)
    for _ in range(steps):
        if m.min() > 0:
            break
        acc = np.zeros_like(a)
        w = np.zeros_like(m)
        for dy, dx in ((1, 0), (-1, 0), (0, 1), (0, -1), (1, 1), (-1, -1), (1, -1), (-1, 1)):
            acc += np.roll(np.roll(a * m[..., None], dy, 0), dx, 1)
            w += np.roll(np.roll(m, dy, 0), dx, 1)
        grow = (m == 0) & (w > 0)
        a[grow] = acc[grow] / w[grow][:, None]
        m = np.maximum(m, grow.astype(np.float32))
    return Image.fromarray(np.clip(a, 0, 255).astype(np.uint8))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("src")
    ap.add_argument("dst")
    ap.add_argument("--grid", type=int, default=90)
    ap.add_argument("--uvq", type=int, default=160)
    ap.add_argument("--tex", type=int, default=1024)
    a = ap.parse_args()
    j, b = read_glb(a.src)
    prim = j["meshes"][0]["primitives"][0]
    P = acc(j, b, prim["attributes"]["POSITION"]).astype(np.float64)
    UV = acc(j, b, prim["attributes"]["TEXCOORD_0"]).astype(np.float64)
    ON = acc(j, b, prim["attributes"]["NORMAL"]).astype(np.float64) if "NORMAL" in prim["attributes"] else None
    I = acc(j, b, prim["indices"]).astype(np.int64).reshape(-1, 3)
    lo, hi = P.min(0), P.max(0)
    cell = (hi - lo).max() / a.grid
    pc = np.floor((P - lo) / cell).astype(np.int64)
    uc = np.floor(UV * a.uvq).astype(np.int64)
    key = (((pc[:, 0] * 4096 + pc[:, 1]) * 4096 + pc[:, 2]) * 65536 + (uc[:, 0] % 256) * 256 + (uc[:, 1] % 256))
    uniq, inv = np.unique(key, return_inverse=True)
    cnt = np.bincount(inv).astype(np.float64)
    # الموضع يُحسب من خلية المكان وحدها، حتى تبقى الرؤوس على جانبي حافة الخامة ملتصقة (بلا شقوق)
    pkey = (pc[:, 0] * 4096 + pc[:, 1]) * 4096 + pc[:, 2]
    _, pinv = np.unique(pkey, return_inverse=True)
    pcnt = np.bincount(pinv).astype(np.float64)
    PM = np.stack([np.bincount(pinv, P[:, k]) for k in range(3)], 1) / pcnt[:, None]
    rep = np.zeros(len(uniq), np.int64)
    rep[inv] = pinv
    NP = PM[rep]
    NU = np.stack([np.bincount(inv, UV[:, k]) for k in range(2)], 1) / cnt[:, None]
    T = inv[I]
    ok = (T[:, 0] != T[:, 1]) & (T[:, 1] != T[:, 2]) & (T[:, 0] != T[:, 2])
    T = T[ok]
    # إزالة المثلثات المكررة
    T = np.unique(T, axis=0)
    used = np.unique(T)
    remap = -np.ones(len(NP), np.int64)
    remap[used] = np.arange(len(used))
    NP = NP[used].astype(np.float32)
    NU = NU[used].astype(np.float32)
    T = remap[T].astype(np.uint32)
    if ON is not None:
        # الأعمدة العادية الأصلية (متوسطها داخل كل مجموعة): تظليل أنعم بكثير من إعادة حسابها من الشكل المبسّط
        NN = (np.stack([np.bincount(inv, ON[:, k]) for k in range(3)], 1) / cnt[:, None])[used].astype(np.float32)
    else:
        fn = np.cross(NP[T[:, 1]] - NP[T[:, 0]], NP[T[:, 2]] - NP[T[:, 0]])
        NN = np.zeros_like(NP)
        for k in range(3):
            np.add.at(NN, T[:, k], fn)
    NN /= np.maximum(np.linalg.norm(NN, axis=1, keepdims=True), 1e-9)
    print("tris %d -> %d, verts %d -> %d" % (len(I), len(T), len(P), len(NP)))
    # الخامة: الأساسية أو المضيئة (للنماذج المظلّلة مسبقاً)
    m = j["materials"][prim.get("material", 0)]
    ti = m.get("pbrMetallicRoughness", {}).get("baseColorTexture", m.get("emissiveTexture"))["index"]
    img = j["images"][j["textures"][ti]["source"]]
    v = j["bufferViews"][img["bufferView"]]
    raw = b[v.get("byteOffset", 0):v.get("byteOffset", 0) + v["byteLength"]]
    im = Image.open(io.BytesIO(raw)).convert("RGB")
    im = dilate(im)
    if im.width > a.tex:
        im = im.resize((a.tex, a.tex), Image.LANCZOS)
    tb = io.BytesIO()
    im.save(tb, "JPEG", quality=88)
    tex = tb.getvalue()
    ntex = None
    if "normalTexture" in m:
        nimg = j["images"][j["textures"][m["normalTexture"]["index"]]["source"]]
        nv = j["bufferViews"][nimg["bufferView"]]
        nim = Image.open(io.BytesIO(b[nv.get("byteOffset", 0):nv.get("byteOffset", 0) + nv["byteLength"]])).convert("RGB")
        if nim.width > a.tex:
            nim = nim.resize((a.tex, a.tex), Image.LANCZOS)
        nb = io.BytesIO()
        nim.save(nb, "JPEG", quality=92)
        ntex = nb.getvalue()
    # كتابة GLB
    chunks = [NP.tobytes(), NN.astype(np.float32).tobytes(), NU.tobytes(), T.tobytes(), tex] + ([ntex] if ntex else [])
    views, off, binb = [], 0, b""
    for c in chunks:
        pad = (4 - len(c) % 4) % 4
        views.append({"buffer": 0, "byteOffset": off, "byteLength": len(c)})
        binb += c + b"\0" * pad
        off += len(c) + pad
    views[0]["target"] = views[1]["target"] = views[2]["target"] = 34962
    views[3]["target"] = 34963
    out = {
        "asset": {"version": "2.0", "generator": "damar cluster_glb"},
        "scene": 0, "scenes": [{"nodes": [0]}], "nodes": [{"mesh": 0, "name": "model"}],
        "meshes": [{"primitives": [{"attributes": {"POSITION": 0, "NORMAL": 1, "TEXCOORD_0": 2}, "indices": 3, "material": 0}]}],
        "materials": [{"name": "model", "pbrMetallicRoughness": {"baseColorTexture": {"index": 0}, "metallicFactor": 0.1, "roughnessFactor": 0.8}}],
        "textures": [{"source": 0}] + ([{"source": 1}] if ntex else []),
        "images": [{"bufferView": 4, "mimeType": "image/jpeg"}] + ([{"bufferView": 5, "mimeType": "image/jpeg"}] if ntex else []),
        "accessors": [
            {"bufferView": 0, "componentType": 5126, "count": len(NP), "type": "VEC3", "min": NP.min(0).tolist(), "max": NP.max(0).tolist()},
            {"bufferView": 1, "componentType": 5126, "count": len(NP), "type": "VEC3"},
            {"bufferView": 2, "componentType": 5126, "count": len(NP), "type": "VEC2"},
            {"bufferView": 3, "componentType": 5125, "count": T.size, "type": "SCALAR"},
        ],
        "bufferViews": views, "buffers": [{"byteLength": len(binb)}],
    }
    if ntex:
        out["materials"][0]["normalTexture"] = {"index": 1}
    js = json.dumps(out).encode()
    js += b" " * ((4 - len(js) % 4) % 4)
    total = 12 + 8 + len(js) + 8 + len(binb)
    with open(a.dst, "wb") as f:
        f.write(struct.pack("<III", 0x46546C67, 2, total))
        f.write(struct.pack("<II", len(js), 0x4E4F534A) + js)
        f.write(struct.pack("<II", len(binb), 0x004E4942) + binb)


if __name__ == "__main__":
    main()
