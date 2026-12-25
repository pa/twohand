#!/bin/zsh
# Builds build/Twohand.app. With FEED_URL and PUBLIC_KEY set, as release.sh does, the app updates itself from that feed.
# UNIVERSAL=1 also builds for Intel. Signing with a stable identity keeps the Accessibility grant across rebuilds.
set -euo pipefail
cd "$(dirname "$0")"
build=(swift build -c release --product twohand)
[[ -z "${UNIVERSAL:-}" ]] || build+=(--arch arm64 --arch x86_64)
$build; bin=$($build --show-bin-path)
app=${APP:-build/Twohand.app} version=${VERSION:-$(<VERSION)}
rm -rf "$app"; mkdir -p "$app/Contents/MacOS" "$app/Contents/Frameworks" "$app/Contents/Resources"
cp Artwork/AppIcon.icns "$app/Contents/Resources/"
cp -R "$bin/Sparkle.framework" "$app/Contents/Frameworks/"
cp "$bin/twohand" "$app/Contents/MacOS/twohand"
cat > "$app/Contents/Info.plist" <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>${BUNDLE_ID:-io.github.pa.twohand}</string>
<key>CFBundleName</key><string>Twohand</string>
<key>CFBundleExecutable</key><string>twohand</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>$version</string>
<key>CFBundleVersion</key><string>$version</string>
${FEED_URL:+<key>SUFeedURL</key><string>$FEED_URL</string><key>SUPublicEDKey</key><string>$PUBLIC_KEY</string><key>SUEnableAutomaticChecks</key><true/><key>SUAutomaticallyUpdate</key><true/>}
${EXTRA_PLIST:-}
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>LSUIElement</key><true/>
</dict></plist>
P
# Our own certificate, made on this Mac. Every release needs the same one, or macOS asks for the permissions again.
id=$(security find-identity -p codesigning | awk '/"Twohand Signing"/ {print $2; exit}')
[[ -n "$id" ]] || echo "No 'Twohand Signing' certificate in the Keychain: permissions will not survive the next build." >&2
sparkle="$app/Contents/Frameworks/Sparkle.framework"
for part in "$sparkle"/Versions/B/XPCServices/*.xpc "$sparkle/Versions/B/Autoupdate" "$sparkle/Versions/B/Updater.app" "$sparkle" "$app"; do
  codesign --force --preserve-metadata=entitlements --sign "${id:--}" "$part" 2>/dev/null
done
codesign --verify --deep --strict "$app"
echo "built $app"
