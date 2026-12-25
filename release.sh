#!/bin/zsh
# Makes an update in build/release: the zipped app and appcast.xml, the list the app checks.
# Usage: FEED_URL=https://.../appcast.xml DOWNLOAD_URL=https://.../ ./release.sh
# Put the version in VERSION first. Updates are signed with a key from the Keychain (account "padsnap");
# set KEY_FILE to use a file instead. Losing the key means installed apps refuse every later update.
set -euo pipefail
cd "$(dirname "$0")"
: ${FEED_URL:?} ${DOWNLOAD_URL:?}
swift package resolve
tools=.build/artifacts/sparkle/Sparkle/bin
if [[ -n "${KEY_FILE:-}" ]]; then key=(--ed-key-file "$KEY_FILE"); : ${PUBLIC_KEY:?}
else key=(--account padsnap); PUBLIC_KEY=$($tools/generate_keys --account padsnap -p); fi
export FEED_URL PUBLIC_KEY
./build.sh
out=${OUT:-build/release}; mkdir -p "$out"
ditto -c -k --sequesterRsrc --keepParent "${APP:-build/Padsnap.app}" "$out/Padsnap-${VERSION:-$(<VERSION)}.zip"
$tools/generate_appcast "${key[@]}" --download-url-prefix "$DOWNLOAD_URL" "$out"
echo "ready in $out"
