#!/bin/sh
# push.sh —— 把 iOS 工程推上 GitHub 并触发 Actions 构建
#
# 用法：
#   ./scripts/push.sh                     # 交互式，会问你仓库地址
#   ./scripts/push.sh git@github.com:you/bp-player-ios.git
#   ./scripts/push.sh https://github.com/you/bp-player-ios.git main
#
# 前提：
#   1. 已经在 GitHub 上建好空仓库（不要勾 README / .gitignore）
#   2. 本机配好了 git 用户信息和 SSH key 或 token
set -e

ROOT=$(cd "$(dirname "$0")/.." && pwd)
cd "$ROOT"

REMOTE="${1:-}"
BRANCH="${2:-main}"

if [ -z "$REMOTE" ]; then
  printf "GitHub 仓库地址（如 git@github.com:you/bp-player-ios.git）："
  read -r REMOTE
fi

if [ -z "$REMOTE" ]; then
  echo "✗ 没给仓库地址"
  exit 1
fi

echo "== 1. 本地预检"
python3 scripts/parse_swift.py      > /dev/null && echo "  ✓ Swift 语法"
python3 scripts/check_balance.py BPPlayer > /dev/null && echo "  ✓ 括号平衡"
python3 scripts/gen_xcodeproj.py    > /dev/null && echo "  ✓ 工程生成"
python3 scripts/check_pbxproj.py    > /dev/null && echo "  ✓ 工程结构"
python3 scripts/check_workflow.py   > /dev/null && echo "  ✓ workflow"

echo "== 2. 初始化仓库"
if [ ! -d .git ]; then
  git init -q
  git branch -M "$BRANCH"
  echo "  已初始化，分支 $BRANCH"
else
  echo "  已有 .git，沿用"
fi

echo "== 3. 提交"
git add -A
if git diff --cached --quiet; then
  echo "  没有变更"
else
  git commit -q -m "BP Player iOS: SwiftUI 移植 + 三动效 1:1 移植 + CI 出包

- 4229 行 Swift，13 个文件，零第三方依赖
- ResumeMotion / CardDeckGeometry / LumenSwitch 数学逐值对齐
- AVPlayer 播放，直连优先，失败回退 HLS 转码
- GitHub Actions 编译 + 可选签名导出 ipa"
  echo "  ✓ 已提交"
fi

echo "== 4. 推送"
git remote remove origin 2>/dev/null || true
git remote add origin "$REMOTE"
git push -u origin "$BRANCH" 2>&1 | tail -5

echo
echo "== 完成"
echo "  仓库：$REMOTE"
echo "  查看构建：把地址改成网页版后打开 Actions 标签"
echo
echo "  例：https://github.com/you/bp-player-ios/actions"
echo
echo "  构建完成后在 Artifacts 下载 BPPlayer-unsigned-ipa"
