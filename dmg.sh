#!/bin/zsh
# Puts the built app in a DMG whose window shows how to install it. Usage: ./dmg.sh [file.dmg]
set -euo pipefail
cd "$(dirname "$0")"
out=${1:-build/Twohand.dmg}
rm -f "$out"
APP=${APP:-build/Twohand.app} uvx --quiet dmgbuild==1.6.7 -s Artwork/dmg.py Twohand "$out" > /dev/null 2>&1
echo "built $out"
