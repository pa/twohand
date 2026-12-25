"""Makes the README's moving picture, because GitHub does not play video files from a repository.
Usage: uvx --with pillow python Artwork/webp.py docs/demo.mp4 Artwork/demo.webp"""
import subprocess
import sys

from PIL import Image

source, out = sys.argv[1:]
fps, w, h = 30, 1000, 562
video = subprocess.Popen(["ffmpeg", "-loglevel", "error", "-i", source, "-vf", f"fps={fps},scale={w}:{h}:flags=lanczos,format=rgb24",
                          "-f", "rawvideo", "-"], stdout=subprocess.PIPE)
frames = []
while len(data := video.stdout.read(w * h * 3)) == w * h * 3:
    frames.append(Image.frombytes("RGB", (w, h), data))
# Whole milliseconds that add up to the real length.
times = [round((i + 1) * 1000 / fps) - round(i * 1000 / fps) for i in range(len(frames))]
frames[0].save(out, save_all=True, append_images=frames[1:], duration=times, loop=0, quality=75, method=3)
