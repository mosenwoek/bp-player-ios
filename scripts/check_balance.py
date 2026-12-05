#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
check_balance.py — Swift 源码括号/字符串平衡检查

比正则粗暴剥离更准：逐字符扫描，正确处理
  - 行注释 //...、块注释 /* ... */（可嵌套）
  - 普通字符串 "..."，含转义与 \\( ) 插值（插值内是代码，单独计数）
  - 多行字符串 \"\"\"...\"\"\"
"""

import pathlib
import sys

PAIRS = {"{": "}", "(": ")", "[": "]"}
CLOSERS = {v: k for k, v in PAIRS.items()}


def scan(text: str, name: str) -> list[str]:
    issues: list[str] = []
    stack: list[tuple[str, int, int]] = []   # (char, line, col)
    i, line, col = 0, 1, 0
    n = len(text)

    def in_string_ctx(k):
        return [s[0] for s in stack if s[0] in ('"', '"""')]

    while i < n:
        c = text[i]
        nxt = text[i + 1] if i + 1 < n else ""

        # 换行
        if c == "\n":
            line += 1
            col = 0
            i += 1
            continue

        # 块注释（可嵌套）
        if c == "/" and nxt == "*":
            depth = 1
            i += 2
            col += 2
            while i < n and depth:
                if text[i] == "/" and i + 1 < n and text[i + 1] == "*":
                    depth += 1
                    i += 2
                    col += 2
                elif text[i] == "*" and i + 1 < n and text[i + 1] == "/":
                    depth -= 1
                    i += 2
                    col += 2
                else:
                    if text[i] == "\n":
                        line += 1
                        col = 0
                    else:
                        col += 1
                    i += 1
            continue

        # 行注释
        if c == "/" and nxt == "/":
            while i < n and text[i] != "\n":
                i += 1
                col += 1
            continue

        # 多行字符串
        if c == '"' and text.startswith('"""', i):
            i += 3
            col += 3
            closed = False
            while i < n:
                if text.startswith('\\"""', i):
                    i += 4
                    col += 4
                    continue
                if text.startswith('"""', i):
                    i += 3
                    col += 3
                    closed = True
                    break
                if text[i] == "\n":
                    line += 1
                    col = 0
                else:
                    col += 1
                i += 1
            if not closed:
                issues.append(f"{name}:{line}: 多行字符串未闭合")
            continue

        # 普通字符串
        if c == '"':
            i += 1
            col += 1
            closed = False
            while i < n:
                ch = text[i]
                if ch == "\\":
                    # 插值 \(  —— 里面的代码仍然要检查括号
                    if i + 1 < n and text[i + 1] == "(":
                        depth = 0
                        j = i + 1
                        while j < n:
                            if text[j] == "(":
                                depth += 1
                            elif text[j] == ")":
                                depth -= 1
                                if depth == 0:
                                    break
                            elif text[j] == "\n":
                                line += 1
                            j += 1
                        # 插值内容单独扫描
                        inner = text[i + 2:j]
                        issues += scan(inner, f"{name}:{line}(插值)")
                        i = j + 1
                        col += (j - i + 3)
                        continue
                    i += 2
                    col += 2
                    continue
                if ch == '"':
                    i += 1
                    col += 1
                    closed = True
                    break
                if ch == "\n":
                    issues.append(f"{name}:{line}: 字符串跨行未闭合")
                    break
                i += 1
                col += 1
            if not closed:
                issues.append(f"{name}:{line}: 字符串未闭合")
            continue

        # 括号
        if c in PAIRS:
            stack.append((c, line, col))
        elif c in CLOSERS:
            if not stack:
                issues.append(f"{name}:{line}:{col}: 多余的 '{c}'")
            else:
                op, ol, oc = stack.pop()
                if op != CLOSERS[c]:
                    issues.append(
                        f"{name}:{line}:{col}: '{c}' 与 {ol}:{oc} 的 '{op}' 不匹配")
        i += 1
        col += 1

    for op, ol, oc in stack:
        issues.append(f"{name}:{ol}:{oc}: '{op}' 未闭合")
    return issues


def main() -> int:
    root = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else "BPPlayer")
    files = sorted(root.rglob("*.swift"))
    all_issues: list[str] = []
    for f in files:
        all_issues += scan(f.read_text(encoding="utf-8"), str(f))

    if all_issues:
        print(f"✗ 发现 {len(all_issues)} 个问题：")
        for issue in all_issues:
            print("  " + issue)
        return 1

    print(f"✓ {len(files)} 个 Swift 文件全部平衡")
    return 0


if __name__ == "__main__":
    sys.exit(main())
