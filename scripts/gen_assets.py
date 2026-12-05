#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
gen_assets.py — 生成 AppIcon 与 AccentColor

按 Xcode 15+ 的「单尺寸」图标规范：只产出一张 1024×1024，
由 Xcode 自动切分所有尺寸。这样 Assets.xcassets 里不会出现
"unassigned children" 警告，也不用维护 15 张 PNG。

Pillow 绘图注意事项：
  ImageDraw 在 RGBA 图上直接画带 alpha 的颜色【不会混合】，
  必须分层后用 Image.alpha_composite 叠加。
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

    # 播放三角（顶点画小圆做圆角）
    cx, cy = size * 0.515, size * 0.5
    tri_w = size * 0.255
    tri_h = size * 0.30
    left = cx - tri_w * 0.45
    top = cy - tri_h / 2
    bottom = cy + tri_h / 2
    right = left + tri_w
    pts = [(left, top), (right, cy), (left, bottom)]

    # 阴影
    shadow = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    sd = ImageDraw.Draw(shadow)
    off = size * 0.010
    sd.polygon([(pts[0][0] + off, pts[0][1] + off),
                (pts[1][0] + off, pts[1][1] + off),
                (pts[2][0] + off, pts[2][1] + off)],
               fill=(0, 0, 0, 130))
    shadow = shadow.filter(ImageFilter.GaussianBlur(size * 0.018))
    img = Image.alpha_composite(img, shadow)

    # 三角本体（先画实心 + 顶点圆角）
    tri = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    td = ImageDraw.Draw(tri)
    td.polygon(pts, fill=(*ACCENT, 255))
    r = size * 0.012
    for (px, py) in pts:
        td.ellipse([px - r, py - r, px + r, py + r], fill=(*ACCENT, 255))

    # 垂直渐变覆盖，用三角本身做 alpha 蒙版，避免顶点冒尖
    grad = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    gd = ImageDraw.Draw(grad)
    for y in range(int(top) - 4, int(bottom) + 6):
        t = (y - top) / max(1, (bottom - top))
        col = tuple(int(ACCENT[i] + (ACCENT_DARK[i] - ACCENT[i]) * t) for i in range(3))
        gd.line([(0, y), (size, y)], fill=(*col, 255))
    grad.putalpha(tri.split()[3])
    img = Image.alpha_composite(img, grad)

    return img.convert("RGB")


def write_colorset(folder: pathlib.Path, rgb) -> None:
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

    # 清掉旧的分散尺寸，避免 unassigned children
    for old in icon_dir.glob("*.png"):
        old.unlink()

    make_icon(1024).save(icon_dir / "AppIcon-1024.png", "PNG")

    meta = {
        "images": [
            {
                "filename": "AppIcon-1024.png",
                "idiom": "universal",
                "platform": "ios",
                "size": "1024x1024",
            }
        ],
        "info": {"author": "xcode", "version": 1},
    }
    (icon_dir / "Contents.json").write_text(
        json.dumps(meta, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")

    write_colorset(ASSETS / "AccentColor.colorset", ACCENT)
    write_colorset(ASSETS / "LaunchBackground.colorset", BG_TOP)

    print("✓ AppIcon（单尺寸 1024）/ AccentColor / LaunchBackground 生成完毕")
    print(f"  目录: {ASSETS.relative_to(ROOT)}")


if __name__ == "__main__":
    main()
