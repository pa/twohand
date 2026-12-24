#!/bin/zsh
# Builds build/Padsnap.app. Signing with a stable identity keeps the Accessibility grant across rebuilds.
set -euo pipefail
cd "$(dirname "$0")"
swift build -c release --product padsnap
app=build/Padsnap.app
rm -rf "$app"; mkdir -p "$app/Contents/MacOS"
cp .build/release/padsnap "$app/Contents/MacOS/padsnap"
cat > "$app/Contents/Info.plist" <<'P'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>local.padsnap</string>
<key>CFBundleName</key><string>Padsnap</string>
<key>CFBundleExecutable</key><string>padsnap</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.1</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>LSUIElement</key><true/>
</dict></plist>
P
id=$(security find-identity -v -p codesigning | awk '/Apple Development/ {print $2; exit}')
codesign --force --sign "${id:--}" "$app"
echo "built $app"
