#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
parse_swift.py — 用 tree-sitter 的 Swift 语法解析全部源码

这不是类型检查（SwiftUI 的 API 只有 Apple SDK 知道），
但能抓到所有语法级错误：括号、缺逗号、错误的关键字、残缺的表达式。

用法：
    python3 scripts/parse_swift.py
"""

import pathlib
import sys

from tree_sitter import Language, Parser
import tree_sitter_swift as tss

ERROR_NODE = "ERROR"
MISSING = "MISSING"


def walk(node, depth=0):
    yield node
    for child in node.children:
        yield from walk(child, depth + 1)


def main() -> int:
    root = pathlib.Path(__file__).resolve().parent.parent / "BPPlayer"
    files = sorted(root.rglob("*.swift"))
    if not files:
        print("找不到 Swift 文件")
        return 1

    parser = Parser(Language(tss.language()))
    total_errors = 0
    total_files = 0

    for path in files:
        source = path.read_bytes()
        tree = parser.parse(source)
        total_files += 1

        problems = []
        if tree.root_node.has_error:
            for node in walk(tree.root_node):
                if node.type == ERROR_NODE or node.is_missing:
                    row, col = node.start_point
                    snippet = source[node.start_byte:node.end_byte][:70].decode("utf-8", "replace")
                    problems.append((row + 1, col + 1, node.type, snippet))

        rel = path.relative_to(root.parent)
        if problems:
            total_errors += len(problems)
            print(f"\n✗ {rel}  ({len(problems)} 处)")
            for row, col, kind, snippet in problems[:8]:
                print(f"    {row}:{col}  {kind}  {snippet!r}")
            if len(problems) > 8:
                print(f"    …还有 {len(problems) - 8} 处")
        else:
            print(f"✓ {rel}")

    print(f"\n{'=' * 60}")
    if total_errors:
        print(f"✗ {total_files} 个文件，{total_errors} 处语法问题")
        return 1
    print(f"✓ {total_files} 个文件语法全部正确")
    return 0


if __name__ == "__main__":
    sys.exit(main())
