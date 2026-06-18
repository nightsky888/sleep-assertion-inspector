#!/bin/zsh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
APP="$ROOT/熄屏与睡眠阻止检查器.app"
CONTENTS="$APP/Contents"
MACOS="$CONTENTS/MacOS"
RESOURCES="$CONTENTS/Resources"
ICONSET="$ROOT/build/AppIcon.iconset"

rm -rf "$APP"
mkdir -p "$MACOS" "$RESOURCES" "$ROOT/build"

/usr/bin/swiftc "$ROOT/Sources/main.swift" -framework Cocoa -o "$MACOS/SleepAssertionInspector"
/usr/bin/swift "$ROOT/Tools/make_icon.swift" "$ICONSET"
/usr/bin/iconutil -c icns "$ICONSET" -o "$RESOURCES/AppIcon.icns"
cp "$ROOT/Info.plist" "$CONTENTS/Info.plist"
/usr/bin/codesign --force --sign - "$APP" >/dev/null

echo "$APP"
