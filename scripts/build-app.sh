#!/bin/bash
# 构建 Clasp.app：swift build → 组装 bundle → 签名。
# 环境变量：
#   CONFIG          debug | release（默认 release）
#   CLASP_SIGN_ID   代码签名身份，默认 "-"（ad-hoc）
set -euo pipefail
cd "$(dirname "$0")/.."

CONFIG="${CONFIG:-release}"
SIGN_ID="${CLASP_SIGN_ID:--}"
VERSION="$(cat VERSION)"
BUILD="$(git rev-list --count HEAD 2>/dev/null || echo 1)"
APP="build/Clasp.app"

swift build -c "$CONFIG"
BIN="$(swift build -c "$CONFIG" --show-bin-path)/Clasp"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Clasp"
sed -e "s/__VERSION__/$VERSION/" -e "s/__BUILD__/$BUILD/" Resources/Info.plist > "$APP/Contents/Info.plist"

if [ ! -f Resources/AppIcon.icns ]; then
    swift scripts/make-icon.swift build/icon
    iconutil -c icns build/icon/AppIcon.iconset -o Resources/AppIcon.icns
fi
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

codesign --force --sign "$SIGN_ID" --identifier com.winbeau.clasp "$APP"
echo "built $APP ($VERSION, build $BUILD, $CONFIG)"
