#!/bin/zsh
# Makes a release in build/release/<version>: Twohand.dmg, which is both the download and the update, and docs/appcast.xml,
# the list that installed apps check. Put the version in VERSION first. It publishes nothing: see the last lines it prints.
# Updates are signed with a key from the Keychain (account "twohand"); set KEY_FILE to use a file instead.
# Losing the key means installed apps refuse every later update.
set -euo pipefail
cd "$(dirname "$0")"
version=${VERSION:-$(<VERSION)}
export FEED_URL=${FEED_URL:-https://pa.github.io/twohand/appcast.xml}
# The website downloads releases/latest/download/Twohand.dmg, so the file name must never change.
download=${DOWNLOAD_URL:-https://github.com/pa/twohand/releases/download/v$version/}
swift package resolve
tools=.build/artifacts/sparkle/Sparkle/bin
if [[ -n "${KEY_FILE:-}" ]]; then key=(--ed-key-file "$KEY_FILE"); : ${PUBLIC_KEY:?}
else key=(--account twohand); PUBLIC_KEY=$($tools/generate_keys --account twohand -p); fi
export PUBLIC_KEY VERSION=$version
./build.sh
out=${OUT:-build/release/$version} feed=${FEED:-docs/appcast.xml}
rm -rf "$out"; mkdir -p "$out"
./dmg.sh "$out/Twohand.dmg"
$tools/generate_appcast "${key[@]}" --download-url-prefix "$download" -o "$feed" "$out"
echo "Ready. To publish: make a GitHub release named v$version with $out/Twohand.dmg, then push $feed."
