#!/bin/bash
set -euo pipefail

APP_NAME="Telegram Video Downloader"
EXEC_NAME="TelegramVideoDownloader"
PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
APP_DIR="$PROJECT_DIR/$APP_NAME.app"
MACOS_DIR="$APP_DIR/Contents/MacOS"
RESOURCES_DIR="$APP_DIR/Contents/Resources"
ICON_SRC="$APP_DIR/Contents/Resources/AppIcon.icns"
ICON_TMP=""

if [ -f "$ICON_SRC" ]; then
  ICON_TMP="$(mktemp -t appicon).icns"
  cp "$ICON_SRC" "$ICON_TMP"
fi

echo "==> [1/3] Compiling native macOS app (arm64, Cocoa/AppKit)"
rm -rf "$APP_DIR"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"

clang -fobjc-arc -O2 -Wall \
  -arch arm64 \
  -mmacosx-version-min=14.0 \
  -framework Cocoa \
  -framework AVFoundation \
  -framework CoreMedia \
  "$PROJECT_DIR/src/main.m" \
  -o "$MACOS_DIR/$EXEC_NAME"

echo "==> [2/3] Copying Info.plist and icon"
cp "$PROJECT_DIR/Info.plist" "$APP_DIR/Contents/Info.plist"
if [ -f "$PROJECT_DIR/Resources/AppIcon.icns" ]; then
  cp "$PROJECT_DIR/Resources/AppIcon.icns" "$RESOURCES_DIR/AppIcon.icns"
elif [ -n "$ICON_TMP" ] && [ -f "$ICON_TMP" ]; then
  cp "$ICON_TMP" "$RESOURCES_DIR/AppIcon.icns"
  rm -f "$ICON_TMP"
fi

echo "==> [3/3] Ad-hoc signing"
codesign --force --deep --sign - -r="designated => identifier \"com.tikacrazy.telegram-video-downloader\"" "$APP_DIR"

echo "✅ Built native macOS app: $APP_DIR"
