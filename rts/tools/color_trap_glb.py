#!/usr/bin/env python3
"""يبسّط نموذجاً ثقيلاً بلا خامة (شكل فقط) ويلوّنه بألوان رؤوس حسب موضع كل جزء:
تراب عند الأرض، أكياس رمل على الأطراف المنخفضة، وبراميل معدنية صدئة في الوسط والأعلى.
صُمّم لفخ المتفجرات (براميل وأكياس رمل وتراب).

الاستخدام:  python3 tools/color_trap_glb.py in.glb out.glb [--grid 80]
"""
import argparse
import json
import struct

import numpy as np


def read_glb(path):
    d = open(path, "rb").read()
    n = struct.unpack_from("<I", d, 12)[0]
    return json.loads(d[20:20 + n]), d[20 + n + 8:]


def acc(j, b, i):
    a = j["accessors"][i]
    v = j["bufferViews"][a["bufferView"]]
    o = v.get("byteOffset", 0) + a.get("byteOffset", 0)
    comp = {5126: np.float32, 5125: np.uint32, 5123: np.uint16}[a["componentType"]]
    k = {"SCALAR": 1, "VEC2": 2, "VEC3": 3}[a["type"]]
    arr = np.frombuffer(b, dtype=comp, count=a["count"] * k, offset=o)
    return arr.reshape(-1, k) if k > 1 else arr


def noise(p, f):
    # ضوضاء بسيطة من جيوب متداخلة (تكفي لتنويع الألوان)
    return (np.sin(p[:, 0] * f * 1.7 + 1.3) * np.sin(p[:, 1] * f * 2.3 + 0.7) * np.sin(p[:, 2] * f * 1.9 + 2.1) + 1) * 0.5


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("src")
    ap.add_argument("dst")
    ap.add_argument("--grid", type=int, default=80)
    ap.add_argument("--scheme", default="trap", choices=["trap", "netgun"])
    a = ap.parse_args()
    j, b = read_glb(a.src)
    prim = j["meshes"][0]["primitives"][0]
    P = acc(j, b, prim["attributes"]["POSITION"]).astype(np.float64)
    I = acc(j, b, prim["indices"]).astype(np.int64).reshape(-1, 3)
    lo, hi = P.min(0), P.max(0)
    cell = (hi - lo).max() / a.grid
    pc = np.floor((P - lo) / cell).astype(np.int64)
    key = (pc[:, 0] * 4096 + pc[:, 1]) * 4096 + pc[:, 2]
    uniq, inv = np.unique(key, return_inverse=True)
    cnt = np.bincount(inv).astype(np.float64)
    NP = np.stack([np.bincount(inv, P[:, k]) for k in range(3)], 1) / cnt[:, None]
    T = inv[I]
    T = T[(T[:, 0] != T[:, 1]) & (T[:, 1] != T[:, 2]) & (T[:, 0] != T[:, 2])]
    T = np.unique(T, axis=0)
    used = np.unique(T)
    remap = -np.ones(len(NP), np.int64)
    remap[used] = np.arange(len(used))
    NP = NP[used]
    T = remap[T].astype(np.uint32)
    fn = np.cross(NP[T[:, 1]] - NP[T[:, 0]], NP[T[:, 2]] - NP[T[:, 0]])
    NN = np.zeros_like(NP)
    for k in range(3):
        np.add.at(NN, T[:, k], fn)
    NN /= np.maximum(np.linalg.norm(NN, axis=1, keepdims=True), 1e-9)
    # التلوين حسب الموضع
    h = (NP[:, 1] - lo[1]) / (hi[1] - lo[1])
    cx, cz = (lo[0] + hi[0]) / 2, (lo[2] + hi[2]) / 2
    rx = (NP[:, 0] - cx) / ((hi[0] - lo[0]) / 2)
    rz = (NP[:, 2] - cz) / ((hi[2] - lo[2]) / 2)
    r = np.sqrt(rx * rx + rz * rz)
    n1 = noise(NP, 9.0)
    n2 = noise(NP, 23.0)
    dirt = np.array([0.42, 0.33, 0.22])
    sand = np.array([0.62, 0.55, 0.40])
    olive = np.array([0.36, 0.36, 0.22])
    rust = np.array([0.45, 0.24, 0.12])
    metal = olive[None] * (1 - n1[:, None]) + rust[None] * n1[:, None]
    metal = metal * (0.75 + 0.35 * n2[:, None])
    bags = sand[None] * (0.8 + 0.3 * n2[:, None])
    C = metal.copy()
    is_bag = (h < 0.42) & (r > 0.55)
    C[is_bag] = bags[is_bag]
    is_dirt = (h < 0.1) | ((h < 0.2) & (r > 0.85))
    C[is_dirt] = (dirt[None] * (0.8 + 0.35 * n2[:, None]))[is_dirt]
    if a.scheme == "netgun":
        # مدفع تحت شبكة تمويه: الشبكة (الجزء العلوي) بقع زيتونية ورملية، الأعمدة خشب،
        # المدفع معدن زيتوني داكن، والأرض تراب
        olive_d = np.array([0.27, 0.29, 0.17])
        tan = np.array([0.55, 0.48, 0.32])
        brown = np.array([0.36, 0.26, 0.16])
        gun = np.array([0.24, 0.25, 0.2])
        n3 = noise(NP, 5.0)
        net = olive_d[None] * (1 - n3[:, None]) + tan[None] * n3[:, None]
        net = net * (0.75 + 0.4 * n2[:, None])
        C = gun[None] * (0.8 + 0.35 * n2[:, None])
        C = C * (1 - 0.25 * n1[:, None]) + rust[None] * 0.25 * n1[:, None]
        hy = NP[:, 1] - lo[1]
        is_net = hy > 0.5
        C[is_net] = net[is_net]
        # الأعمدة: قرب أطراف المجسم وتحت الشبكة
        is_pole = (~is_net) & ((np.abs(rx) > 0.72) | (np.abs(rz) > 0.72)) & (hy > 0.06) & (NP[:, 2] < 0.8 * hi[2])
        C[is_pole] = (brown[None] * (0.8 + 0.3 * n2[:, None]))[is_pole]
        is_dirt = hy < 0.05
        C[is_dirt] = (dirt[None] * (0.8 + 0.35 * n2[:, None]))[is_dirt]
    C = np.clip(C, 0, 1)
    lin = C.astype(np.float32)    # Godot يقرأ ألوان الرؤوس كما هي (sRGB)
    col = np.concatenate([lin, np.ones((len(lin), 1), np.float32)], 1)
    print("tris %d -> %d, verts %d" % (len(I), len(T), len(NP)))
    NP = NP.astype(np.float32)
    chunks = [NP.tobytes(), NN.astype(np.float32).tobytes(), col.tobytes(), T.tobytes()]
    views, off, binb = [], 0, b""
    for c in chunks:
        pad = (4 - len(c) % 4) % 4
        views.append({"buffer": 0, "byteOffset": off, "byteLength": len(c)})
        binb += c + b"\0" * pad
        off += len(c) + pad
    out = {
        "asset": {"version": "2.0", "generator": "damar color_trap_glb"},
        "scene": 0, "scenes": [{"nodes": [0]}], "nodes": [{"mesh": 0, "name": "model"}],
        "meshes": [{"primitives": [{"attributes": {"POSITION": 0, "NORMAL": 1, "COLOR_0": 2}, "indices": 3, "material": 0}]}],
        "materials": [{"name": "vcol", "pbrMetallicRoughness": {"metallicFactor": 0.1, "roughnessFactor": 0.85}}],
        "accessors": [
            {"bufferView": 0, "componentType": 5126, "count": len(NP), "type": "VEC3", "min": NP.min(0).tolist(), "max": NP.max(0).tolist()},
            {"bufferView": 1, "componentType": 5126, "count": len(NP), "type": "VEC3"},
            {"bufferView": 2, "componentType": 5126, "count": len(NP), "type": "VEC4"},
            {"bufferView": 3, "componentType": 5125, "count": T.size, "type": "SCALAR"},
        ],
        "bufferViews": views, "buffers": [{"byteLength": len(binb)}],
    }
    js = json.dumps(out).encode()
    js += b" " * ((4 - len(js) % 4) % 4)
    with open(a.dst, "wb") as f:
        f.write(struct.pack("<III", 0x46546C67, 2, 12 + 8 + len(js) + 8 + len(binb)))
        f.write(struct.pack("<II", len(js), 0x4E4F534A) + js)
        f.write(struct.pack("<II", len(binb), 0x004E4942) + binb)


if __name__ == "__main__":
    main()
