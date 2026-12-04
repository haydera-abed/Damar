#!/usr/bin/env python3
"""تبسيط عالي الجودة للنماذج الممسوحة (مثلثات كثيرة وخامة أطلس مقطّعة) على مرحلتين:

1) weld: يلحم الرؤوس المتطابقة في الموضع (يزيل شقوق الأطلس) ويكتب شبكة مواضع فقط،
   حتى يستطيع مبسّط Godot (meshoptimizer) التبسيط بحرية دون أن يتوقف عند حواف الخامة.
2) restore: بعد التبسيط يعيد لكل مثلث إحداثيات الخامة من "جزيرة" الأطلس المشتركة بين رؤوسه،
   ويستعمل الأعمدة العادية الأصلية الناعمة، ويحفظ خامتي اللون والنتوءات (normal map) مصغّرتين.

الاستخدام:
  python3 tools/weld_glb.py weld    src.glb welded.glb
  godot --headless --path rts --script tools/decimate_glb.gd -- welded.glb dec.glb 24000
  python3 tools/weld_glb.py restore src.glb dec.glb out.glb [--tex 1024]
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
    return json.loads(d[20:20 + n]), d[20 + n + 8:]


def acc(j, b, i):
    a = j["accessors"][i]
    v = j["bufferViews"][a["bufferView"]]
    o = v.get("byteOffset", 0) + a.get("byteOffset", 0)
    comp = {5126: np.float32, 5125: np.uint32, 5123: np.uint16, 5121: np.uint8}[a["componentType"]]
    k = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4}[a["type"]]
    stride = v.get("byteStride", 0)
    item = np.dtype(comp).itemsize * k
    if stride and stride != item:
        raw = np.frombuffer(b, dtype=np.uint8, count=stride * (a["count"] - 1) + item, offset=o)
        rows = np.lib.stride_tricks.as_strided(raw, (a["count"], item), (stride, 1))
        arr = np.ascontiguousarray(rows).view(comp).reshape(-1)
    else:
        arr = np.frombuffer(b, dtype=comp, count=a["count"] * k, offset=o)
    return arr.reshape(-1, k) if k > 1 else arr


def write_glb(path, P, I, N=None, UV=None, images=()):
    """images: [(bytes, 'image/jpeg', role)] role in {'base','normal'}"""
    chunks = [("v", P.astype(np.float32).tobytes())]
    attrs = {"POSITION": 0}
    accs = [{"bufferView": 0, "componentType": 5126, "count": len(P), "type": "VEC3",
             "min": P.min(0).tolist(), "max": P.max(0).tolist()}]
    if N is not None:
        attrs["NORMAL"] = len(accs)
        accs.append({"bufferView": len(chunks), "componentType": 5126, "count": len(P), "type": "VEC3"})
        chunks.append(("v", N.astype(np.float32).tobytes()))
    if UV is not None:
        attrs["TEXCOORD_0"] = len(accs)
        accs.append({"bufferView": len(chunks), "componentType": 5126, "count": len(P), "type": "VEC2"})
        chunks.append(("v", UV.astype(np.float32).tobytes()))
    idx_acc = len(accs)
    accs.append({"bufferView": len(chunks), "componentType": 5125, "count": I.size, "type": "SCALAR"})
    chunks.append(("i", I.astype(np.uint32).tobytes()))
    mat = {"name": "model", "pbrMetallicRoughness": {"metallicFactor": 0.15, "roughnessFactor": 0.75}}
    imgs, texs = [], []
    for data, mime, role in images:
        imgs.append({"bufferView": len(chunks), "mimeType": mime})
        texs.append({"source": len(imgs) - 1})
        chunks.append(("t", data))
        if role == "base":
            mat["pbrMetallicRoughness"]["baseColorTexture"] = {"index": len(texs) - 1}
        else:
            mat["normalTexture"] = {"index": len(texs) - 1}
    views, off, binb = [], 0, b""
    for kind, c in chunks:
        pad = (4 - len(c) % 4) % 4
        vw = {"buffer": 0, "byteOffset": off, "byteLength": len(c)}
        if kind == "v":
            vw["target"] = 34962
        elif kind == "i":
            vw["target"] = 34963
        views.append(vw)
        binb += c + b"\0" * pad
        off += len(c) + pad
    out = {
        "asset": {"version": "2.0", "generator": "damar weld_glb"},
        "scene": 0, "scenes": [{"nodes": [0]}], "nodes": [{"mesh": 0, "name": "model"}],
        "meshes": [{"primitives": [{"attributes": attrs, "indices": idx_acc, "material": 0}]}],
        "materials": [mat], "accessors": accs, "bufferViews": views, "buffers": [{"byteLength": len(binb)}],
    }
    if imgs:
        out["images"] = imgs
        out["textures"] = texs
    js = json.dumps(out).encode()
    js += b" " * ((4 - len(js) % 4) % 4)
    with open(path, "wb") as f:
        f.write(struct.pack("<III", 0x46546C67, 2, 12 + 8 + len(js) + 8 + len(binb)))
        f.write(struct.pack("<II", len(js), 0x4E4F534A) + js)
        f.write(struct.pack("<II", len(binb), 0x004E4942) + binb)


def load_src(path):
    j, b = read_glb(path)
    prim = j["meshes"][0]["primitives"][0]
    P = acc(j, b, prim["attributes"]["POSITION"]).astype(np.float32)
    N = acc(j, b, prim["attributes"]["NORMAL"]).astype(np.float32)
    UV = acc(j, b, prim["attributes"]["TEXCOORD_0"]).astype(np.float32)
    I = acc(j, b, prim["indices"]).astype(np.int64).reshape(-1, 3)
    return j, b, prim, P, N, UV, I


def _dedup(T):
    ok = (T[:, 0] != T[:, 1]) & (T[:, 1] != T[:, 2]) & (T[:, 0] != T[:, 2])
    T = T[ok]
    _, keep = np.unique(np.sort(T, 1), axis=0, return_index=True)
    return T[np.sort(keep)]


def weld_ids(P):
    q = np.round(P.astype(np.float64) * 1e5).astype(np.int64)
    _, wid = np.unique(q, axis=0, return_inverse=True)
    return wid.reshape(-1)


def islands(I, nv):
    """مكوّنات الأطلس المتصلة (رؤوس غير ملحومة) بانتشار أصغر رقم عبر المثلثات"""
    lab = np.arange(nv)
    while True:
        m = np.minimum(np.minimum(lab[I[:, 0]], lab[I[:, 1]]), lab[I[:, 2]])
        new = lab.copy()
        for k in range(3):
            np.minimum.at(new, I[:, k], m)
        new = new[new]
        if np.array_equal(new, lab):
            return lab
        lab = new


def cmd_weld(a):
    _, _, _, P, _, _, I = load_src(a.src)
    wid = weld_ids(P)
    nw = wid.max() + 1
    WP = np.zeros((nw, 3), np.float32)
    WP[wid] = P
    T = wid[I]
    if a.pregrid > 0:
        # تجميع ناعم جداً: كل خلية صغيرة تُختصر إلى أحد رؤوسها الأصلية (لا متوسط) حتى تبقى المطابقة بالموضع ممكنة
        lo = WP.min(0)
        cell = (WP.max(0) - lo).max() / a.pregrid
        pc = np.floor((WP - lo) / cell).astype(np.int64)
        key = (pc[:, 0] * 8192 + pc[:, 1]) * 8192 + pc[:, 2]
        _, firsti, cinv = np.unique(key, return_index=True, return_inverse=True)
        T = firsti[cinv.reshape(-1)][T]
    T = _dedup(T)
    used = np.unique(T)
    remap = -np.ones(nw, np.int64)
    remap[used] = np.arange(len(used))
    OP, OT = WP[used], remap[T]
    fn = np.cross(OP[OT[:, 1]] - OP[OT[:, 0]], OP[OT[:, 2]] - OP[OT[:, 0]])
    ON = np.zeros_like(OP)
    for k in range(3):
        np.add.at(ON, OT[:, k], fn)
    ON /= np.maximum(np.linalg.norm(ON, axis=1, keepdims=True), 1e-9)
    write_glb(a.dst, OP, OT, ON)
    print("weld: verts %d -> %d, tris %d -> %d" % (len(P), len(used), len(I), len(T)))


def cmd_restore(a):
    j, b, prim, P, N, UV, I = load_src(a.src)
    wid = weld_ids(P)
    isl = islands(I, len(P))
    dj, db = read_glb(a.dec)
    dp = dj["meshes"][0]["primitives"][0]
    DP = acc(dj, db, dp["attributes"]["POSITION"]).astype(np.float32)
    DI = acc(dj, db, dp["indices"]).astype(np.int64).reshape(-1, 3)
    # مطابقة رؤوس الشبكة المبسّطة مع الرؤوس الملحومة بالموضع
    q = np.round(P.astype(np.float64) * 1e5).astype(np.int64)
    look = {}
    for i in range(len(P)):
        look.setdefault(tuple(q[i]), []).append(i)
    dq = np.round(DP.astype(np.float64) * 1e5).astype(np.int64)
    copies = []
    miss = 0
    for i in range(len(DP)):
        c = look.get(tuple(dq[i]))
        if c is None:
            miss += 1
            d = np.abs(q - dq[i]).sum(1)
            c = look[tuple(q[int(d.argmin())])]
        copies.append(c)
    out_v = {}
    OP, ON, OU, OT = [], [], [], []
    straddle = 0

    def vid(orig):
        if orig not in out_v:
            out_v[orig] = len(OP)
            OP.append(P[orig])
            ON.append(N[orig])
            OU.append(UV[orig])
        return out_v[orig]

    for t in DI:
        cs = [copies[t[0]], copies[t[1]], copies[t[2]]]
        best, best_n = None, -1
        cnt = {}
        for c in cs:
            for il in {int(isl[v]) for v in c}:
                cnt[il] = cnt.get(il, 0) + 1
        for il, n in cnt.items():
            if n > best_n:
                best, best_n = il, n
        if best_n < 3:
            straddle += 1
        tri = []
        for c in cs:
            pick = c[0]
            for v in c:
                if isl[v] == best:
                    pick = v
                    break
            tri.append(vid(pick))
        OT.append(tri)
    OP, ON, OU, OT = np.array(OP), np.array(ON), np.array(OU), np.array(OT, np.uint32)
    ON /= np.maximum(np.linalg.norm(ON, axis=1, keepdims=True), 1e-9)
    print("restore: tris %d, verts %d, unmatched %d, straddling tris %d" % (len(OT), len(OP), miss, straddle))
    # الخامات
    m = j["materials"][prim.get("material", 0)]
    imgs = []
    for key, role in ((m.get("pbrMetallicRoughness", {}).get("baseColorTexture"), "base"),
                      (m.get("normalTexture"), "normal")):
        if not key:
            continue
        img = j["images"][j["textures"][key["index"]]["source"]]
        v = j["bufferViews"][img["bufferView"]]
        im = Image.open(io.BytesIO(b[v.get("byteOffset", 0):v.get("byteOffset", 0) + v["byteLength"]])).convert("RGB")
        if im.width > a.tex:
            im = im.resize((a.tex, a.tex), Image.LANCZOS)
        tb = io.BytesIO()
        im.save(tb, "JPEG", quality=88 if role == "base" else 92)
        imgs.append((tb.getvalue(), "image/jpeg", role))
    write_glb(a.dst, OP, OT, ON, OU, imgs)


def main():
    ap = argparse.ArgumentParser()
    sp = ap.add_subparsers(dest="cmd", required=True)
    w = sp.add_parser("weld")
    w.add_argument("src")
    w.add_argument("dst")
    w.add_argument("--pregrid", type=int, default=0)
    r = sp.add_parser("restore")
    r.add_argument("src")
    r.add_argument("dec")
    r.add_argument("dst")
    r.add_argument("--tex", type=int, default=1024)
    a = ap.parse_args()
    cmd_weld(a) if a.cmd == "weld" else cmd_restore(a)


if __name__ == "__main__":
    main()
