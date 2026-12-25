#!/bin/zsh
# Makes docs/demo.mp4 again. Filming covers the main screen for about 40 seconds; needs ffmpeg, and Screen Recording for the terminal.
# Usage: ./film.sh [folder]. A folder that already has screen.mov is only edited again.
set -euo pipefail
cd "$(dirname "$0")"
t=${1:-$(mktemp -d)} parts=5
swift build -c release --product film
film=.build/release/film
[[ -f "$t/screen.mov" ]] || $film "$t"
ffmpeg -loglevel error -y -i "$t/screen.mov" -vf "fps=60,scale=2600:-2:flags=lanczos,tpad=stop_mode=clone:stop_duration=5" -c:v hevc_videotoolbox -q:v 80 -tag:v hvc1 "$t/even.mov"
rm -f "$t"/part*.mp4
jobs=()
for i in {0..$((parts - 1))}; do $film "$t" --edit $i $parts & jobs+=($!); done
for j in $jobs; do wait $j; done
for i in {0..$((parts - 1))}; do echo "file '$t/part$i.mp4'"; done > "$t/parts.txt"
ffmpeg -loglevel error -y -f concat -safe 0 -i "$t/parts.txt" -c:v libx264 -preset slow -crf 21 -colorspace bt709 -color_primaries bt709 -color_trc bt709 -movflags +faststart -an docs/demo.mp4
ffmpeg -loglevel error -y -ss 7 -i docs/demo.mp4 -frames:v 1 -q:v 3 docs/demo.jpg
ffmpeg -loglevel error -y -i docs/demo.mp4 -vf "fps=10,scale=880:-1:flags=lanczos,split[a][b];[a]palettegen=max_colors=128[p];[b][p]paletteuse=dither=none" Artwork/demo.gif
ls -lh docs/demo.* Artwork/demo.gif
