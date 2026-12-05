#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
enable_mpv.py — 给 BPPlayer.xcodeproj 注入 MPVKit (SPM) 依赖

pbxproj 里加 SPM 依赖需要 4 个段：
  XCRemoteSwiftPackageReference     包地址 + 版本
  XCSwiftPackageProductDependency   产品名 → 包
  PBXBuildFile                     把产品塞进 Frameworks 阶段
  Frameworks 阶段的 files 列表

用法：
    python3 scripts/enable_mpv.py          # 启用（LGPL 版）
    python3 scripts/enable_mpv.py --gpl    # 启用 GPL 版（多 Samba 支持）
    python3 scripts/enable_mpv.py --off    # 关闭

关掉时同时移除 SWIFT_ACTIVE_COMPILATION_CONDITIONS 里的 ENABLE_MPV，
源码里所有 #if ENABLE_MPV 分支自动退化，不会编译失败。
"""

import argparse
import hashlib
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
PBX = ROOT / "BPPlayer.xcodeproj" / "project.pbxproj"

PACKAGE_URL = "https://github.com/mpvkit/MPVKit.git"
# 固定到具体版本，避免上游改动导致构建漂移
PACKAGE_VERSION = "1.1.0-n9.0.2"


def uid(*parts: str) -> str:
    return hashlib.sha1("|".join(parts).encode()).hexdigest()[:24].upper()


PKG_REF_ID = uid("pkgref", PACKAGE_URL)
PKG_PRODUCT_ID = uid("pkgproduct", "MPVKit")
BUILD_FILE_ID = uid("buildfile", "MPVKit.framework")


def remove_block(text: str, begin: str, end: str) -> str:
    return re.sub(re.escape(begin) + r".*?" + re.escape(end), "", text, flags=re.S)


def disable(text: str) -> str:
    # 移除 4 个段
    text = remove_block(text,
                        "/* Begin XCRemoteSwiftPackageReference section */",
                        "/* End XCRemoteSwiftPackageReference section */\n")
    text = remove_block(text,
                        "/* Begin XCSwiftPackageProductDependency section */",
                        "/* End XCSwiftPackageProductDependency section */\n")
    # 移除 build file 行
    text = re.sub(r"\t\t" + BUILD_FILE_ID + r" /\* MPVKit in Frameworks \*/ = \{[^}]*\};\n", "", text)
    # 移除 frameworks 阶段里的引用
    text = re.sub(r"\t\t\t\t" + BUILD_FILE_ID + r" /\* MPVKit in Frameworks \*/,\n", "", text)
    # 移除 packageReferences
    text = re.sub(r"\t\t\tpackageReferences = \(\n[^)]*?\);\n", "", text)
    # 去掉编译条件
    text = text.replace('SWIFT_ACTIVE_COMPILATION_CONDITIONS = "DEBUG $(inherited) ENABLE_MPV";',
                        'SWIFT_ACTIVE_COMPILATION_CONDITIONS = "DEBUG $(inherited)";')
    text = text.replace('SWIFT_ACTIVE_COMPILATION_CONDITIONS = "$(inherited) ENABLE_MPV";',
                        'SWIFT_ACTIVE_COMPILATION_CONDITIONS = "$(inherited)";')
    return text


def enable(text: str, product: str) -> str:
    text = disable(text)   # 先清干净，保证幂等

    pkg_product_id = uid("pkgproduct", product)

    # 1. build file + frameworks 阶段
    build_line = (f"\t\t{BUILD_FILE_ID} /* {product} in Frameworks */ = {{isa = PBXBuildFile; "
                  f"productRef = {pkg_product_id} /* {product} */; }};\n")
    text = text.replace("/* End PBXBuildFile section */",
                        build_line + "/* End PBXBuildFile section */")

    # frameworks 阶段 files = ( ... );
    def add_to_frameworks(m: re.Match) -> str:
        return m.group(1) + f"\t\t\t\t{BUILD_FILE_ID} /* {product} in Frameworks */,\n" + m.group(2)

    text = re.sub(r"(isa = PBXFrameworksBuildPhase;\n\t\t\tbuildActionMask = \d+;\n\t\t\tfiles = \(\n)(\t\t\t\);)", 
                  add_to_frameworks, text, count=1)

    # 2. packageReferences 挂到 PBXProject
    ref_line = f"\t\t\t\t{PKG_REF_ID} /* XCRemoteSwiftPackageReference \"MPVKit\" */,\n"
    if "packageReferences" not in text:
        text = re.sub(r"(\t\t\tproductRefGroup = [0-9A-F]{24} /\* Products \*/;\n)",
                      r"\1\t\t\tpackageReferences = (\n" + ref_line + "\t\t\t);\n", text, count=1)
    else:
        text = re.sub(r"(packageReferences = \(\n)", r"\1" + ref_line, text, count=1)

    # 3. 两个新段，插在 XCBuildConfiguration 之前
    new_sections = f"""/* Begin XCRemoteSwiftPackageReference section */
\t\t{PKG_REF_ID} /* XCRemoteSwiftPackageReference "MPVKit" */ = {{
\t\t\tisa = XCRemoteSwiftPackageReference;
\t\t\trepositoryURL = "{PACKAGE_URL}";
\t\t\trequirement = {{
\t\t\t\tkind = exactVersion;
\t\t\t\tversion = "{PACKAGE_VERSION}";
\t\t\t}};
\t\t}};
/* End XCRemoteSwiftPackageReference section */

/* Begin XCSwiftPackageProductDependency section */
\t\t{pkg_product_id} /* {product} */ = {{
\t\t\tisa = XCSwiftPackageProductDependency;
\t\t\tpackage = {PKG_REF_ID} /* XCRemoteSwiftPackageReference "MPVKit" */;
\t\t\tproductName = {product};
\t\t}};
/* End XCSwiftPackageProductDependency section */

"""
    text = text.replace("/* Begin XCBuildConfiguration section */",
                        new_sections + "/* Begin XCBuildConfiguration section */")

    # 4. 打开编译开关
    text = text.replace('SWIFT_ACTIVE_COMPILATION_CONDITIONS = "DEBUG $(inherited)";',
                        'SWIFT_ACTIVE_COMPILATION_CONDITIONS = "DEBUG $(inherited) ENABLE_MPV";')
    text = text.replace('SWIFT_ACTIVE_COMPILATION_CONDITIONS = "$(inherited)";',
                        'SWIFT_ACTIVE_COMPILATION_CONDITIONS = "$(inherited) ENABLE_MPV";')

    return text


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--gpl", action="store_true", help="使用 GPL 版 MPVKit")
    ap.add_argument("--off", action="store_true", help="关闭 MPV")
    args = ap.parse_args()

    if not PBX.exists():
        print("✗ 找不到 project.pbxproj，先跑 gen_xcodeproj.py")
        return 1

    text = PBX.read_text(encoding="utf-8")
    if args.off:
        text = disable(text)
        state = "关闭"
    else:
        # 产品必须选 MPVKit：它会带着 Libmpv / _FFmpeg 等 binaryTarget 一起链接。
        # 代码里 import Libmpv 靠的是传递依赖，xcframework 自带 modulemap。
        product = "MPVKit-GPL" if args.gpl else "MPVKit"
        text = enable(text, product)
        state = f"启用（{product}）"

    PBX.write_text(text, encoding="utf-8")
    print(f"✓ MPV 内核已{state}")
    print(f"  包：{PACKAGE_URL} @ {PACKAGE_VERSION}")
    print("  校验：python3 scripts/check_pbxproj.py")
    return 0


if __name__ == "__main__":
    sys.exit(main())
