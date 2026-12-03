#!/usr/bin/env python3
"""يبسّط نموذج مهبط الطائرات (شكل فقط بلا خامة) ويلوّنه بألوان رؤوس حسب المنطقة:
ساحة إسفلت أمامية، مواقف إسفلت، برج مراقبة خرساني بنوافذ زجاجية ورادار، خزانات وقود فضية،
حظيرة معدنية مقوّسة بباب داكن، أعمدة إنارة معدنية، ومعدات زيتونية على الأطراف.

حدود المناطق (u عرض، v عمق من الخلف للأمام) مأخوذة من مسقط النموذج الذي أرسله المستخدم.

الاستخدام:  python3 tools/color_airfield_glb.py in.glb out.glb [--grid 220]
"""
import argparse
import os
import sys

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from color_trap_glb import acc, noise, read_glb  # noqa: E402
import struct  # noqa: E402
import json  # noqa: E402


def box(u, v, u0, u1, v0, v1):
    return (u >= u0) & (u <= u1) & (v >= v0) & (v <= v1)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("src")
    ap.add_argument("dst")
    ap.add_argument("--grid", type=int, default=220)
    a = ap.parse_args()
    j, b = read_glb(a.src)
    prim = j["meshes"][0]["primitives"][0]
    P = acc(j, b, prim["attributes"]["POSITION"]).astype(np.float64)
    I = acc(j, b, prim["indices"]).astype(np.int64).reshape(-1, 3)
    lo, hi = P.min(0), P.max(0)
    # تجميع الرؤوس (Vertex clustering)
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
    T = remap[T]
    # رؤوس مستقلة لكل مثلث مسطح الإضاءة؟ لا: نعيد حساب الأعمدة الناعمة ونفصل الحواف الحادة لاحقاً بالتظليل
    fn = np.cross(NP[T[:, 1]] - NP[T[:, 0]], NP[T[:, 2]] - NP[T[:, 0]])
    NN = np.zeros_like(NP)
    for k in range(3):
        np.add.at(NN, T[:, k], fn)
    NN /= np.maximum(np.linalg.norm(NN, axis=1, keepdims=True), 1e-9)

    u = (NP[:, 0] - lo[0]) / (hi[0] - lo[0])
    v = (NP[:, 2] - lo[2]) / (hi[2] - lo[2])
    hy = NP[:, 1] - lo[1]
    ny = NN[:, 1]
    nz = NN[:, 2]
    n1 = noise(NP, 40.0)
    n2 = noise(NP, 110.0)
    var = (0.88 + 0.18 * n2)[:, None]

    concrete = np.array([0.55, 0.51, 0.43])
    asphalt = np.array([0.20, 0.20, 0.21])
    asphalt2 = np.array([0.25, 0.25, 0.25])
    tower_c = np.array([0.6, 0.57, 0.5])
    glass = np.array([0.09, 0.15, 0.2])
    silver = np.array([0.66, 0.66, 0.62])
    rust = np.array([0.45, 0.27, 0.15])
    hangar = np.array([0.45, 0.47, 0.41])
    dark = np.array([0.1, 0.1, 0.1])
    steel = np.array([0.27, 0.28, 0.28])
    olive = np.array([0.33, 0.35, 0.21])
    khaki = np.array([0.55, 0.49, 0.34])

    C = concrete[None] * var
    low = hy < 0.034
    # الساحة الأمامية والمواقف: إسفلت مع بقع زيت
    apron = low & (v > 0.6) & (u > 0.015) & (u < 0.985)
    stain = (n1 > 0.78)[:, None]
    C[apron] = np.where(stain, asphalt * 0.7, asphalt[None] * var)[apron]
    bays = low & box(u, v, 0.35, 0.85, 0.33, 0.6)
    C[bays] = (asphalt2[None] * var)[bays]
    # حواف القاعدة الجانبية خرسانة أغمق
    edge = low & (np.abs(ny) < 0.35)
    C[edge] = (concrete * 0.7)[None].repeat(len(C), 0)[edge]
    up = hy >= 0.034
    # معدات وصناديق على الأطراف
    side = up & ((u < 0.2) | (u > 0.85))
    C[side] = np.where((n1 > 0.5)[:, None], olive[None] * var, khaki[None] * var)[side]
    # خزانات الوقود
    tanks = up & box(u, v, 0.22, 0.5, 0.05, 0.27)
    C[tanks] = (silver[None] * var * (1 - 0.25 * n1[:, None]) + rust[None] * 0.25 * n1[:, None])[tanks]
    # الحظيرة: معدن مموج، والباب الأمامي داكن
    hg = up & box(u, v, 0.5, 0.84, 0.03, 0.35)
    corr = (0.85 + 0.15 * np.sin(NP[:, 0] * 900.0))[:, None]
    C[hg] = (hangar[None] * var * corr)[hg]
    door = hg & (nz > 0.75) & (hy < 0.17) & (v > 0.27)
    C[door] = (dark[None] * var)[door]
    # برج المراقبة: خرسانة فاتحة، زجاج الغرفة العلوية، ورادار فاتح
    tw = up & box(u, v, 0.19, 0.36, 0.25, 0.52)
    C[tw] = (tower_c[None] * var)[tw]
    cabin = tw & (hy > 0.29) & (hy < 0.37) & (np.abs(ny) < 0.55)
    C[cabin] = glass[None].repeat(len(C), 0)[cabin]
    floors = tw & (hy > 0.1) & (hy < 0.27) & (np.abs(ny) < 0.4) & (np.sin(hy * 260.0) > 0.55)
    C[floors] = (glass * 1.3)[None].repeat(len(C), 0)[floors]
    radar = tw & (hy > 0.38)
    C[radar] = np.array([0.82, 0.82, 0.8])[None].repeat(len(C), 0)[radar]
    # أعمدة الإنارة والهوائيات: معدن داكن (أجزاء رفيعة مرتفعة خارج المباني)
    poles = up & ~(tw | hg | tanks) & (hy > 0.08) & (np.abs(ny) < 0.6)
    C[poles] = (steel[None] * var)[poles]
    C = np.clip(C, 0, 1).astype(np.float32)
    col = np.concatenate([C, np.ones((len(C), 1), np.float32)], 1)
    print("tris %d -> %d, verts %d" % (len(I), len(T), len(NP)))

    NP = NP.astype(np.float32)
    T = T.astype(np.uint32)
    chunks = [NP.tobytes(), NN.astype(np.float32).tobytes(), col.tobytes(), T.tobytes()]
    views, off, binb = [], 0, b""
    for c in chunks:
        pad = (4 - len(c) % 4) % 4
        views.append({"buffer": 0, "byteOffset": off, "byteLength": len(c)})
        binb += c + b"\0" * pad
        off += len(c) + pad
    out = {
        "asset": {"version": "2.0", "generator": "damar color_airfield_glb"},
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
