#!/usr/bin/env python3
"""Composite design previews from the real asset PNGs + layout coordinates,
for when live screenshots aren't possible. Output to /tmp/opencode/."""
from PIL import Image, ImageDraw, ImageFont
import os

A = "assets/overworld"
B = "assets/sprites"
F = None
for p in ["/usr/share/fonts/TTF/DejaVuSans.ttf", "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf"]:
    if os.path.exists(p):
        F = p
        break


def font(size):
    return ImageFont.truetype(F, size) if F else ImageFont.load_default()


def tile(name):
    if not name.endswith(".png"):
        name = name + ".png"
    return Image.open(os.path.join(A, name)).convert("RGBA")


# ---------------------------------------------------------------- overworld
# Region around spawn/house, mirroring overworld.gd _build_map().
COLS, ROWS = 26, 19
grid = [["grass" if (x + y) % 2 == 0 else "grass2" for x in range(COLS)] for y in range(ROWS)]
for x in range(COLS):
    grid[0][x] = "tree"
for y in range(ROWS):
    grid[y][0] = "tree"
for x in range(15, 24):
    for y in range(6, 13):
        grid[y][x] = "tallgrass"
for y in range(8, ROWS):
    grid[y][8] = "path"
for x in range(3, COLS):
    grid[14][x] = "path"
for (x, y, t) in [(3, 3, "tree"), (13, 3, "tree"), (20, 2, "tree"), (13, 14, "tree")]:
    if t == "tree":
        grid[y][x] = "tree"
grid[12][5] = "flower"

S = 2
W, H = COLS * 32 * S, ROWS * 32 * S
img = Image.new("RGB", (W, H), (70, 130, 60))
for y in range(ROWS):
    for x in range(COLS):
        gname = "grass" if grid[y][x] == "tree" else grid[y][x]
        timg = tile(gname).resize((64, 64), Image.NEAREST)
        img.paste(timg, (x * 64, y * 64), timg)

drawables = []  # (y_sort, img, x, y)
house = tile("house_big.png").resize((512, 384), Image.NEAREST)
drawables.append((8 * 64 + 12, house, 364, 140))
tree = tile("tree.png").resize((128, 160), Image.NEAREST)
for y in range(ROWS):
    for x in range(COLS):
        if grid[y][x] == "tree":
            drawables.append(((y + 1) * 64 + 8, tree, x * 64 + 32 - 64, (y + 1) * 64 + 8 - 160))
sign = tile("sign.png").resize((64, 64), Image.NEAREST)
drawables.append((13 * 64, sign, 9 * 64, 12 * 64))
prof = tile("prof_down_0.png").resize((64, 96), Image.NEAREST)
drawables.append((12 * 64 + 60, prof, 10 * 64 + 32 - 32, 12 * 64 + 60 - 96))
player = tile("player_down_0.png").resize((64, 96), Image.NEAREST)
drawables.append((13 * 64 + 60, player, 8 * 64 + 32 - 32, 13 * 64 + 60 - 96))
for _, im, x, y in sorted(drawables, key=lambda d: d[0]):
    # soft drop shadow under the sprite base, as in-game
    sh = Image.new("RGBA", img.size, (0, 0, 0, 0))
    sd = ImageDraw.Draw(sh)
    cx, by = x + im.width // 2 + 8, y + im.height - 6
    sd.ellipse([cx - im.width // 3, by - 8, cx + im.width // 3, by + 8], fill=(20, 40, 20, 70))
    img.paste(Image.alpha_composite(img.convert("RGBA"), sh).convert("RGB"), (0, 0))
    img.paste(im, (x, y), im)

d = ImageDraw.Draw(img)
# tall-grass foreground over nothing (player not in grass here) - skip
# dialogue box mock (typewriter mid-line, speaker tag + portrait)
d.rectangle([16, H - 176, W - 16, H - 16], fill=(250, 248, 240), outline=(40, 38, 56), width=3)
d.rectangle([16, H - 176, W - 16, H - 16], outline=(40, 38, 56), width=3)
prof_face = tile("prof_down_0.png").resize((48, 64), Image.NEAREST)
img.paste(prof_face, (28, H - 162), prof_face)
d.text((92, H - 158), "Professor Hawthorne", font=font(30), fill=(89, 76, 140))
d.text((92, H - 104), "Oh! There you are. I was wondering when you'd visit Aurea Town. I'm Prof—",
       font=font(30), fill=(30, 30, 40))
img.save("/tmp/opencode/preview_overworld.png")

# ---------------------------------------------------------------- battle
W2, H2 = 1280, 720
b = Image.new("RGB", (W2, H2), (90, 130, 190))
bd = ImageDraw.Draw(b)
for i in range(28):
    t = i / 27
    col = tuple(int((1 - t) * a + t * c) for a, c in zip((76, 122, 199), (184, 212, 240)))
    bd.rectangle([0, t * 430, W2, (t + 1 / 28) * 430 + 1], fill=col)
bd.rectangle([0, 430, W2, H2], fill=(92, 140, 76))
bd.ellipse([-120, 428, 640, 496], fill=(110, 161, 92))
bd.ellipse([590, 428, 1450, 508], fill=(102, 153, 87))
bd.ellipse([76, 298, 504, 364], fill=(107, 158, 214))   # enemy platform underside
bd.ellipse([76, 290, 504, 356], fill=(194, 227, 245))   # rim
bd.ellipse([88, 292, 492, 352], fill=(224, 242, 253))   # surface
bd.ellipse([718, 362, 1202, 438], fill=(107, 158, 214))  # player underside
bd.ellipse([718, 354, 1202, 430], fill=(194, 227, 245))
bd.ellipse([732, 356, 1188, 428], fill=(224, 242, 253))

rook = Image.open(os.path.join(B, "front", "rookidee.png")).convert("RGBA").resize((320, 320), Image.NEAREST)
scor = Image.open(os.path.join(B, "back", "scorbunny.png")).convert("RGBA").resize((360, 360), Image.NEAREST)
b.paste(rook, (130, 90), rook)
b.paste(scor, (780, 120), scor)


def panel(x, y, w, h):
    bd.rectangle([x, y, x + w, y + h], fill=(246, 243, 236), outline=(40, 38, 56), width=3)


def hpbar(x, y, w, frac):
    bd.rectangle([x, y, x + w, y + 16], fill=(170, 170, 170))
    bd.rectangle([x, y, x + int(w * frac), y + 16], fill=(60, 190, 80))


panel(24, 18, 380, 100)
bd.text((40, 30), "Rookidee", font=font(28), fill=(30, 30, 40))
bd.text((320, 34), "Lv. 50", font=font(22), fill=(30, 30, 40))
hpbar(40, 70, 348, 0.62)
bd.text((300, 90), "71 / 114", font=font(20), fill=(30, 30, 40))

panel(812, 464, 428, 92)
bd.text((828, 476), "Scorbunny", font=font(28), fill=(30, 30, 40))
bd.text((1150, 480), "Lv. 50", font=font(22), fill=(30, 30, 40))
hpbar(828, 514, 396, 0.85)
bd.text((1110, 534), "107 / 126", font=font(20), fill=(30, 30, 40))

panel(16, 562, 1248, 158)
bd.text((36, 596), "Scorbunny used Ember!", font=font(30), fill=(30, 30, 40))
for (label, x, y) in [("FIGHT", 872, 580), ("BAG", 1030, 580), ("POKÉMON", 872, 646), ("RUN", 1030, 646)]:
    bd.rectangle([x, y, x + 190, y + 52], fill=(237, 232, 217), outline=(40, 38, 56), width=2)
    tw = sum(font(24).getlength(c) for c in label) if F else len(label) * 14
    bd.text((x + (190 - tw) / 2, y + 12), label, font=font(24), fill=(30, 30, 40))
b.save("/tmp/opencode/preview_battle.png")
print("previews written")
