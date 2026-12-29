#!/usr/bin/env python3
"""Generate Poke Ball sprites (48x48) into assets/balls/."""
from PIL import Image, ImageDraw
import os

OUT = "assets/balls"
os.makedirs(OUT, exist_ok=True)
S = 48
CX = CY = 24
R = 22


def ball(top_color, accent=None):
    img = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    # body
    d.pieslice([CX - R, CY - R, CX + R, CY + R], 180, 360, fill=top_color + (255,))
    d.pieslice([CX - R, CY - R, CX + R, CY + R], 0, 180, fill=(240, 240, 240, 255))
    # outline
    d.ellipse([CX - R, CY - R, CX + R, CY + R], outline=(40, 40, 48, 255), width=2)
    d.line([CX - R, CY, CX + R, CY], fill=(40, 40, 48, 255), width=3)
    if accent:
        d.pieslice([CX - R, CY - R, CX + R, CY + R], 205, 335, fill=accent + (255,))
    # center button
    d.ellipse([CX - 7, CY - 7, CX + 7, CY + 7], fill=(240, 240, 240, 255), outline=(40, 40, 48, 255), width=2)
    d.ellipse([CX - 3, CY - 3, CX + 3, CY + 3], fill=(200, 210, 220, 255))
    # shading
    d.ellipse([CX - 16, CY - 16, CX - 8, CY - 8], fill=top_color[:3] + (160,))
    return img


for name, top, accent in [
    ("poke", (224, 62, 52), None),
    ("great", (52, 96, 200), None),
    ("ultra", (46, 46, 52), (238, 192, 64)),
    ("master", (168, 64, 160), (240, 130, 200)),
]:
    ball(top, accent).save(os.path.join(OUT, f"{name}.png"))
print("balls:", sorted(os.listdir(OUT)))
