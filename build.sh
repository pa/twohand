#!/bin/zsh
# Builds build/Padsnap.app. With FEED_URL and PUBLIC_KEY set, as release.sh does, the app updates itself from that feed.
# Signing with a stable identity keeps the Accessibility grant across rebuilds.
set -euo pipefail
cd "$(dirname "$0")"
swift build -c release --product padsnap
app=${APP:-build/Padsnap.app} version=${VERSION:-$(<VERSION)}
rm -rf "$app"; mkdir -p "$app/Contents/MacOS" "$app/Contents/Frameworks"
cp -R .build/release/Sparkle.framework "$app/Contents/Frameworks/"
cp .build/release/padsnap "$app/Contents/MacOS/padsnap"
cat > "$app/Contents/Info.plist" <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>${BUNDLE_ID:-local.padsnap}</string>
<key>CFBundleName</key><string>Padsnap</string>
<key>CFBundleExecutable</key><string>padsnap</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>$version</string>
<key>CFBundleVersion</key><string>$version</string>
${FEED_URL:+<key>SUFeedURL</key><string>$FEED_URL</string><key>SUPublicEDKey</key><string>$PUBLIC_KEY</string><key>SUEnableAutomaticChecks</key><true/><key>SUAutomaticallyUpdate</key><true/>}
${EXTRA_PLIST:-}
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>LSUIElement</key><true/>
</dict></plist>
P
id=$(security find-identity -v -p codesigning | awk '/Apple Development/ {print $2; exit}')
sparkle="$app/Contents/Frameworks/Sparkle.framework"
for part in "$sparkle"/Versions/B/XPCServices/*.xpc "$sparkle/Versions/B/Autoupdate" "$sparkle/Versions/B/Updater.app" "$sparkle" "$app"; do
  codesign --force --preserve-metadata=entitlements --sign "${id:--}" "$part" 2>/dev/null
done
codesign --verify --deep --strict "$app"
echo "built $app"
