#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
APP_NAME="币安仓位悬浮窗"
APP="$ROOT/dist/$APP_NAME.app"
CACHE="$ROOT/.build/modulecache"

mkdir -p "$CACHE"

echo "==> 清理旧产物"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

echo "==> 编译 Swift"
HOST_ARCH="$(uname -m)"
if [ "$HOST_ARCH" = "arm64" ]; then
  TARGET="arm64-apple-macos13.0"
else
  TARGET="x86_64-apple-macos13.0"
fi
echo "    目标架构: $TARGET"
swiftc -O \
  -module-cache-path "$CACHE" \
  -target "$TARGET" \
  -framework AppKit \
  -framework SwiftUI \
  -framework Combine \
  -framework CryptoKit \
  -framework CFNetwork \
  -framework UserNotifications \
  "$ROOT"/Sources/*.swift \
  -o "$APP/Contents/MacOS/BinanceFloat"

echo "==> 组装 App Bundle"
cp "$ROOT/Resources/Info.plist" "$APP/Contents/Info.plist"
if [ -f "$ROOT/Resources/AppIcon.icns" ]; then
  cp "$ROOT/Resources/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
fi
printf 'APPL????' > "$APP/Contents/PkgInfo"

echo "==> 临时签名"
codesign --force --deep --sign - "$APP" >/dev/null

echo "==> 完成: $APP"
/usr/bin/codesign --verify --verbose "$APP" 2>&1 | tail -2
