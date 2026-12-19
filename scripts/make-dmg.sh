#!/bin/bash
# 把 build/Clasp.app 打成带「应用程序」快捷方式的 dmg。
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="$(cat VERSION)"
DMG="build/Clasp-$VERSION.dmg"
STAGE="build/dmg"

[ -d build/Clasp.app ] || ./scripts/build-app.sh

rm -rf "$STAGE" "$DMG"
mkdir -p "$STAGE"
cp -R build/Clasp.app "$STAGE/Clasp.app"
ln -s /Applications "$STAGE/Applications"
hdiutil create -volname "Clasp $VERSION" -srcfolder "$STAGE" -ov -format UDZO "$DMG" >/dev/null
rm -rf "$STAGE"
echo "built $DMG"
