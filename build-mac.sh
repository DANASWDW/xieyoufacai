#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
[[ "$(uname -s)" == Darwin ]] || { echo "需要在 macOS 上构建原生应用"; exit 2; }
xcrun --find swiftc >/dev/null || { echo "请使用装有 Xcode 命令行工具的 Mac"; exit 2; }
ARCH="$(uname -m)"
[[ "$ARCH" == arm64 || "$ARCH" == x86_64 ]] || exit 2
mkdir -p dist
OUT="dist/AnnanWinterDesk.app"
if [[ -e "$OUT" ]]; then
  echo "为避免覆盖现有应用，请先移走 $OUT"; exit 2
fi
STAGE="$(mktemp -d "$PWD/dist/.stage.XXXXXX")"
trap 'rm -rf "$STAGE"' EXIT
APP="$STAGE/AnnanWinterDesk.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
xcrun swiftc -swift-version 5 -O -target "$ARCH-apple-macos13.0" App/main.swift App/Season.swift App/Snowfall.swift App/WinterScene.swift App/DockWinter.swift App/SnowProfile.swift -o "$APP/Contents/MacOS/AnnanWinterDesk"
cp Art/WinterLullaby.wav "$APP/Contents/Resources/"
xcrun swift Art/MakeAppIcon.swift "$STAGE/WinterDesk.iconset"
iconutil -c icns "$STAGE/WinterDesk.iconset" -o "$APP/Contents/Resources/WinterDesk.icns"
cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "https://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>AnnanWinterDesk</string>
<key>CFBundleDisplayName</key><string>Annan 雪夜桌面</string>
<key>CFBundleIdentifier</key><string>org.annan.winterdesk</string>
<key>CFBundleExecutable</key><string>AnnanWinterDesk</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.8.1</string>
<key>CFBundleVersion</key><string>11</string>
<key>LSMinimumSystemVersion</key><string>13.0</string>
<key>CFBundleIconFile</key><string>WinterDesk.icns</string>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
plutil -lint "$APP/Contents/Info.plist"
codesign --force --sign - "$APP"
codesign --verify --strict "$APP"
mv "$APP" "$OUT"
echo "已构建 ${OUT}（本机签名，不是苹果公证）。"
