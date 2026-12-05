#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
render_navbar.py — 用 Python 复现 NavBar 的几何，渲染预览图

目的：在真机验证前，先用同一套公式把导航栏画出来，
确认气泡位置、尺寸、拖尾是对的。

公式来源：BPPlayer/Views/NavBar.swift 的 bubble() 与 BubbleShape
"""

import math
import pathlib
from PIL import Image, ImageDraw

ROOT = pathlib.Path(__file__).resolve().parent.parent
OUT = ROOT / "motion-preview"
OUT.mkdir(exist_ok=True)

# 参数（iPhone 15：393pt 宽，@3x）
SCALE = 3
W_PT = 393 - 24          # 左右 padding 12
H_PT = 58
TABS = 4
DENSITY = 2.0

BG = (13, 14, 18)
CARD = (31, 34, 42)
ACCENT = (153, 163, 255)   # 0xFF99A3FF
TEXT = (243, 245, 250)
MUTED = (140, 146, 163)


def bezier_points(p0, p1, p2, p3, steps=24):
    out = []
    for i in range(steps + 1):
        t = i / steps
        mt = 1 - t
        x = (mt**3 * p0[0] + 3 * mt**2 * t * p1[0]
             + 3 * mt * t**2 * p2[0] + t**3 * p3[0])
        y = (mt**3 * p0[1] + 3 * mt**2 * t * p1[1]
             + 3 * mt * t**2 * p2[1] + t**3 * p3[1])
        out.append((x, y))
    return out


def bubble_polygon(center, half, height, tail, sign, rail_h):
    """对应 BubbleShape.path(in:)"""
    cy = rail_h * 0.5
    h = height
    px = center
    tip = -half - tail
    neck = -half * 0.48
    k = 0.55228475

    pts = [(px, cy - h)]
    # 顶 → 右（或左）
    pts += bezier_points((px, cy - h),
                         (px + sign * half * k, cy - h),
                         (px + sign * half, cy - h * k),
                         (px + sign * half, cy))
    # 右 → 底
    pts += bezier_points((px + sign * half, cy),
                         (px + sign * half, cy + h * k),
                         (px + sign * half * k, cy + h),
                         (px, cy + h))

    if tail <= 0.5:
        # 无拖尾：完整圆头
        pts += bezier_points((px, cy + h),
                             (px - sign * half * k, cy + h),
                             (px - sign * half, cy + h * k),
                             (px - sign * half, cy))
        pts += bezier_points((px - sign * half, cy),
                             (px - sign * half, cy - h * k),
                             (px - sign * half * k, cy - h),
                             (px, cy - h))
    else:
        taper = min(1, tail / (half * 0.65))
        fine = h * (0.48 - 0.41 * taper)
        pts += bezier_points((px, cy + h),
                             (px + sign * neck, cy + h),
                             (px + sign * (tip + tail * 0.34), cy + fine),
                             (px + sign * tip, cy))
        pts += bezier_points((px + sign * tip, cy),
                             (px + sign * (tip + tail * 0.21), cy - fine * 0.65),
                             (px + sign * neck, cy - h),
                             (px, cy - h))
    return pts


def draw_nav(active=0, trail_pt=0.0, sign=1.0, lift=0.0, search=False):
    w = W_PT * SCALE
    h = H_PT * SCALE
    pad = 12 * SCALE
    img = Image.new("RGB", (w + pad * 2, h + pad * 2), BG)
    d = ImageDraw.Draw(img, "RGBA")

    # 轨道
    d.rounded_rectangle([pad, pad, pad + w, pad + h],
                        radius=h // 2, fill=(*CARD, 220), outline=(255, 255, 255, 22), width=1)

    item_w = w / TABS
    centers = [item_w * (i + 0.5) for i in range(TABS)]

    # 气泡（全部在 pt 空间算，最后 ×SCALE）
    cx = centers[active]
    item_w_pt = W_PT / TABS
    half_pt = min(max(H_PT * 0.5 * 0.96, item_w_pt * 0.38 + 5 * lift), W_PT * 0.47)
    height_pt = max(1, H_PT * 0.5 + (-1.6 + 3.6 * lift))
    half = half_pt * SCALE
    height = height_pt * SCALE

    pts = bubble_polygon(cx, half, height, trail_pt * SCALE, sign, h)
    d.polygon(pts, fill=(255, 255, 255, 56))

    # 图标位置
    for i in range(TABS):
        ix = centers[i]
        iy = h // 2
        col = TEXT if i == active else MUTED
        r = 7 * SCALE // 2
        d.ellipse([ix - r, iy - r, ix + r, iy + r], outline=(*col, 255), width=2 * SCALE // 2 + 1)

    # 标签名
    names = ["首页", "观看", "服务器", "设置"]
    for i, n in enumerate(names):
        d.text((centers[i] - 12 * SCALE, h - 2 * SCALE), n,
               fill=(*MUTED, 255))

    return img


def main():
    frames = []
    # 静止
    frames.append(("静止（选中首页）", draw_nav(0, 0, 1, 0)))
    # 向右拖 30pt
    frames.append(("向右拖 30pt", draw_nav(1, 30, 1, 0.5)))
    # 向右拖 80pt（长拖尾）
    frames.append(("向右拖 80pt", draw_nav(2, 80, 1, 1.0)))
    # 向左拖
    frames.append(("向左拖 60pt", draw_nav(1, 60, -1, 0.8)))

    w = max(f[1].width for f in frames)
    hh = sum(f[1].height + 30 for f in frames)
    strip = Image.new("RGB", (w, hh), (8, 9, 12))
    d = ImageDraw.Draw(strip)
    y = 0
    for label, im in frames:
        d.text((8, y + 4), label, fill=(200, 205, 220))
        strip.paste(im, (0, y + 20))
        y += im.height + 30

    path = OUT / "navbar-strip.png"
    strip.save(path)
    print(f"✓ {path.relative_to(ROOT)}")
    print(f"  容器 {W_PT}pt × {H_PT}pt，每标签 {W_PT/TABS:.0f}pt")
    print(f"  气泡水平半径 {max(H_PT*0.5*0.96, W_PT/TABS*0.38):.1f}pt"
          f" / 垂直半径 {H_PT*0.5:.1f}pt")


if __name__ == "__main__":
    main()
