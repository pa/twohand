# The DMG window, for dmgbuild. The picture comes from draw.swift.
import os
app = os.environ['APP']
files = [app]
symlinks = {'Applications': '/Applications'}
icon = 'Artwork/AppIcon.icns'
background = 'Artwork/dmg.png'  # dmg@2x.png is picked up too
window_rect = ((200, 200), (660, 522))
icon_locations = {os.path.basename(app): (170, 125), 'Applications': (490, 125)}
icon_size = 112
text_size = 13
format = 'ULFO'
