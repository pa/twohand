#!/bin/zsh
# Makes a release in build/release/<version>: Twohand.dmg, which is both the download and the update, and appcast.xml,
# the list that installed apps check. It publishes nothing. GitHub runs it: see .github/workflows/release.yml.
# Updates are signed with a key from the Keychain (account "twohand"), or from KEY_FILE together with PUBLIC_KEY.
# Losing the key means installed apps refuse every later update.
set -euo pipefail
cd "$(dirname "$0")"
version=${VERSION:-$(<VERSION)}
# Both files are part of the release, under names that never change, so these addresses always lead to the newest one.
export FEED_URL=${FEED_URL:-https://github.com/pa/twohand/releases/latest/download/appcast.xml}
download=${DOWNLOAD_URL:-https://github.com/pa/twohand/releases/download/v$version/}
swift package resolve
tools=.build/artifacts/sparkle/Sparkle/bin
if [[ -n "${KEY_FILE:-}" ]]; then key=(--ed-key-file "$KEY_FILE"); : ${PUBLIC_KEY:?}
else key=(--account twohand); PUBLIC_KEY=$($tools/generate_keys --account twohand -p); fi
export PUBLIC_KEY VERSION=$version UNIVERSAL=1
./build.sh
out=${OUT:-build/release/$version}
rm -rf "$out"; mkdir -p "$out"
./dmg.sh "$out/Twohand.dmg"
$tools/generate_appcast "${key[@]}" --download-url-prefix "$download" -o "$out/appcast.xml" "$out"
echo "Ready: $out"
