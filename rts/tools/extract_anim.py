#!/usr/bin/env python3
"""يستخرج الحركة فقط من ملف GLB مُحرَّك (بلا شبكة ولا خامات) ليصبح الملف صغيراً جداً.

الاستخدام:  python3 tools/extract_anim.py in.glb out.glb [اسم_الحركة]
يبقي العقد (الهيكل) والحركة، ويحذف الشبكات والجلود والصور والمواد.
"""
import json
import struct
import sys


def main() -> None:
    src, dst = sys.argv[1], sys.argv[2]
    name = sys.argv[3] if len(sys.argv) > 3 else None
    data = open(src, "rb").read()
    jlen = struct.unpack_from("<I", data, 12)[0]
    j = json.loads(data[20:20 + jlen])
    boff = 20 + jlen
    blen = struct.unpack_from("<I", data, boff)[0]
    binb = data[boff + 8:boff + 8 + blen]

    anims = j.get("animations", [])[:1]
    if not anims:
        sys.exit("no animation in " + src)
    if name:
        anims[0]["name"] = name
    # الموصّلات التي تستخدمها الحركة فقط
    used = []
    for a in anims:
        for s in a["samplers"]:
            for k in ("input", "output"):
                if s[k] not in used:
                    used.append(s[k])
    remap = {old: i for i, old in enumerate(used)}
    accessors = []
    views = []
    out = bytearray()
    for old in used:
        acc = dict(j["accessors"][old])
        v = j["bufferViews"][acc["bufferView"]]
        comp = {5126: 4, 5123: 2, 5125: 4, 5121: 1, 5122: 2, 5120: 1}[acc["componentType"]]
        ncomp = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4, "MAT4": 16}[acc["type"]]
        stride = v.get("byteStride", comp * ncomp)
        start = v.get("byteOffset", 0) + acc.get("byteOffset", 0)
        chunk = bytearray()
        for i in range(acc["count"]):
            chunk += binb[start + i * stride:start + i * stride + comp * ncomp]
        while len(out) % 4:
            out.append(0)
        views.append({"buffer": 0, "byteOffset": len(out), "byteLength": len(chunk)})
        out += chunk
        acc["bufferView"] = len(views) - 1
        acc.pop("byteOffset", None)
        accessors.append(acc)
    for a in anims:
        for s in a["samplers"]:
            s["input"] = remap[s["input"]]
            s["output"] = remap[s["output"]]
    nodes = []
    for n in j["nodes"]:
        n = {k: v for k, v in n.items() if k not in ("mesh", "skin")}
        nodes.append(n)
    out_j = {"asset": j["asset"], "scene": j.get("scene", 0), "scenes": j["scenes"], "nodes": nodes,
             "animations": anims, "accessors": accessors, "bufferViews": views,
             "buffers": [{"byteLength": len(out)}]}
    # الجلد مطلوب ليتعرّف Godot على العظام كهيكل Skeleton3D
    if j.get("skins"):
        skin = dict(j["skins"][0])
        skin.pop("inverseBindMatrices", None)
        out_j["skins"] = [skin]
    jb = json.dumps(out_j, separators=(",", ":")).encode()
    while len(jb) % 4:
        jb += b" "
    while len(out) % 4:
        out.append(0)
    total = 12 + 8 + len(jb) + 8 + len(out)
    with open(dst, "wb") as f:
        f.write(struct.pack("<III", 0x46546C67, 2, total))
        f.write(struct.pack("<II", len(jb), 0x4E4F534A) + jb)
        f.write(struct.pack("<II", len(out), 0x004E4942) + bytes(out))
    print(dst, total // 1024, "KB")


if __name__ == "__main__":
    main()
