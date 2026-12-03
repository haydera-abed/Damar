#!/usr/bin/env python3
"""يولّد صفائح حركة (Flipbook) واقعية للانفجارات والدخان برسم حجمي (Raymarching) لكثافة ضوضاء ثلاثية الأبعاد.

- explosion.png : كرة نار تتمدد وتبرد ثم تتحول إلى دخان أسود (8×8 إطارات)
- smoke.png     : سحابة دخان متكتلة تتمدد وتتلاشى، رمادية فاتحة تُلوَّن عند الاستخدام (8×8)

الاستخدام:  python3 tools/gen_flipbooks.py assets/fx
"""
import os
import sys

import numpy as np
from PIL import Image

N = 64          # دقة شبكة الضوضاء
FRAMES = 8      # 8×8
CELL = 128      # دقة الإطار
STEPS = 40

rng = np.random.default_rng(7)
GRID = rng.random((N, N, N)).astype(np.float32)


def _sample(p):
    """قراءة ثلاثية الخطية من شبكة دورية. p: (...,3) بوحدات الخلايا"""
    p0 = np.floor(p).astype(np.int32)
    f = p - p0
    f = f * f * (3 - 2 * f)
    x0, y0, z0 = p0[..., 0] % N, p0[..., 1] % N, p0[..., 2] % N
    x1, y1, z1 = (x0 + 1) % N, (y0 + 1) % N, (z0 + 1) % N
    fx, fy, fz = f[..., 0], f[..., 1], f[..., 2]
    c00 = GRID[x0, y0, z0] * (1 - fx) + GRID[x1, y0, z0] * fx
    c10 = GRID[x0, y1, z0] * (1 - fx) + GRID[x1, y1, z0] * fx
    c01 = GRID[x0, y0, z1] * (1 - fx) + GRID[x1, y0, z1] * fx
    c11 = GRID[x0, y1, z1] * (1 - fx) + GRID[x1, y1, z1] * fx
    c0 = c00 * (1 - fy) + c10 * fy
    c1 = c01 * (1 - fy) + c11 * fy
    return c0 * (1 - fz) + c1 * fz


def fbm(p, octaves=5):
    s = np.zeros(p.shape[:-1], np.float32)
    a, tot = 0.5, 0.0
    q = p
    for _ in range(octaves):
        s += a * _sample(q)
        tot += a
        q = q * 2.03 + 17.1
        a *= 0.5
    return s / tot


def blackbody(t):
    """0 بارد (لا ضوء) → 1 أبيض ساخن"""
    t = np.clip(t, 0, 1)[..., None]
    stops = np.array([[0.0, 0, 0, 0], [0.25, 0.5, 0.06, 0.0], [0.5, 1.0, 0.32, 0.03],
                      [0.75, 1.0, 0.68, 0.22], [1.0, 1.0, 0.95, 0.75]], np.float32)
    out = np.zeros(t.shape[:-1] + (3,), np.float32)
    for i in range(len(stops) - 1):
        a, b = stops[i], stops[i + 1]
        k = np.clip((t[..., 0] - a[0]) / (b[0] - a[0]), 0, 1)
        m = (t[..., 0] >= a[0]) & (t[..., 0] <= b[0])
        col = a[1:] * (1 - k[..., None]) + b[1:] * k[..., None]
        out[m] = col[m]
    return out


def render(kind, t, seed):
    u = (np.arange(CELL) + 0.5) / CELL * 2 - 1
    X, Y = np.meshgrid(u, -u)
    acc_c = np.zeros((CELL, CELL, 3), np.float32)
    acc_a = np.zeros((CELL, CELL), np.float32)
    L = np.array([0.45, 0.75, 0.35], np.float32)
    L /= np.linalg.norm(L)
    zs = np.linspace(-1, 1, STEPS)
    dz = zs[1] - zs[0]
    expl = kind == "explosion"
    if expl:
        R = 0.24 + 0.5 * (1 - (1 - t) ** 3)
        cy = -0.14 + 0.3 * t
    else:
        R = 0.35 + 0.45 * (1 - (1 - t) ** 2)
        cy = -0.05 + 0.1 * t
    C = np.array([0, cy, 0], np.float32)
    evo = np.array([seed * 7.3, seed * 3.1 - t * 1.2, seed * 5.7], np.float32)
    FREQ = 4.2
    fade = ((1 - t ** 2) * 0.95 + 0.05) if expl else (1 - t) ** 1.3
    # كتل منتفخة حول المركز (شكل غير كروي، مثل الانفجار الحقيقي)
    lrng = np.random.default_rng(int(seed * 101))
    lobes = [(lrng.normal(0, 1, 3) * np.array([0.5, 0.35, 0.5])).astype(np.float32) for _ in range(6)] if expl else []
    lob_r = [0.45 + 0.35 * lrng.random() for _ in lobes]

    def density(P):
        q = P - C
        r = np.linalg.norm(q, axis=-1)
        n = fbm(P * FREQ + evo)
        edge = (R - r) / R
        for lo, lr in zip(lobes, lob_r):
            rr = np.linalg.norm(q - lo * R * (0.6 + 0.6 * t), axis=-1)
            edge = np.maximum(edge, (R * lr - rr) / (R * lr))
        edge = edge + (n - 0.5) * (1.5 if not expl else 1.9)
        return np.clip(edge * 2.6, 0, 1) * fade, r, n

    for z in zs:
        P = np.stack([X, Y, np.full_like(X, z)], -1).astype(np.float32)
        r0 = np.linalg.norm(P - C, axis=-1)
        live = (r0 < R * 1.4) & (acc_a < 0.995)
        if not live.any():
            continue
        Pl = P[live]
        dens, rl, n = density(Pl)
        # ظل ذاتي: كثافة على أربع خطوات باتجاه الشمس
        tau = np.zeros_like(dens)
        for k in range(1, 5):
            d2, _, _ = density(Pl + L * (0.07 * k))
            tau += d2
        trans = np.exp(-tau * 1.1)
        absorb = (24.0 - 12.0 * t) if expl else 20.0
        if expl:
            # دخان رمادي بنّي يفتح لونه كلما برد (وليس أسود كالحبر)
            smoke = np.array([0.24, 0.21, 0.18], np.float32) * (1.0 + 0.7 * t)
            col = smoke[None] * (0.8 + 0.8 * trans)[:, None]
            temp = (1 - rl / R) * 1.6 + (n - 0.5) * 1.3 - t * 1.7 + 0.42
            col = col + blackbody(temp) * 2.2
        else:
            base = np.array([0.88, 0.87, 0.85], np.float32)
            col = base[None] * (0.42 + 0.7 * trans)[:, None]
        a = 1 - np.exp(-dens * dz * absorb)
        sub_a = acc_a[live]
        w = (1 - sub_a) * a
        acc_c[live] += col * w[:, None]
        acc_a[live] = sub_a + w
    rgb = np.where(acc_a[..., None] > 1e-4, acc_c / np.maximum(acc_a[..., None], 1e-4), 0)
    edge_fade = np.clip((1 - np.maximum(np.abs(X), np.abs(Y))) * 12, 0, 1)
    alpha = acc_a * edge_fade
    return np.dstack([np.clip(rgb, 0, 1), alpha])


def sheet(kind, path):
    img = np.zeros((CELL * FRAMES, CELL * FRAMES, 4), np.float32)
    total = FRAMES * FRAMES
    for i in range(total):
        t = i / (total - 1)
        f = render(kind, t, 1.0 if kind == "explosion" else 2.0)
        y, x = divmod(i, FRAMES)
        img[y * CELL:(y + 1) * CELL, x * CELL:(x + 1) * CELL] = f
        print(kind, i + 1, "/", total, end="\r", flush=True)
    print()
    Image.fromarray((np.clip(img, 0, 1) * 255).astype(np.uint8), "RGBA").save(path)


if __name__ == "__main__":
    out = sys.argv[1] if len(sys.argv) > 1 else "assets/fx"
    os.makedirs(out, exist_ok=True)
    which = sys.argv[2:] or ["explosion", "smoke"]
    for k in which:
        sheet(k, os.path.join(out, k + ".png"))
