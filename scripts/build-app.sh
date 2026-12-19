#!/usr/bin/env bash
# 生成 dist/Clasp.app：swift build → 组装 bundle → 签名。
#
#   ./scripts/build-app.sh                 # release 构建，ad-hoc 签名
#   CONFIG=debug ./scripts/build-app.sh    # debug 构建（带 clasp://debug-* 自检入口）
#   CLASP_SIGN_ID="我的证书" ./scripts/build-app.sh
#
# ad-hoc 签名的应用每次重新构建后，系统会把它当成新程序，屏幕录制和辅助功能权限要重新勾选；
# 用固定的签名身份（CLASP_SIGN_ID）可以避免。
set -euo pipefail
cd "$(dirname "$0")/.."

CONFIG="${CONFIG:-release}"
SIGN_ID="${CLASP_SIGN_ID:--}"
VERSION="${VERSION:-$(cat VERSION)}"
BUILD="$(git rev-list --count HEAD 2>/dev/null || echo 1)"
APP="dist/Clasp.app"

if [ "$CONFIG" = release ]; then
    swift build -c release --arch arm64 --arch x86_64
    BIN="$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)/Clasp"
else
    swift build -c debug
    BIN="$(swift build -c debug --show-bin-path)/Clasp"
fi

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Clasp"
sed -e "s/__VERSION__/$VERSION/" -e "s/__BUILD__/$BUILD/" Resources/Info.plist > "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

codesign --force --sign "$SIGN_ID" --identifier dev.clasp.app "$APP"
echo "已生成 $APP（$VERSION，build $BUILD，$CONFIG）"
