#!/usr/bin/env python3
"""يحوّل لقطات قدرات القائد (المصوّرة من داخل اللعبة بـ --shot-fxt=w_<قدرة>:1 — صورة السلاح نفسه) إلى صور بطاقات:
قص سينمائي 16:9، تدرّج لوني دافئ، تباين، إطار معتم (Vignette)، وأيقونة مربعة للأزرار.

الاستخدام:  python3 tools/power_art.py <مجلد اللقطات> assets/powers
"""
import os
import sys

from PIL import Image, ImageEnhance, ImageFilter
import numpy as np


def grade(im: Image.Image) -> Image.Image:
    im = ImageEnhance.Brightness(im).enhance(1.08)
    im = ImageEnhance.Contrast(im).enhance(1.06)
    im = ImageEnhance.Color(im).enhance(1.12)
    a = np.asarray(im).astype(np.float32) / 255.0
    # ظلال مائلة للأزرق الخفيف وإضاءات دافئة
    lum = a.mean(axis=2, keepdims=True)
    warm = np.array([1.06, 1.0, 0.9])
    cool = np.array([0.92, 0.97, 1.06])
    a = a * (cool + (warm - cool) * lum)
    h, w = a.shape[:2]
    yy, xx = np.mgrid[0:h, 0:w]
    d = np.sqrt(((xx - w / 2) / (w / 2)) ** 2 + ((yy - h / 2) / (h / 2)) ** 2)
    a *= (1.0 - 0.25 * np.clip(d - 0.55, 0, 1) ** 1.4)[..., None]
    return Image.fromarray((np.clip(a, 0, 1) * 255).astype(np.uint8))


def main() -> None:
    src, out = sys.argv[1], sys.argv[2]
    os.makedirs(out, exist_ok=True)
    for f in sorted(os.listdir(src)):
        if not f.endswith(".png"):
            continue
        k = f[:-4]
        im = Image.open(os.path.join(src, f)).convert("RGB")
        w, h = im.size
        # قص خفيف حول السلاح (مع هامش علوي للطائرات)
        cw, ch = int(w * 0.9), int(w * 0.9 * 9 / 16)
        x0, y0 = (w - cw) // 2, max(0, (h - ch) // 2 - int(h * 0.03))
        card = grade(im.crop((x0, y0, x0 + cw, y0 + ch)).resize((640, 360), Image.LANCZOS))
        card = card.filter(ImageFilter.UnsharpMask(radius=1.2, percent=60, threshold=2))
        card.save(os.path.join(out, k + ".jpg"), quality=86)
        s = min(cw, ch)
        icon = grade(im.crop((w // 2 - s // 2, y0 + (ch - s) // 2, w // 2 + s // 2, y0 + (ch - s) // 2 + s)).resize((160, 160), Image.LANCZOS))
        icon.save(os.path.join(out, k + "_icon.jpg"), quality=88)
        print("power art", k)


if __name__ == "__main__":
    main()
