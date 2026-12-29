#!/usr/bin/env python3
"""Full-map composite preview from the actual game assets + map data
(mirrors overworld.gd _build_map). Output: /tmp/opencode/preview_full.png"""
from PIL import Image, ImageDraw
import os

A = "assets/overworld"
COLS, ROWS, T = 48, 40, 64  # preview tile = 64px (2x game)

grid = [["."] * COLS for _ in range(ROWS)]


def set_tile(x, y, ch):
    grid[y][x] = ch


def set_rect(x, y, w, h, ch):
    for yy in range(y, y + h):
        for xx in range(x, x + w):
            grid[yy][xx] = ch


for x in range(COLS):
    set_tile(x, 0, "T"); set_tile(x, ROWS - 1, "T")
for y in range(ROWS):
    set_tile(0, y, "T"); set_tile(COLS - 1, y, "T")
set_rect(15, 6, 9, 7, "g")
for (x, y) in [(15, 6), (23, 6), (15, 12), (23, 12), (19, 6), (15, 9), (23, 10)]:
    set_tile(x, y, ".")
for (x, y) in [(14, 8), (24, 10), (18, 13), (21, 5)]:
    set_tile(x, y, "g")
set_rect(38, 5, 7, 7, "w")
for (x, y) in [(38, 5), (44, 5), (38, 11), (44, 11)]:
    set_tile(x, y, ".")
for yy in range(4, 13):
    for xx in range(37, 46):
        if grid[yy][xx] == ".":
            set_tile(xx, yy, "s")
set_rect(8, 8, 1, ROWS - 8, "p")
set_rect(3, 20, 42, 1, "p")
set_rect(18, 15, 3, 2, "d")
set_rect(24, 28, 4, 2, "d")
set_rect(12, 22, 3, 2, "d")
for (x, y) in [(5, 12), (11, 17), (17, 19), (21, 21), (29, 6), (35, 18), (43, 14), (7, 26),
              (18, 17), (19, 17), (18, 18), (24, 29), (25, 29)]:
    set_tile(x, y, ",")
for (x, y) in [(3, 3), (15, 3), (21, 4), (26, 4), (33, 3), (45, 3), (4, 10), (13, 14), (25, 13), (34, 14),
               (44, 16), (5, 24), (14, 26), (22, 24), (30, 27), (40, 26), (45, 28), (18, 29), (4, 17)]:
    set_tile(x, y, "T")
for (x, y) in [(12, 5), (25, 8), (36, 13), (17, 18), (24, 22), (42, 19), (29, 17), (32, 17), (34, 17)]:
    set_tile(x, y, "B")
for (x, y) in [(20, 15), (27, 23), (36, 28), (12, 28), (44, 24), (36, 6), (37, 12), (28, 24)]:
    set_tile(x, y, "r")
for x in range(28, 36):
    if x != 31:
        set_tile(x, 16, "F")
set_rect(8, 26, 25, 1, "p")
for x in range(3, 14):
    if x != 8:
        set_tile(x, 29, "F")
set_rect(3, 33, 5, 5, "g")
set_rect(10, 34, 10, 5, "g")
for (x, y) in [(4, 31), (13, 33), (20, 36), (23, 34), (9, 36), (17, 30), (24, 37), (12, 31)]:
    set_tile(x, y, "T")
for (x, y) in [(11, 37), (19, 32)]:
    set_tile(x, y, "r")
for (x, y) in [(6, 32), (21, 37)]:
    set_tile(x, y, "B")


def tile(name):
    return Image.open(os.path.join(A, name)).convert("RGBA")


def thash(x, y):
    return ((x + y * COLS) * 2654435761 + (x * 374761393 + y * 668265263)) & 0xFFFF


def gmask(x, y):
    def isg(xx, yy):
        return 0 <= xx < COLS and 0 <= yy < ROWS and grid[yy][xx] == "g"
    m = 0
    if isg(x, y - 1): m |= 1
    if isg(x + 1, y): m |= 2
    if isg(x, y + 1): m |= 4
    if isg(x - 1, y): m |= 8
    return m


img = Image.new("RGBA", (COLS * T, ROWS * T), (90, 166, 102, 255))
tex = {}
for n in ["grass", "grass2", "flower", "path", "water0", "tallgrass", "tallgrass2", "tallgrass3", "tallgrass4",
          "tree", "tree2", "tree3", "bush", "rock", "fence", "sign", "house", "house_big", "shop_big",
          "player_down_0", "prof_down_0", "npc_down_0"] + [f"tallgrass_edge_{i}" for i in range(16)]:
    tex[n] = tile(n + ".png").resize((T, T), Image.NEAREST) if n not in ("tree", "tree2", "tree3", "house_big", "shop_big", "house", "player_down_0", "prof_down_0", "npc_down_0") else tile(n + ".png")

for y in range(ROWS):
    for x in range(COLS):
        ch = grid[y][x]
        h = thash(x, y) / 65535.0
        base = tex["grass"] if h < 0.80 else tex["grass2"]
        if ch == "p":
            img.paste(base, (x * T, y * T))
            img.paste(tex["path"], (x * T, y * T), tex["path"])
        elif ch == "g":
            img.paste(base, (x * T, y * T))
            m = gmask(x, y)
            t = tex[f"tallgrass_edge_{m}"] if m != 15 else tex[["tallgrass", "tallgrass2", "tallgrass3", "tallgrass4"][thash(x, y) % 4]]
            img.paste(t, (x * T, y * T), t)
        elif ch == "w":
            img.paste(tex["water0"], (x * T, y * T))
        elif ch == "d":
            img.paste(tex["grass2"], (x * T, y * T))
        elif ch == "s":
            img.paste(tex["path"], (x * T, y * T))
        elif ch == ",":
            img.paste(tex["flower"], (x * T, y * T))
        elif ch == ".":
            hf = thash(x + 131, y + 197) / 65535.0
            img.paste(tex["flower"] if hf < 0.04 else base, (x * T, y * T))
        else:
            img.paste(base, (x * T, y * T))

drawables = []  # (y, image, x, y)
# buildings (game rects x2)
drawables.append(((2 + 6) * T, tex["house_big"].resize((448, 336), Image.NEAREST), 193 * 2, 94 * 2))
drawables.append(((21 + 6) * T, tex["shop_big"].resize((448, 336), Image.NEAREST), 961 * 2, 702 * 2))
drawables.append(((22 + 4) * T, tex["house"].resize((352, 288), Image.NEAREST), (2 * 32 - 8) * 2, (22 * 32 - 10) * 2))
for y in range(ROWS):
    for x in range(COLS):
        ch = grid[y][x]
        tb = (y + 1) * T
        if ch == "T":
            t = tex[["tree", "tree2", "tree3"][thash(x, y) % 3]].resize((160, 200), Image.NEAREST)
            drawables.append((tb + 8, t, x * T + 32 - 80, tb + 16 - 200))
        elif ch == "B":
            t = tex["bush"].resize((64, 64), Image.NEAREST)
            drawables.append((tb, t, x * T, (y + 1) * T - 64))
        elif ch == "r":
            t = tex["rock"].resize((64, 64), Image.NEAREST)
            drawables.append((tb, t, x * T, (y + 1) * T - 64))
        elif ch == "F":
            t = tex["fence"].resize((64, 64), Image.NEAREST)
            drawables.append((tb, t, x * T, (y + 1) * T - 64))
for (sx, sy) in [(9, 12), (9, 29)]:
    t = tex["sign"].resize((64, 64), Image.NEAREST)
    drawables.append(((sy + 1) * T, t, sx * T, sy * T))


def feet(tx, ty):
    return (tx * T + 32, ty * T + 60)


for (tx, ty, name) in [(8, 13, "player_down_0"), (10, 12, "prof_down_0"), (9, 35, "npc_down_0")]:
    fx, fy = feet(tx, ty)
    t = tex[name].resize((64, 96), Image.NEAREST)
    drawables.append((fy, t, fx - 32, fy - 96))

for _, im, x, y in sorted(drawables, key=lambda d: d[0]):
    img.paste(im, (x, y), im)

img.convert("RGB").save("/tmp/opencode/preview_full.png")
print("full preview:", img.size)
