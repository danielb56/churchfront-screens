#!/usr/bin/env python3
"""Draws this version's app icon: a plain screen with three lines of words, in its own colours, so the
app is not mistaken for the one it is based on. Needs Pillow. Writes icon-1024.png and AppIcon.icns here."""
import os
from PIL import Image, ImageDraw

HERE = os.path.dirname(os.path.abspath(__file__))
SCALE = 4                                   # drawn large, then shrunk, so the edges are smooth
S = 1024 * SCALE
TILE = (100 * SCALE, 100 * SCALE, 924 * SCALE, 924 * SCALE)    # the macOS icon tile inside the 1024 canvas
GROUND, RIM = (16, 44, 38), (58, 92, 84)
CREAM, GOLD, DEEP_GOLD = (245, 236, 218), (226, 170, 78), (168, 122, 52)

def px(v): return int(round(v * SCALE))

img = Image.new("RGBA", (S, S), (0, 0, 0, 0))
d = ImageDraw.Draw(img)
d.rounded_rectangle(TILE, radius=px(186), fill=GROUND, outline=RIM, width=px(6))
# The screen.
d.rounded_rectangle((px(232), px(262), px(792), px(622)), radius=px(44), outline=CREAM, width=px(30))
# Three lines of words, centred.
for y, half, colour in ((352, 190, CREAM), (430, 150, GOLD), (508, 190, DEEP_GOLD)):
    d.rounded_rectangle((px(512 - half), px(y), px(512 + half), px(y + 42)), radius=px(21), fill=colour)
# The stand.
d.rectangle((px(486), px(622), px(538), px(716)), fill=DEEP_GOLD)
d.rounded_rectangle((px(372), px(706), px(652), px(752)), radius=px(23), fill=DEEP_GOLD)

icon = img.resize((1024, 1024), Image.LANCZOS)
icon.save(os.path.join(HERE, "icon-1024.png"))
icon.save(os.path.join(HERE, "AppIcon.icns"))
print("Wrote icon-1024.png and AppIcon.icns")
