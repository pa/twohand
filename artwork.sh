#!/bin/zsh
# Redraws Artwork/AppIcon.icns and the DMG picture. Only needed after changing Artwork/draw.swift.
set -euo pipefail
cd "$(dirname "$0")/Artwork"
t=$(mktemp -d) && mkdir "$t/AppIcon.iconset"
swiftc -o "$t/draw" draw.swift
"$t/draw" "$t"
mv "$t"/icon_*.png "$t/AppIcon.iconset/"
iconutil -c icns "$t/AppIcon.iconset" -o AppIcon.icns
mv "$t"/dmg*.png .
rm -r "$t"
