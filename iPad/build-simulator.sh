#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p dist
out="$PWD/dist/蟹You發財-iPad-Simulator.app"
[[ ! -e "$out" ]] || { echo "Move the previous simulator bundle before rebuilding."; exit 2; }
stage="$(mktemp -d "$PWD/dist/.ipad-stage.XXXXXX")"
trap 'rm -rf "$stage"' EXIT
sdk="$(xcrun --sdk iphonesimulator --show-sdk-path)"
xcrun --sdk iphonesimulator swiftc -swift-version 5 -O -sdk "$sdk" -target "$(uname -m)-apple-ios17.0-simulator"     iPad/WinterPad.swift App/ProjectLocale.swift -o "$stage/WinterPad"
cp Art/Cabin.jpg "$stage/"
cat > "$stage/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>org.annan.xieyoufacai.ipad</string>
<key>CFBundleExecutable</key><string>WinterPad</string>
<key>CFBundleName</key><string>蟹You發財💰</string>
<key>CFBundleDisplayName</key><string>蟹You發財💰</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>1</string>
<key>CFBundleShortVersionString</key><string>0.1.0</string>
<key>MinimumOSVersion</key><string>17.0</string>
<key>UIDeviceFamily</key><array><integer>2</integer></array>
<key>CFBundleSupportedPlatforms</key><array><string>iPhoneSimulator</string></array>
<key>UILaunchScreen</key><dict/>
</dict></plist>
PLIST
plutil -lint "$stage/Info.plist"
codesign -f -s - "$stage"
mv "$stage" "$out"
echo "$out (iPad Simulator only; not a device installer)"
