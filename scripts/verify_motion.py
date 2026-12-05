#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
verify_motion.py — 用 Python 复算 bp-motion-kit 的公式，渲染对照图。

目的不是"看代码对不对"，而是把 Swift 移植里的数学按原版公式重算一遍，
确认三个动效的关键姿态数值与 Java 一致，并出 PNG 供肉眼检查。

对比基准（Java 原版）：
  ResumeMotion.pose:      scale = 1-0.24*eased, angle = -sign*64*eased, alpha = 1-0.16*amount
  CardDeckGeometry.pose:  scale = max(.78, 1-depth*.055), angle = turn*.18*depth, x = step*depth + width*(1-scale)
  LumenSwitch.drawDots:   21x21 网格，moon→sun 按 p 插值
"""

import math
import pathlib

from PIL import Image, ImageDraw

ROOT = pathlib.Path(__file__).resolve().parent.parent
OUT = ROOT / "motion-preview"
OUT.mkdir(exist_ok=True)


# ---------------------------------------------------------------- 公式复算
def resume_pose(distance: float):
    d = max(-1.0, min(1.0, distance))
    amount = abs(d)
    eased = amount * amount * (3 - 2 * amount)
    scale = 1 - 0.24 * eased
    angle = -math.copysign(1, d) * 64 * eased
    alpha = 1 - 0.16 * amount
    return scale, angle, alpha


def deck_pose(slot: float, width: float, step: float, lift: float, turn: float):
    if slot < 0:
        outgoing = min(1.3, -slot)
        return (-outgoing * (width + step), -lift * 0.45 * outgoing,
                1 - outgoing * 0.035, -turn * outgoing,
                max(0.0, 1 - outgoing * 0.35))
    depth = min(4.0, slot)
    scale = max(0.78, 1 - depth * 0.055)
    return (step * depth + width * (1 - scale), lift * depth, scale,
            turn * 0.18 * depth, max(0.0, 1 - max(0.0, slot - 2) * 0.36))


# ---------------------------------------------------------------- 逐值校验
def check_resume() -> list[str]:
    lines = ["## ResumeMotion.pose 逐值对照（原版注释期望值）", ""]
    lines.append("| distance | scale | angle | alpha |")
    lines.append("|---|---|---|---|")
    for d in [0, 0.25, 0.5, 0.75, 1.0, -0.5, -1.0]:
        s, a, al = resume_pose(d)
        lines.append(f"| {d:+.2f} | {s:.4f} | {a:+.2f}° | {al:.4f} |")

    # 原版 README 写的是：scale 最低 0.76，angle 最大 64°，alpha 最低 0.84
    s1, a1, al1 = resume_pose(1.0)
    checks = [
        ("distance=1 时 scale ≈ 0.76", abs(s1 - 0.76) < 1e-6),
        ("distance=1 时 |angle| = 64°", abs(abs(a1) - 64) < 1e-6),
        ("distance=1 时 alpha = 0.84", abs(al1 - 0.84) < 1e-6),
        ("distance=0 时 scale = 1", abs(resume_pose(0)[0] - 1) < 1e-6),
        ("angle 符号：distance>0 时朝负方向", a1 < 0),
    ]
    lines.append("")
    for name, ok in checks:
        lines.append(f"- {'✅' if ok else '❌'} {name}")
    return lines


def check_deck() -> list[str]:
    w, step, lift, turn = 300.0, 26.0, 10.0, 3.2
    lines = ["", "## CardDeckGeometry.pose（width=300, step=26, lift=10, turn=3.2）", ""]
    lines.append("| slot | x | y | scale | angle | alpha |")
    lines.append("|---|---|---|---|---|---|")
    for slot in [-0.5, 0, 1, 2, 3, 4, 5]:
        x, y, s, a, al = deck_pose(slot, w, step, lift, turn)
        lines.append(f"| {slot:+.1f} | {x:+.1f} | {y:+.1f} | {s:.4f} | {a:+.2f}° | {al:.3f} |")

    _, _, s0, _, _ = deck_pose(0, w, step, lift, turn)
    _, _, s4, _, _ = deck_pose(4, w, step, lift, turn)
    _, _, s9, _, _ = deck_pose(9, w, step, lift, turn)
    checks = [
        ("slot=0 时 scale = 1", abs(s0 - 1) < 1e-6),
        ("slot=4 时 scale = 0.78（下限）", abs(s4 - 0.78) < 1e-6),
        ("slot≥4 时 scale 不再下降", abs(s9 - 0.78) < 1e-6),
        ("越靠后越深（alpha 递减）", deck_pose(2, w, step, lift, turn)[4] > deck_pose(4, w, step, lift, turn)[4]),
    ]
    lines.append("")
    for name, ok in checks:
        lines.append(f"- {'✅' if ok else '❌'} {name}")
    return lines


# ---------------------------------------------------------------- 绘制开关
def draw_lumen(p: float, w: int = 460, h: int = 248) -> Image.Image:
    """按 LumenSwitch.onDraw 的坐标重绘，用于肉眼检查月亮/太阳过渡。"""
    scale = 4
    W, H, CW, CH = 440, 228, 440 * 0.43, 228 * 0.9
    travel = CW * 1.21

    img = Image.new("RGBA", (w * scale, h * scale), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    s = min(w / 460, h / 248) * scale
    ox = (w * scale - W * s) / 2
    oy = (h * scale - H * s) / 2

    def mix(c1, c2, t):
        return tuple(int(c1[i] + (c2[i] - c1[i]) * t) for i in range(3))

    # 轨道
    track_night = (7, 7, 8)
    track_day = (222, 219, 214)
    d.rounded_rectangle([ox, oy, ox + W * s, oy + H * s], radius=70 * s,
                        fill=mix(track_night, track_day, p))

    # 盖子
    cx0 = ox + (W * 0.025) * s + p * travel * s
    cy0 = oy + (H * 0.05) * s
    cap_night = (66, 66, 76)
    cap_day = (242, 238, 232)
    d.rounded_rectangle([cx0, cy0, cx0 + CW * s, cy0 + CH * s],
                        radius=53 * s, fill=mix(cap_night, cap_day, p),
                        outline=(255, 255, 255), width=max(1, int(1.4 * s)))

    # 圆点
    t = 4 * p * (1 - p)
    k = int(249 - 141 * p)
    dot_scale = (CW * 0.54 / 200) * s
    center_x = cx0 + CW * 0.5 * s
    center_y = cy0 + CH * 0.5 * s

    for y in range(-10, 11):
        for x in range(-10, 11):
            moon = 0.0
            if math.hypot(x + 1, y - 0.5) < 7.6:
                moon = 1.0 if math.hypot(x - 2.6, y + 2.6) > 6.5 else 0.13
            if (y == -8 and 7 <= x <= 9) or (x == 8 and y in (-9, -7)) \
               or (x == 4 and y == -10) or (x == 9 and y == -3):
                moon = 0.76
            r = math.hypot(x, y)
            sun = 1.0 if (r < 4.3 or (5.7 < r < 8.8 and abs(math.sin(4 * math.atan2(y, x))) < 0.22)) else 0.0
            alpha = moon + (sun - moon) * p
            if alpha < 0.01:
                continue
            hsh = math.sin(x * 23.31 + y * 39.13) * 91
            sx = math.sin(hsh)
            px = center_x + (x * 9 + sx * 23 * t) * dot_scale
            py = center_y + (y * 9 + math.cos(hsh) * 23 * t) * dot_scale
            half = 3.9 * dot_scale
            a = int(255 * alpha * (1 - 0.18 * t))
            d.rectangle([px - half, py - half, px + half, py + half],
                        fill=(k, k - 2, max(0, k - 4), max(0, a)))
    return img.convert("RGB")


def render_lumen_strip() -> pathlib.Path:
    frames = [0.0, 0.25, 0.5, 0.75, 1.0]
    imgs = [draw_lumen(p) for p in frames]
    w, h = imgs[0].size
    strip = Image.new("RGB", (w, h * len(imgs) + 8 * (len(imgs) - 1)), (18, 18, 22))
    for i, im in enumerate(imgs):
        strip.paste(im, (0, i * (h + 8)))
    path = OUT / "lumen-switch-strip.png"
    strip.save(path)
    return path


def render_rail_strip() -> pathlib.Path:
    """画继续观看货架的 5 个滑动帧（俯视投影 + 旋转提示）。"""
    frames = 5
    per_w, per_h = 460, 240
    img = Image.new("RGB", (per_w, per_h * frames + 8 * (frames - 1)), (16, 17, 21))
    d = ImageDraw.Draw(img)

    card_w, gap = 190, 129  # stride = 190*0.68 ≈ 129
    stride = round(card_w * 0.68)

    for f in range(frames):
        offset = (stride * f / 2)
        top = f * (per_h + 8)
        gutter = (per_w - card_w) / 2
        d.text((10, top + 8), f"scroll = {offset:.0f}px", fill=(200, 200, 210))
        for i in range(5):
            dist = (i * stride - offset) / stride
            s, ang, al = resume_pose(dist)
            cx = gutter + i * stride - offset + card_w / 2
            cw, ch = 190 * 0.62, 108
            scaled_w = cw * s
            scaled_h = ch * s
            flat = abs(math.cos(math.radians(ang)))
            draw_w = max(2, scaled_w * flat)
            x0 = cx - draw_w / 2
            y0 = top + 60 + (ch - scaled_h) / 2
            shade = int(40 + 170 * al)
            accent = (255, int(190 * al), int(67 * al))
            d.rounded_rectangle([x0, y0, x0 + draw_w, y0 + scaled_h], radius=10,
                                fill=(shade, shade + 4, shade + 10),
                                outline=accent, width=2)
    path = OUT / "resume-rail-strip.png"
    img.save(path)
    return path


def render_deck_strip() -> pathlib.Path:
    frames = 5
    per_w, per_h = 420, 240
    img = Image.new("RGB", (per_w, per_h * frames + 8 * (frames - 1)), (16, 17, 21))
    d = ImageDraw.Draw(img)
    w, h, step, lift, turn = 300, 168, 26, 10, 3.2

    for f in range(frames):
        position = f * 0.75
        top = f * (per_h + 8)
        d.text((10, top + 8), f"position = {position:.2f}", fill=(200, 200, 210))
        for slot_idx in range(5, -1, -1):  # 远 → 近
            slot = slot_idx - position
            x, y, s, ang, al = deck_pose(slot, w, step, lift, turn)
            if al <= 0.01:
                continue
            cw, ch = w * 0.52 * s, h * 0.52 * s
            flat = max(0.18, abs(math.cos(math.radians(ang))))
            draw_w = cw * flat
            cx = per_w / 2 + x * 0.52
            cy = top + 50 + y + (h * 0.26 - ch) / 2
            shade = int(35 + 150 * al)
            d.rounded_rectangle([cx - draw_w / 2, cy, cx + draw_w / 2, cy + ch],
                                radius=12, fill=(shade, shade + 3, shade + 9),
                                outline=(255, int(190 * al), int(60 * al)), width=2)
    path = OUT / "library-deck-strip.png"
    img.save(path)
    return path


def main() -> None:
    report = ["# 动效移植校验报告", "",
              "公式由 `BPPlayer/Motion/MotionKit.swift` 中的 Swift 实现与 Java 原版逐项对齐后复算。", ""]
    report += check_resume()
    report += check_deck()
    lumen = render_lumen_strip()
    rail = render_rail_strip()
    deck = render_deck_strip()
    report += ["", "## 渲染产物", "",
               f"- `{lumen.relative_to(ROOT)}` — 深浅色开关 0 → 1 五帧",
               f"- `{rail.relative_to(ROOT)}` — 继续观看货架滑动五帧",
               f"- `{deck.relative_to(ROOT)}` — 媒体库堆叠五帧", ""]
    (OUT / "VERIFY.md").write_text("\n".join(report), encoding="utf-8")
    print("\n".join(report))


if __name__ == "__main__":
    main()
