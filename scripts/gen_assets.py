#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
gen_assets.py — 生成 AppIcon 与 AccentColor

用 PIL 画：深色渐变底 + 琥珀色播放键 + 玻璃高光。
注意：ImageDraw 在 RGBA 上直接画带 alpha 的颜色不会混合，必须分层 alpha_composite。
"""

import json
import pathlib
from PIL import Image, ImageDraw, ImageFilter

ROOT = pathlib.Path(__file__).resolve().parent.parent
ASSETS = ROOT / "BPPlayer" / "Resources" / "Assets.xcassets"

BG_TOP = (26, 28, 37)
BG_BOTTOM = (8, 9, 13)
ACCENT = (255, 190, 67)
ACCENT_DARK = (232, 152, 24)


def vertical_gradient(size: int, top, bottom) -> Image.Image:
    grad = Image.new("RGB", (1, size))
    for y in range(size):
        t = y / max(1, size - 1)
        grad.putpixel((0, y), tuple(int(top[i] + (bottom[i] - top[i]) * t) for i in range(3)))
    return grad.resize((size, size), Image.BILINEAR).convert("RGBA")


def radial_glow(size: int, center, radius, color, peak_alpha) -> Image.Image:
    layer = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    steps = 90
    for i in range(steps, 0, -1):
        r = radius * i / steps
        a = int(peak_alpha * (1 - i / steps) ** 1.6)
        if a <= 0:
            continue
        d.ellipse([center[0] - r, center[1] - r, center[0] + r, center[1] + r],
                  fill=(*color, a))
    return layer.filter(ImageFilter.GaussianBlur(radius * 0.18))


def make_icon(size: int = 1024) -> Image.Image:
    img = vertical_gradient(size, BG_TOP, BG_BOTTOM)

    # 暖光
    img = Image.alpha_composite(img, radial_glow(size, (size * 0.5, size * 0.44),
                                                 size * 0.55, ACCENT, 60))

    # 玻璃圆角板
    plate = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    pd = ImageDraw.Draw(plate)
    pad = size * 0.135
    pd.rounded_rectangle([pad, pad, size - pad, size - pad],
                         radius=size * 0.155,
                         fill=(255, 255, 255, 18),
                         outline=(255, 255, 255, 46),
                         width=max(1, int(size * 0.0035)))
    img = Image.alpha_composite(img, plate)

    # 播放三角几何（圆角化：用三个圆 + 多边形近似）
    cx, cy = size * 0.515, size * 0.5
    tri_w = size * 0.255
    tri_h = size * 0.30
    left = cx - tri_w * 0.45
    top = cy - tri_h / 2
    bottom = cy + tri_h / 2
    right = left + tri_w
    pts = [(left, top), (right, cy), (left, bottom)]

    # 三角阴影
    shadow = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    sd = ImageDraw.Draw(shadow)
    sd.polygon([(pts[0][0] + size * 0.008, pts[0][1] + size * 0.014),
                (pts[1][0] + size * 0.008, pts[1][1] + size * 0.014),
                (pts[2][0] + size * 0.008, pts[2][1] + size * 0.014)],
               fill=(0, 0, 0, 130))
    shadow = shadow.filter(ImageFilter.GaussianBlur(size * 0.018))
    img = Image.alpha_composite(img, shadow)

    # 三角本体：垂直渐变 + 圆角
    tri = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    td = ImageDraw.Draw(tri)
    td.polygon(pts, fill=(*ACCENT, 255))
    # 圆角：在顶点画圆
    r = size * 0.018
    for (px, py) in pts:
        td.ellipse([px - r, py - r, px + r, py + r], fill=(*ACCENT, 255))
    # 渐变叠加（用 alpha 蒙版实现）
    grad = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    gd = ImageDraw.Draw(grad)
    for y in range(int(top) - 4, int(bottom) + 6):
        t = (y - top) / max(1, (bottom - top))
        col = tuple(int(ACCENT[i] + (ACCENT_DARK[i] - ACCENT[i]) * t) for i in range(3))
        gd.line([(0, y), (size, y)], fill=(*col, 255))
    tri_alpha = tri.split()[3]
    grad.putalpha(tri_alpha)
    img = Image.alpha_composite(img, grad)

    # 顶部高光边
    hi = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    hd = ImageDraw.Draw(hi)
    hd.line([(pts[0][0], pts[0][1]), (pts[1][0] - size * 0.004, pts[1][1] - size * 0.004)],
            fill=(255, 246, 214, 150), width=max(2, int(size * 0.006)))
    hi = hi.filter(ImageFilter.GaussianBlur(size * 0.004))
    hi_alpha = hi.split()[3]
    # 只在三角内部生效
    masked = Image.composite(hi, Image.new("RGBA", (size, size), (0, 0, 0, 0)),
                             Image.composite(tri_alpha, Image.new("L", (size, size), 0), hi_alpha))
    img = Image.alpha_composite(img, masked)

    return img.convert("RGB")


def write_icon(path: pathlib.Path, size: int) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    make_icon(size).save(path, "PNG")


def write_colorset(folder: pathlib.Path, name: str, rgb) -> None:
    folder.mkdir(parents=True, exist_ok=True)
    meta = {
        "colors": [{
            "color": {
                "color-space": "srgb",
                "components": {
                    "alpha": "1.000",
                    "red": f"{rgb[0]/255:.3f}",
                    "green": f"{rgb[1]/255:.3f}",
                    "blue": f"{rgb[2]/255:.3f}",
                },
            },
            "idiom": "universal",
        }],
        "info": {"author": "xcode", "version": 1},
    }
    (folder / "Contents.json").write_text(
        json.dumps(meta, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")


def main() -> None:
    icon_dir = ASSETS / "AppIcon.appiconset"
    icon_dir.mkdir(parents=True, exist_ok=True)

    write_icon(icon_dir / "icon-1024.png", 1024)

    legacy = [
        ("icon-20@1x.png", 20), ("icon-20@2x.png", 40), ("icon-20@3x.png", 60),
        ("icon-29@1x.png", 29), ("icon-29@2x.png", 58), ("icon-29@3x.png", 87),
        ("icon-40@1x.png", 40), ("icon-40@2x.png", 80), ("icon-40@3x.png", 120),
        ("icon-60@2x.png", 120), ("icon-60@3x.png", 180),
        ("icon-76@1x.png", 76), ("icon-76@2x.png", 152),
        ("icon-83.5@2x.png", 167),
    ]
    for name, size in legacy:
        write_icon(icon_dir / name, size)

    images = [
        {"filename": "icon-1024.png", "idiom": "universal", "platform": "ios", "size": "1024x1024"},
        {"filename": "icon-20@1x.png", "idiom": "iphone", "scale": "1x", "size": "20x20"},
        {"filename": "icon-20@2x.png", "idiom": "iphone", "scale": "2x", "size": "20x20"},
        {"filename": "icon-20@3x.png", "idiom": "iphone", "scale": "3x", "size": "20x20"},
        {"filename": "icon-29@1x.png", "idiom": "iphone", "scale": "1x", "size": "29x29"},
        {"filename": "icon-29@2x.png", "idiom": "iphone", "scale": "2x", "size": "29x29"},
        {"filename": "icon-29@3x.png", "idiom": "iphone", "scale": "3x", "size": "29x29"},
        {"filename": "icon-40@1x.png", "idiom": "iphone", "scale": "1x", "size": "40x40"},
        {"filename": "icon-40@2x.png", "idiom": "iphone", "scale": "2x", "size": "40x40"},
        {"filename": "icon-40@3x.png", "idiom": "iphone", "scale": "3x", "size": "40x40"},
        {"filename": "icon-60@2x.png", "idiom": "iphone", "scale": "2x", "size": "60x60"},
        {"filename": "icon-60@3x.png", "idiom": "iphone", "scale": "3x", "size": "60x60"},
        {"filename": "icon-76@1x.png", "idiom": "ipad", "scale": "1x", "size": "76x76"},
        {"filename": "icon-76@2x.png", "idiom": "ipad", "scale": "2x", "size": "76x76"},
        {"filename": "icon-83.5@2x.png", "idiom": "ipad", "scale": "2x", "size": "83.5x83.5"},
    ]
    meta = {"images": images, "info": {"author": "xcode", "version": 1}}
    (icon_dir / "Contents.json").write_text(
        json.dumps(meta, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")

    write_colorset(ASSETS / "AccentColor.colorset", "AccentColor", ACCENT)
    write_colorset(ASSETS / "LaunchBackground.colorset", "LaunchBackground", BG_TOP)

    print("✓ AppIcon / AccentColor / LaunchBackground 生成完毕")
    print(f"  目录: {ASSETS.relative_to(ROOT)}")


if __name__ == "__main__":
    main()
