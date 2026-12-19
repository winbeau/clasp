#!/usr/bin/env bash
# 编译并装进「应用程序」，然后打开。
#
#   ./scripts/install.sh              # 构建 + 安装 + 打开
#   ./scripts/install.sh --uninstall  # 退出并删除应用（历史记录和设置保留）
set -euo pipefail
cd "$(dirname "$0")/.."

TARGET="/Applications/Clasp.app"

if [ "${1:-}" = "--uninstall" ]; then
    pkill -x Clasp 2>/dev/null || true
    rm -rf "$TARGET"
    echo "已删除 $TARGET。历史记录在 ~/Library/Application Support/Clasp，需要的话手动删除。"
    exit 0
fi

./scripts/build-app.sh
pkill -x Clasp 2>/dev/null || true
sleep 0.5
rm -rf "$TARGET"
ditto dist/Clasp.app "$TARGET"
open "$TARGET"
echo "已安装并打开 $TARGET。"
echo "首次使用请在「系统设置 › 隐私与安全性」里允许 Clasp 的「屏幕录制」和「辅助功能」。"
