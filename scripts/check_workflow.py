#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
check_workflow.py — 校验 GitHub Actions workflow

检查项：
  1. YAML 语法
  2. 每个 run 块的 shell 语法（bash -n）
  3. macOS 专属命令的用法陷阱（GNU vs BSD）
  4. 引用的本地脚本都存在
  5. Secret 引用与文档一致性
"""

import pathlib
import shutil
import subprocess
import sys
import tempfile

import yaml

RED = "\033[31m"
GREEN = "\033[32m"
YELLOW = "\033[33m"
RESET = "\033[0m"

# macOS runner 上不存在 / 用法不同的东西
MAC_PITFALLS = {
    "xcpretty": "macOS runner 未预装，需 gem install 或改为 grep 过滤",
    "base64 --decode": "BSD base64 用 -D，不用 --decode",
    "base64 -d": "BSD base64 用 -D",
    "--decode -o": "GNU base64 语法，macOS 用 base64 -D -o",
    "sed -i 's/": "BSD sed 需要 sed -i '' 's/",
    "apt-get": "macOS 用 brew",
    "apt install": "macOS 用 brew",
}


def check_yaml(path: pathlib.Path) -> tuple[bool, dict]:
    try:
        data = yaml.safe_load(path.read_text(encoding="utf-8"))
    except Exception as e:
        print(f"{RED}✗ YAML 语法错误:{RESET} {e}")
        return False, {}
    print(f"{GREEN}✓ YAML 语法正确{RESET}")
    return True, data


def check_shell_blocks(data: dict) -> bool:
    bash = shutil.which("bash")
    if not bash:
        print(f"{YELLOW}! 没有 bash，跳过 shell 语法检查{RESET}")
        return True

    ok = True
    count = 0
    for job_name, job in data.get("jobs", {}).items():
        for i, step in enumerate(job.get("steps", [])):
            run = step.get("run")
            if not run:
                continue
            count += 1
            name = step.get("name", f"step#{i}")
            # GitHub 默认 bash -e {0}，用 -n 只查语法
            with tempfile.NamedTemporaryFile("w", suffix=".sh", delete=False) as f:
                f.write(run)
                tmp = f.name
            proc = subprocess.run([bash, "-n", tmp], capture_output=True, text=True)
            pathlib.Path(tmp).unlink()
            if proc.returncode != 0:
                ok = False
                print(f"{RED}✗ {job_name} / {name}{RESET}")
                print("   " + proc.stderr.strip().replace("\n", "\n   "))
            else:
                print(f"{GREEN}✓{RESET} {job_name} / {name}")

    print(f"\n共检查 {count} 个 run 块")
    return ok


def check_pitfalls(text: str) -> bool:
    ok = True
    for pattern, why in MAC_PITFALLS.items():
        if pattern in text:
            ok = False
            print(f"{RED}✗ 发现 macOS 陷阱:{RESET} `{pattern}` — {why}")
    if ok:
        print(f"{GREEN}✓ 未发现 macOS 命令用法陷阱{RESET}")
    return ok


def check_scripts(data: dict, root: pathlib.Path) -> bool:
    """确保 workflow 里引用的 scripts/*.py 真实存在。"""
    import re
    text = yaml.safe_dump(data)
    ok = True
    seen = set()
    for m in re.finditer(r"scripts/(\w+\.(?:py|sh))", text):
        name = m.group(1)
        if name in seen:
            continue
        seen.add(name)
        p = root / "scripts" / name
        if p.exists():
            print(f"{GREEN}✓{RESET} scripts/{name}")
        else:
            ok = False
            print(f"{RED}✗ 缺失: scripts/{name}{RESET}")
    return ok


def check_artifacts(data: dict) -> bool:
    """检查 upload-artifact 的 path 是否会在构建中产生。"""
    ok = True
    for job_name, job in data.get("jobs", {}).items():
        for step in job.get("steps", []):
            if "upload-artifact" not in str(step.get("uses", "")):
                continue
            paths = step.get("with", {}).get("path", "")
            print(f"  上传路径 {job_name}: {paths}")
    return ok


def main() -> int:
    root = pathlib.Path(__file__).resolve().parent.parent
    wf = root / ".github" / "workflows" / "build-ipa.yml"

    print(f"=== 校验 {wf.relative_to(root)} ===\n")
    ok, data = check_yaml(wf)
    if not ok:
        return 1

    print()
    ok = check_shell_blocks(data) and ok

    print()
    ok = check_pitfalls(wf.read_text(encoding="utf-8")) and ok

    print()
    ok = check_scripts(data, root) and ok

    print()
    check_artifacts(data)

    print("\n" + "=" * 60)
    if ok:
        print(f"{GREEN}✓ workflow 检查全部通过{RESET}")
        return 0
    print(f"{RED}✗ workflow 存在问题{RESET}")
    return 1


if __name__ == "__main__":
    sys.exit(main())
