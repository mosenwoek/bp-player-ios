#!/bin/sh
# build.sh —— BP Player iOS 构建脚本
#
# 必须在 macOS 上运行（Xcode 命令行工具）。Linux 无法编译 iOS。
#
# 用法：
#   ./scripts/build.sh                     # 编译模拟器版本，验证能过编译
#   ./scripts/build.sh device              # 编译真机 arm64 版本（未签名 .app）
#   ./scripts/build.sh archive             # 导出 ipa（需要签名配置）
#   TEAM_ID=ABCD1234 ./scripts/build.sh archive
#
set -e

ROOT=$(cd "$(dirname "$0")/.." && pwd)
cd "$ROOT"

PROJECT="BPPlayer.xcodeproj"
SCHEME="BPPlayer"
CONFIG="${CONFIG:-Release}"
MODE="${1:-simulator}"
OUT="$ROOT/build"

TEAM_ID="${TEAM_ID:-}"
BUNDLE_ID="${BUNDLE_ID:-com.mosenwoek.bpplayer}"
EXPORT_METHOD="${EXPORT_METHOD:-ad-hoc}"   # app-store | ad-hoc | development | enterprise

if ! command -v xcodebuild >/dev/null 2>&1; then
  echo "✗ 找不到 xcodebuild。iOS 只能在 macOS + Xcode 上编译。"
  echo "  在 Linux 上请改用 GitHub Actions（.github/workflows/build-ipa.yml）。"
  exit 1
fi

echo "== Xcode 版本"
xcodebuild -version

echo "== 重新生成工程（源码结构变化后必须执行）"
python3 scripts/gen_xcodeproj.py
python3 scripts/gen_assets.py

mkdir -p "$OUT"

case "$MODE" in
  simulator)
    echo "== 编译 iOS 模拟器版本（验证代码可编译）"
    xcodebuild \
      -project "$PROJECT" \
      -scheme "$SCHEME" \
      -configuration Debug \
      -sdk iphonesimulator \
      -destination 'generic/platform=iOS Simulator' \
      -derivedDataPath "$OUT/DerivedData" \
      CODE_SIGNING_ALLOWED=NO \
      build | tee "$OUT/build-sim.log" | tail -40
    APP="$OUT/DerivedData/Build/Products/Debug-iphonesimulator/BPPlayer.app"
    echo "✓ 产物：$APP"
    ;;

  device)
    echo "== 编译真机 arm64（不签名）"
    xcodebuild \
      -project "$PROJECT" \
      -scheme "$SCHEME" \
      -configuration "$CONFIG" \
      -sdk iphoneos \
      -destination 'generic/platform=iOS' \
      -derivedDataPath "$OUT/DerivedData" \
      CODE_SIGNING_ALLOWED=NO \
      CODE_SIGNING_REQUIRED=NO \
      build | tee "$OUT/build-device.log" | tail -40
    APP="$OUT/DerivedData/Build/Products/$CONFIG-iphoneos/BPPlayer.app"
    echo "✓ 未签名 .app：$APP"
    ;;

  archive)
    if [ -z "$TEAM_ID" ]; then
      echo "✗ 导出 ipa 需要 DEVELOPMENT_TEAM。"
      echo "  用法：TEAM_ID=你的TeamID ./scripts/build.sh archive"
      exit 1
    fi
    echo "== Archive（Team: $TEAM_ID, Bundle: $BUNDLE_ID）"
    xcodebuild \
      -project "$PROJECT" \
      -scheme "$SCHEME" \
      -configuration "$CONFIG" \
      -sdk iphoneos \
      -destination 'generic/platform=iOS' \
      -archivePath "$OUT/BPPlayer.xcarchive" \
      DEVELOPMENT_TEAM="$TEAM_ID" \
      PRODUCT_BUNDLE_IDENTIFIER="$BUNDLE_ID" \
      -allowProvisioningUpdates \
      archive | tee "$OUT/archive.log" | tail -40

    cat > "$OUT/ExportOptions.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>method</key>
    <string>$EXPORT_METHOD</string>
    <key>teamID</key>
    <string>$TEAM_ID</string>
    <key>signingStyle</key>
    <string>automatic</string>
    <key>stripSwiftSymbols</key>
    <true/>
    <key>compileBitcode</key>
    <false/>
    <key>destination</key>
    <string>export</string>
</dict>
</plist>
PLIST

    echo "== 导出 ipa"
    xcodebuild -exportArchive \
      -archivePath "$OUT/BPPlayer.xcarchive" \
      -exportPath "$OUT/ipa" \
      -exportOptionsPlist "$OUT/ExportOptions.plist" \
      -allowProvisioningUpdates | tail -30

    echo "✓ ipa："
    ls -lh "$OUT/ipa"/*.ipa
    ;;

  *)
    echo "未知模式：$MODE（可用：simulator | device | archive）"
    exit 1
    ;;
esac
