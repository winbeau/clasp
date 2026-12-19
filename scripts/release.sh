#!/usr/bin/env bash
# 打发布产物：dist/Clasp-<版本>.dmg（拖进「应用程序」就能装）、同内容的 .zip 和 SHA256SUMS。
#
#   ./scripts/release.sh            # 版本号取自 VERSION 文件
#   VERSION=0.2.0 ./scripts/release.sh
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="${VERSION:-$(cat VERSION)}"
DMG="dist/Clasp-$VERSION.dmg"
ZIP="dist/Clasp-$VERSION.zip"

VERSION="$VERSION" ./scripts/build-app.sh

rm -f "$DMG" "$ZIP"

# zip：ditto 保留签名和符号链接，也不会塞进 ._ 文件
ditto -c -k --keepParent dist/Clasp.app "$ZIP"

# dmg：应用 + 指向「应用程序」的替身，挂载后拖过去就是安装
STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
ditto dist/Clasp.app "$STAGE/Clasp.app"
ln -s /Applications "$STAGE/Applications"
hdiutil create -quiet -volname "Clasp" -srcfolder "$STAGE" -ov -format UDZO "$DMG"

cd dist
shasum -a 256 "${DMG#dist/}" "${ZIP#dist/}" > SHA256SUMS

echo
echo "产物（$VERSION）："
ls -lh "${DMG#dist/}" "${ZIP#dist/}" SHA256SUMS | awk '{print "  " $9 "  " $5}'
