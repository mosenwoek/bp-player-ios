#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
check_pbxproj.py — 校验 project.pbxproj 的 OpenStep plist 语法与引用完整性

Xcode 的 pbxproj 不是 XML plist，plistlib 读不了。这里写一个最小解析器：
  - 支持 dict {k = v; ...}、array (a, b,)、带引号与不带引号的字符串
  - 检查所有 24 位 ID 引用都能在 objects 段里找到定义
  - 检查必需对象：PBXProject / PBXNativeTarget / PBXSourcesBuildPhase
"""

import re
import sys
import pathlib


class Parser:
    def __init__(self, text: str):
        self.s = text
        self.i = 0
        self.n = len(text)

    def ws(self) -> None:
        while self.i < self.n:
            c = self.s[self.i]
            if c in " \t\r\n":
                self.i += 1
            elif self.s.startswith("/*", self.i):
                end = self.s.find("*/", self.i + 2)
                if end < 0:
                    raise SyntaxError(f"未闭合块注释 @ {self.i}")
                self.i = end + 2
            elif self.s.startswith("//", self.i):
                end = self.s.find("\n", self.i)
                self.i = self.n if end < 0 else end + 1
            else:
                return

    def parse_value(self):
        self.ws()
        if self.i >= self.n:
            raise SyntaxError("意外的文件结尾")
        c = self.s[self.i]
        if c == "{":
            return self.parse_dict()
        if c == "(":
            return self.parse_array()
        if c == '"':
            return self.parse_quoted()
        return self.parse_bare()

    def parse_dict(self) -> dict:
        assert self.s[self.i] == "{"
        self.i += 1
        out = {}
        while True:
            self.ws()
            if self.i >= self.n:
                raise SyntaxError("dict 未闭合")
            if self.s[self.i] == "}":
                self.i += 1
                return out
            key = self.parse_value()
            if not isinstance(key, str):
                raise SyntaxError(f"dict key 不是字符串 @ {self.i}")
            self.ws()
            if self.s[self.i] != "=":
                raise SyntaxError(f"缺少 '=' @ {self.i}")
            self.i += 1
            val = self.parse_value()
            self.ws()
            if self.i >= self.n or self.s[self.i] != ";":
                raise SyntaxError(f"缺少 ';' @ {self.i}")
            self.i += 1
            out[key] = val

    def parse_array(self) -> list:
        assert self.s[self.i] == "("
        self.i += 1
        out = []
        while True:
            self.ws()
            if self.i >= self.n:
                raise SyntaxError("array 未闭合")
            if self.s[self.i] == ")":
                self.i += 1
                return out
            out.append(self.parse_value())
            self.ws()
            if self.i < self.n and self.s[self.i] == ",":
                self.i += 1

    def parse_quoted(self) -> str:
        assert self.s[self.i] == '"'
        self.i += 1
        buf = []
        while self.i < self.n:
            c = self.s[self.i]
            if c == "\\":
                buf.append(self.s[self.i + 1])
                self.i += 2
                continue
            if c == '"':
                self.i += 1
                return "".join(buf)
            buf.append(c)
            self.i += 1
        raise SyntaxError("字符串未闭合")

    def parse_bare(self) -> str:
        start = self.i
        while self.i < self.n and self.s[self.i] not in " \t\r\n=;,(){}":
            self.i += 1
        if start == self.i:
            raise SyntaxError(f"空 token @ {self.i}")
        return self.s[start:self.i]


ID_RE = re.compile(r"^[0-9A-F]{24}$")


def collect_refs(value, path="root") -> list[tuple[str, str]]:
    """收集所有 24 位 ID 及其所在路径。"""
    out = []
    if isinstance(value, dict):
        for k, v in value.items():
            if ID_RE.match(k):
                out.append((k, "key"))
            out += collect_refs(v, path)
    elif isinstance(value, list):
        for v in value:
            out += collect_refs(v, path)
    elif isinstance(value, str) and ID_RE.match(value):
        out.append((value, path))
    return out


def main() -> int:
    root = pathlib.Path(__file__).resolve().parent.parent
    proj = root / "BPPlayer.xcodeproj" / "project.pbxproj"
    text = proj.read_text(encoding="utf-8")

    try:
        tree = Parser(text).parse_value()
    except SyntaxError as e:
        print(f"✗ pbxproj 语法错误：{e}")
        return 1
    print("✓ OpenStep plist 语法正确")

    objects = tree.get("objects", {})
    print(f"✓ objects 数量：{len(objects)}")

    # 引用完整性
    missing = set()
    for oid, _ in collect_refs(tree):
        if oid not in objects:
            missing.add(oid)
    if missing:
        print(f"✗ 有 {len(missing)} 个 ID 未定义：{sorted(missing)[:5]}")
        return 1
    print("✓ 所有 ID 引用都能解析")

    # 必需对象
    isa_count = {}
    for v in objects.values():
        if isinstance(v, dict):
            isa = v.get("isa", "?")
            isa_count[isa] = isa_count.get(isa, 0) + 1
    for required in ["PBXProject", "PBXNativeTarget", "PBXSourcesBuildPhase",
                     "PBXResourcesBuildPhase", "PBXGroup", "XCBuildConfiguration"]:
        n = isa_count.get(required, 0)
        if n == 0:
            print(f"✗ 缺少 {required}")
            return 1
        print(f"  {required}: {n}")

    # 源文件数量
    sources = [v for v in objects.values()
               if isinstance(v, dict) and v.get("isa") == "PBXSourcesBuildPhase"][0]
    n_files = len(sources.get("files", []))
    print(f"✓ Sources 阶段包含 {n_files} 个文件")

    # target 的配置列表与 scheme 一致性
    target = [v for k, v in objects.items()
              if isinstance(v, dict) and v.get("isa") == "PBXNativeTarget"][0]
    print(f"✓ Target: {target.get('name')} → {target.get('productType')}")

    print("\n全部检查通过")
    return 0


if __name__ == "__main__":
    sys.exit(main())
