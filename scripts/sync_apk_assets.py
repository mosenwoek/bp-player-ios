#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
sync_apk_assets.py — 把 Android APK 里的 assets 原样搬到 iOS 工程

照搬清单：
  assets/liquid/*.agsl       液态玻璃 shader（作为文档保留，Metal 版另写）
  assets/opencc/*.gz         简繁转换词典
  assets/server-icons-local/ 17 个 GIF 服务器图标
  assets/shin-running.gif    进度条皮肤素材
  assets/cacert.pem          HTTPS 证书
  assets/capy_prefs.json     Capy 备份格式样本

用法：
    python3 scripts/sync_apk_assets.py /path/to/BP\\ PLAYER.apk
    python3 scripts/sync_apk_assets.py          # 默认读 /var/minis/attachments/uploads
"""

import pathlib
import shutil
import sys
import zipfile

ROOT = pathlib.Path(__file__).resolve().parent.parent
DEST = ROOT / "BPPlayer" / "Resources" / "AndroidAssets"

DEFAULT_APK = pathlib.Path("/var/minis/attachments/uploads/BP PLAYER.apk")

# 只搬这些前缀，dex/so/res 不要（so 在 iOS 用不了，dex 已转成 Swift）
WANTED = (
    "assets/liquid/",
    "assets/opencc/",
    "assets/server-icons-local/",
    "assets/licenses/",
)
WANTED_FILES = (
    "assets/cacert.pem",
    "assets/shin-running.gif",
    "assets/capy_prefs.json",
)


def main() -> int:
    apk = pathlib.Path(sys.argv[1]) if len(sys.argv) > 1 else DEFAULT_APK
    if not apk.exists():
        print(f"✗ 找不到 APK：{apk}")
        return 1

    DEST.mkdir(parents=True, exist_ok=True)

    copied = 0
    skipped = 0
    with zipfile.ZipFile(apk) as z:
        for name in z.namelist():
            if not name.startswith("assets/"):
                continue
            if name.endswith("/"):
                continue
            keep = name.startswith(WANTED) or name in WANTED_FILES
            if not keep:
                skipped += 1
                continue

            # 去掉 assets/ 前缀，按原子目录落盘
            rel = name[len("assets/"):]
            target = DEST / rel
            target.parent.mkdir(parents=True, exist_ok=True)
            with z.open(name) as src, open(target, "wb") as dst:
                shutil.copyfileobj(src, dst)
            copied += 1
            size = target.stat().st_size
            print(f"  {size:>9,} B  {rel}")

    total = sum(f.stat().st_size for f in DEST.rglob("*") if f.is_file())
    print(f"\n✓ 搬运完成：{copied} 个文件，跳过 {skipped} 个，共 {total / 1024 / 1024:.1f} MB")
    print(f"  目标：{DEST.relative_to(ROOT)}")
    print("\n注意：这些是二进制资源，需要再跑 gen_xcodeproj.py 才会进入 bundle。")
    return 0


if __name__ == "__main__":
    sys.exit(main())
