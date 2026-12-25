#!/bin/zsh
# Films website/demo.mp4 again. Covers the main screen for about 40 seconds. Needs ffmpeg, and Screen Recording for the terminal.
set -euo pipefail
cd "$(dirname "$0")"
t=${1:-$(mktemp -d)}
swift build -c release --product film
.build/release/film "$t"
.build/release/film "$t" --panel
mkdir -p website
ffmpeg -loglevel error -y -i "$t/master.mp4" -c:v libx264 -preset veryslow -crf 23 -movflags +faststart -an website/demo.mp4
ffmpeg -loglevel error -y -ss 4.6 -i "$t/master.mp4" -frames:v 1 -q:v 3 website/demo.jpg
ls -lh website/demo.*
