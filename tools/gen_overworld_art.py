#!/usr/bin/env python3
"""Generate all overworld pixel art (tiles, objects, player/NPC) into
assets/overworld/. Deterministic (seeded) so re-runs are stable.
Tiles are 32x32; characters are drawn on a 24x32 grid scaled x2 (48x64).

Art direction: Pokemon Emerald-inspired GBA pixel art — dithered grass,
layered/scalloped tree canopies with baked ground shadows, shingled roofs,
plank walls with shading, outlined characters."""

from PIL import Image, ImageDraw, ImageFilter
import os, random

OUT = "assets/overworld"
os.makedirs(OUT, exist_ok=True)
rng = random.Random(1408)


def save(img, name):
    img.save(os.path.join(OUT, name))


def speckle(draw, w, h, colors, n=90, size=2, seed=1):
    r = random.Random(seed)
    for _ in range(n):
        x, y = r.randrange(w), r.randrange(h)
        draw.rectangle([x, y, x + size - 1, y + size - 1], fill=r.choice(colors))


def dither(draw, w, h, color, seed=3, density=0.5, block=2):
    """Checker-style dither dots of `color` over a base (GBA texture feel)."""
    r = random.Random(seed)
    for y in range(0, h, block):
        for x in range(0, w, block):
            pattern_on = ((x // block + y // block) % 2 == 0)
            if pattern_on and r.random() < density:
                draw.rectangle([x, y, x + block - 1, y + block - 1], fill=color)


def blade_cluster(draw, x, y, hgt, col_dark, col_light):
    draw.line([x, y, x, y - hgt], fill=col_dark, width=1)
    draw.line([x + 1, y, x + 2, y - hgt - 2], fill=col_light, width=1)
    draw.point((x + 2, y - hgt - 2), fill=col_light)


def add_outline(img, color=(30, 26, 36, 255)):
    alpha = img.split()[3]
    expanded = alpha.filter(ImageFilter.MaxFilter(3))
    sil = Image.new("RGBA", img.size, color)
    out = Image.new("RGBA", img.size, (0, 0, 0, 0))
    out.paste(sil, (0, 0), expanded.point(lambda a: 255 if a > 0 else 0))
    out.paste(img, (0, 0), img)
    return out


def ground_shadow(draw, cx, cy, rx, ry, alpha=80):
    draw.ellipse([cx - rx, cy - ry, cx + rx, cy + ry], fill=(24, 48, 24, alpha))


# ---------------------------------------------------------------- tiles


def grass_tile(flowers=False, seed=7):
    # Light mint GBA grass: low-contrast dither + tonal patches + pale flecks.
    img = Image.new("RGBA", (32, 32), (118, 198, 126, 255))
    d = ImageDraw.Draw(img)
    r = random.Random(seed + 7)
    for _ in range(3):
        x, y = r.randrange(22), r.randrange(24)
        d.ellipse([x, y, x + 12, y + 7], fill=(110, 190, 120, 255))
        x, y = r.randrange(22), r.randrange(24)
        d.ellipse([x, y, x + 9, y + 5], fill=(128, 208, 136, 255))
    dither(d, 32, 32, (104, 186, 116, 255), seed=seed, density=0.45)
    dither(d, 32, 32, (134, 212, 140, 255), seed=seed + 50, density=0.18)
    r2 = random.Random(seed + 200)
    for _ in range(18):
        x, y = r2.randrange(31), r2.randrange(31)
        d.point((x, y), fill=r2.choice([(150, 222, 158, 255), (96, 178, 108, 255)]))
    if flowers:
        for (x, y, col) in [(6, 8, (244, 120, 160)), (20, 14, (250, 220, 90)), (12, 24, (244, 120, 160)), (26, 26, (255, 255, 255))]:
            for dx, dy in [(0, 0), (2, 0), (0, 2), (2, 2)]:
                d.point((x + dx, y + dy), fill=col + (255,))
            d.point((x + 1, y + 1), fill=(255, 180, 60, 255))
    return img


def tall_grass_tile(fg_only=False, seed=99):
    # Transparent-edge tuft clusters: rounded pointed leaves radiating flat
    # on the ground plane over the grass beneath (drawn by the scene).
    import math as _m
    img = Image.new("RGBA", (32, 32), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    r = random.Random(seed)
    for _ in range(6):
        cx = r.randrange(5, 27)
        cy = r.randrange(5, 27)
        d.ellipse([cx - 3, cy - 2, cx + 3, cy + 2], fill=(44, 98, 46, 255))  # cluster core shadow
        for ang in (-90, -50, -10, 30, 70, 110, 160):
            length = r.randrange(6, 10)
            tx = cx + int(_m.cos(_m.radians(ang)) * length)
            ty = cy + int(_m.sin(_m.radians(ang)) * length * 0.75)
            d.polygon([(cx - 2, cy), (cx + 2, cy), (tx, ty)], fill=(84, 162, 88, 255))
            d.polygon([(cx - 1, cy), (cx, cy), (tx, ty)], fill=(128, 196, 124, 255))
    return img

def path_tile():
    # Transparent scalloped-edge dirt (grass shows at the wavy border when
    # the ground pass draws grass underneath), pebble-speckled interior.
    import math as _m
    img = Image.new("RGBA", (32, 32), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    d.rectangle([3, 3, 28, 28], fill=(222, 198, 150, 255))
    for x in range(3, 29, 5):  # scalloped top/bottom edges
        d.ellipse([x - 2, 0, x + 3, 6], fill=(222, 198, 150, 255))
        d.ellipse([x - 2, 26, x + 3, 32], fill=(222, 198, 150, 255))
    for y in range(3, 29, 5):  # scalloped left/right edges
        d.ellipse([0, y - 2, 6, y + 3], fill=(222, 198, 150, 255))
        d.ellipse([26, y - 2, 32, y + 3], fill=(222, 198, 150, 255))
    dither(d, 32, 32, (208, 184, 132, 255), seed=5, density=0.4)
    rng_path = random.Random(17)
    for _ in range(12):
        x, y = rng_path.randrange(27), rng_path.randrange(28)
        col = rng_path.choice([(200, 176, 126, 255), (234, 212, 162, 255)])
        d.ellipse([x, y, x + 3, y + 2], fill=col)
    return img

def water_tile(frame):
    img = Image.new("RGBA", (32, 32), (52, 112, 192, 255))
    d = ImageDraw.Draw(img)
    # vertical depth gradient bands
    for y0, col in [(0, (64, 128, 206, 255)), (10, (56, 120, 200, 255)), (21, (48, 106, 186, 255))]:
        d.rectangle([0, y0, 31, y0 + 10], fill=col)
    dither(d, 32, 32, (44, 98, 178, 255), seed=11, density=0.35)
    off = 6 if frame == 0 else 14
    for y in (8, 20):
        for x0 in (off, off - 16, off + 16):
            if 0 <= x0 < 24:
                d.line([x0, y, x0 + 8, y], fill=(150, 200, 244, 255), width=2)
                d.point((x0 + 3, y - 1), fill=(190, 222, 252, 255))
    return img



def wood_floor_tile():
    img = Image.new("RGBA", (32, 32), (168, 124, 80, 255))
    d = ImageDraw.Draw(img)
    tones = [(172, 128, 84, 255), (160, 118, 76, 255), (176, 132, 88, 255)]
    for row in range(4):
        y0 = row * 8
        d.rectangle([0, y0, 31, y0 + 7], fill=tones[row % 3])
        d.line([0, y0 + 7, 31, y0 + 7], fill=(120, 86, 52, 255), width=1)
        joint = (row * 11 + 6) % 32
        d.line([joint, y0, joint, y0 + 7], fill=(120, 86, 52, 255), width=1)
    r = random.Random(3)
    for _ in range(24):
        x, y = r.randrange(30), r.randrange(31)
        d.point((x, y), fill=(146, 106, 66, 255))
    return img

save(grass_tile(False, 7), "grass.png")
save(grass_tile(False, 21), "grass2.png")
save(grass_tile(True, 13), "flower.png")
save(tall_grass_tile(False, 99), "tallgrass.png")
save(tall_grass_tile(False, 7), "tallgrass2.png")
save(tall_grass_tile(False, 41), "tallgrass3.png")
save(tall_grass_tile(False, 83), "tallgrass4.png")
save(tall_grass_tile(True, 77), "tallgrass_fg.png")
save(path_tile(), "path.png")
save(water_tile(0), "water0.png")
save(water_tile(1), "water1.png")
save(wood_floor_tile(), "wood_floor.png")


# ---------------------------------------------------------------- objects



def tree_sprite(seed=4):
    # Grid-aligned canopy tree from above: lobed canopy (3 tones), visible
    # tapered trunk below canopy bottom, soft oval SE shadow.
    img = Image.new("RGBA", (64, 80), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    r = random.Random(seed)
    d.ellipse([10, 60, 62, 78], fill=(24, 48, 24, 80))
    # visible trunk below canopy
    d.polygon([(28, 52), (36, 52), (34, 79), (30, 79)], fill=(116, 80, 52, 255))
    d.rectangle([33, 52, 36, 79], fill=(90, 60, 38, 255))
    d.line([30, 56, 30, 76], fill=(140, 102, 68, 255), width=1)
    blobs = []
    for (cx, cy, rr) in [(32, 28, 24), (16, 40, 17), (48, 40, 17), (32, 48, 20)]:
        blobs.append((cx + r.randint(-3, 3), cy + r.randint(-2, 2), rr + r.randint(-2, 2)))
    for (cx, cy, rr) in blobs:  # dark south rim
        d.ellipse([cx - rr - 2, cy - rr + 2, cx + rr + 2, cy + rr + 4], fill=(34, 78, 36, 255))
    for (cx, cy, rr) in blobs:  # mid body
        d.ellipse([cx - rr, cy - rr, cx + rr, cy + rr], fill=(72, 150, 76, 255))
    for (cx, cy, rr) in [(26, 22, 12), (40, 34, 10), (24, 40, 9)]:  # yellow-green NW tops
        d.ellipse([cx - rr, cy - rr, cx + rr, cy + rr], fill=(128, 196, 110, 255))
    for (cx, cy, rr) in blobs:  # dark underside crescents
        d.ellipse([cx - rr + 4, cy + rr - 7, cx + rr - 4, cy + rr + 1], fill=(42, 96, 44, 255))
    for _ in range(28):
        x, y = r.randrange(10, 54), r.randrange(10, 58)
        d.rectangle([x, y, x + 2, y + 2], fill=r.choice([(140, 206, 120, 255), (52, 112, 52, 255), (96, 172, 96, 255)]))
    for _ in range(3):
        x, y = r.randrange(18, 46), r.randrange(20, 48)
        d.ellipse([x - 2, y - 2, x + 2, y + 2], fill=(224, 64, 64, 255))
        d.point((x - 1, y - 1), fill=(255, 160, 150, 255))
    return img

def bush_sprite():
    # TOP-DOWN shrub: flat overlapping leaf lobes seen from above.
    img = Image.new("RGBA", (32, 32), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    d.ellipse([3, 22, 30, 31], fill=(24, 48, 24, 80))  # cast shadow SE
    blobs = [(10, 18, 8), (17, 12, 9), (24, 18, 8), (16, 22, 7)]
    for (cx, cy, r) in blobs:
        d.ellipse([cx - r - 1, cy - r + 2, cx + r + 1, cy + r + 3], fill=(32, 76, 34, 255))
    for (cx, cy, r) in blobs:
        d.ellipse([cx - r, cy - r, cx + r, cy + r], fill=(58, 124, 58, 255))
    for (cx, cy, r) in [(12, 14, 5), (20, 11, 5)]:
        d.ellipse([cx - r, cy - r, cx + r, cy + r], fill=(92, 164, 92, 255))
    r = random.Random(8)
    for _ in range(16):
        x, y = r.randrange(3, 29), r.randrange(6, 26)
        d.rectangle([x, y, x + 1, y + 1], fill=r.choice([(110, 182, 104, 255), (42, 96, 44, 255)]))
    for (x, y) in [(10, 15), (20, 12), (16, 21)]:
        d.ellipse([x - 2, y - 2, x + 2, y + 2], fill=(244, 130, 170, 255))
        d.point((x - 1, y - 1), fill=(255, 200, 220, 255))
    return img

def rock_sprite():
    img = Image.new("RGBA", (32, 32), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    ground_shadow(d, 17, 27, 13, 3, 70)
    d.polygon([(4, 24), (7, 10), (17, 4), (28, 11), (29, 24)], fill=(150, 150, 158, 255), outline=(84, 84, 92, 255))
    d.polygon([(10, 11), (17, 5), (24, 10), (15, 15)], fill=(184, 184, 192, 255))  # top facet
    d.polygon([(7, 12), (15, 15), (13, 24), (5, 24)], fill=(138, 138, 148, 255))   # left facet
    d.polygon([(15, 15), (24, 10), (28, 24), (13, 24)], fill=(112, 112, 122, 255))  # right shade
    d.line([5, 25, 28, 25], fill=(70, 70, 78, 255), width=2)
    return img


def fence_sprite():
    img = Image.new("RGBA", (32, 32), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    ground_shadow(d, 16, 30, 15, 2, 60)
    for x in (3, 13, 23):
        d.polygon([(x, 5), (x + 4, 5), (x + 2, 0)], fill=(148, 104, 64, 255))
        d.rectangle([x, 5, x + 4, 30], fill=(140, 98, 60, 255))
        d.rectangle([x + 3, 5, x + 4, 30], fill=(110, 76, 46, 255))
        d.line([x + 1, 7, x + 1, 28], fill=(162, 120, 78, 255), width=1)
    for y in (11, 21):
        d.rectangle([0, y, 31, y + 3], fill=(166, 120, 76, 255))
        d.rectangle([0, y + 3, 31, y + 3], fill=(120, 84, 50, 255))
    return img


def sign_sprite():
    img = Image.new("RGBA", (32, 32), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    ground_shadow(d, 17, 30, 9, 2, 60)
    d.rectangle([14, 16, 18, 31], fill=(107, 74, 48, 255))
    d.rectangle([15, 16, 17, 31], fill=(128, 92, 62, 255))
    d.rectangle([2, 3, 30, 18], fill=(190, 144, 92, 255), outline=(96, 64, 38, 255), width=2)
    d.line([2, 10, 30, 10], fill=(150, 108, 66, 255), width=1)
    d.line([6, 8, 26, 8], fill=(110, 78, 46, 255), width=2)
    d.line([6, 14, 20, 14], fill=(110, 78, 46, 255), width=2)
    return img








def house_sprite(shop=False):
    # Strict orthographic top-down building (zero vanishing points, no
    # diagonal side walls): wide FLAT roof rectangle with horizontal
    # shingle rows, crisp eave shadow strip, SHORT front wall (1.5 tiles).
    # Canvas 256x192. Door centre x=90 (aligned by the scene to its tile).
    img = Image.new("RGBA", (256, 192), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    roof = [(202, 116, 96, 255), (212, 126, 104, 255), (220, 136, 110, 255), (228, 148, 120, 255)]
    if shop:
        roof = [(104, 152, 202, 255), (114, 164, 214, 255), (126, 176, 226, 255), (138, 188, 238, 255)]

    def shade(col, n):
        return tuple(max(0, c - n) for c in col[:3]) + (255,)

    # cast shadow (crisp SE offset rectangle under footprint)
    d.polygon([(20, 150), (232, 150), (244, 182), (32, 182)], fill=(24, 48, 24, 70))
    # east wall strip (thin, flat, darker)
    d.rectangle([228, 108, 244, 168], fill=(214, 196, 158, 255))
    d.line([(228, 108), (228, 168)], fill=(168, 146, 106, 255), width=2)
    # front wall: SHORT strip (1.5 tiles) below the eaves
    d.rectangle([16, 108, 228, 168], fill=(242, 228, 196, 255))
    for x in range(29, 228, 13):
        d.line([x, 110, x, 166], fill=(216, 198, 160, 255), width=1)
    d.rectangle([16, 158, 228, 168], fill=(226, 208, 170, 255))
    # chimney seen from above (small square on roof)
    d.rectangle([196, 28, 214, 46], fill=(164, 100, 84, 255))
    d.rectangle([201, 33, 209, 41], fill=(90, 60, 44, 255))
    # ROOF: wide flat rectangle, horizontal shingle rows, ridge line at top
    d.rectangle([8, 16, 248, 108], fill=roof[2])
    d.rectangle([8, 16, 248, 24], fill=roof[0])
    for y in (36, 48, 60, 72, 84, 96):
        d.line([8, y, 248, y], fill=shade(roof[2], 24), width=1)
    for row, y0 in enumerate((24, 36, 48, 60, 72, 84)):
        off = 8 if row % 2 else 0
        for x in range(16 + off, 248, 16):
            d.line([x, y0, x, y0 + 12], fill=shade(roof[2], 18), width=1)
    d.line([8, 16, 248, 16], fill=shade(roof[0], 28), width=2)
    # crisp eave shadow strip
    d.rectangle([8, 108, 248, 114], fill=(96, 72, 52, 255))
    # door in the short wall strip + step
    d.rectangle([78, 120, 102, 168], fill=(84, 52, 30, 255))
    d.rectangle([81, 123, 99, 168], fill=(136, 92, 56, 255))
    d.rectangle([84, 127, 96, 142], fill=(150, 102, 64, 255))
    d.ellipse([94, 146, 98, 150], fill=(240, 200, 90, 255))
    d.rectangle([74, 166, 106, 172], fill=(168, 164, 156, 255), outline=(110, 106, 98, 255), width=1)
    # windows in the wall strip
    x = 36
    d.rectangle([x - 6, 124, x - 1, 144], fill=(58, 124, 84, 255))
    d.rectangle([x + 25, 124, x + 30, 144], fill=(58, 124, 84, 255))
    d.rectangle([x, 124, x + 24, 144], fill=(96, 156, 210, 255), outline=(84, 52, 30, 255), width=2)
    d.rectangle([x + 3, 127, x + 21, 133], fill=(160, 206, 244, 255))
    d.line([x + 12, 124, x + 12, 144], fill=(84, 52, 30, 255), width=1)
    x = 140
    d.rectangle([x - 6, 124, x - 1, 144], fill=(58, 124, 84, 255))
    d.rectangle([x + 25, 124, x + 30, 144], fill=(58, 124, 84, 255))
    d.rectangle([x, 124, x + 24, 144], fill=(96, 156, 210, 255), outline=(84, 52, 30, 255), width=2)
    d.rectangle([x + 3, 127, x + 21, 133], fill=(160, 206, 244, 255))
    d.line([x + 12, 124, x + 12, 144], fill=(84, 52, 30, 255), width=1)
    # mailbox beside door
    d.rectangle([110, 150, 113, 166], fill=(107, 74, 48, 255))
    d.rectangle([106, 140, 122, 150], fill=(90, 110, 140, 255), outline=(60, 72, 96, 255), width=1)
    d.ellipse([117, 141, 121, 145], fill=(224, 64, 64, 255))
    # flower bed along wall base
    d.rectangle([16, 160, 228, 168], fill=(52, 104, 48, 255))
    fr = random.Random(5)
    for _ in range(26):
        fx = fr.randrange(18, 226)
        fy = fr.randrange(161, 167)
        col = fr.choice([(244, 120, 160, 255), (250, 220, 90, 255), (255, 255, 255, 255), (244, 130, 170, 255)])
        d.ellipse([fx - 2, fy - 2, fx + 2, fy + 2], fill=col)
    if shop:
        for i, x in enumerate(range(70, 110, 8)):
            d.rectangle([x, 114, x + 8, 124], fill=(224, 80, 80, 255) if i % 2 == 0 else (245, 240, 230, 255))
        d.rectangle([176, 118, 200, 136], fill=(250, 220, 90, 255), outline=(120, 84, 30, 255), width=2)
        d.line([180, 125, 196, 125], fill=(120, 84, 30, 255), width=2)
        d.line([185, 121, 185, 129], fill=(120, 84, 30, 255), width=2)
        d.line([192, 121, 192, 129], fill=(120, 84, 30, 255), width=2)
    d.rectangle([14, 166, 232, 172], fill=(150, 146, 140, 255))
    return img

save(tree_sprite(4), "tree.png")
save(tree_sprite(11), "tree2.png")
save(tree_sprite(23), "tree3.png")
save(bush_sprite(), "bush.png")
save(rock_sprite(), "rock.png")
save(fence_sprite(), "fence.png")
save(sign_sprite(), "sign.png")
save(house_sprite(), "house_big.png")
save(house_sprite(shop=True), "shop_big.png")


# ---------------------------------------------------------------- characters
def trainer(palette, facing, frame):
    # Drawn directly at 48x64 with ellipses/polygons (no blocky 2x grid):
    # rounded head + hair volume, shaded face/clothes, outlined finish.
    img = Image.new("RGBA", (48, 64), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)

    def C(rgb):
        return rgb + (255,)

    def shade(rgb, n):
        return tuple(max(0, c - n) for c in rgb) + (255,)

    def E(cx, cy, rx, ry, col):
        d.ellipse([cx - rx, cy - ry, cx + rx, cy + ry], fill=col)

    def R(x0, y0, x1, y1, col):
        d.rectangle([x0, y0, x1, y1], fill=col)

    hair = palette["hair"]
    skin = palette["skin"]
    top = palette["top"]
    bottom = palette["bottom"]
    shoe = palette["shoe"]
    cap = palette.get("cap")
    dress = bool(palette.get("dress"))
    is_prof = palette["top"] == (242, 242, 246)

    # --- legs & shoes (behind torso) ---
    if not dress:
        if frame == 0:
            R(16, 44, 23, 56, C(bottom)); R(25, 44, 32, 56, C(bottom))
            d.line([19, 46, 19, 54], fill=shade(bottom, 22), width=1)
            d.line([29, 46, 29, 54], fill=shade(bottom, 22), width=1)
            shoe_xs = [(19, 59), (28, 59)]
        elif facing == "side":
            d.polygon([(15, 44), (21, 44), (18, 56), (11, 56)], fill=C(bottom))
            d.polygon([(26, 44), (32, 44), (37, 56), (30, 56)], fill=C(bottom))
            shoe_xs = [(14, 59), (35, 59)]
        else:
            d.polygon([(15, 44), (21, 44), (18, 56), (11, 56)], fill=C(bottom))
            d.polygon([(27, 44), (33, 44), (36, 56), (29, 56)], fill=C(bottom))
            shoe_xs = [(14, 59), (34, 59)]
    else:
        shoe_xs = [(20, 59), (28, 59)]
    for (sx, sy) in shoe_xs:
        E(sx, sy, 6, 3, C(shoe))
        R(sx - 6, sy + 2, sx + 6, sy + 3, shade(shoe, 45))

    # --- torso ---
    R(21, 24, 27, 29, shade(skin, 14))  # neck
    if dress:
        d.polygon([(18, 28), (30, 28), (37, 52), (11, 52)], fill=C(top))
        d.polygon([(18, 28), (30, 28), (32, 36), (16, 36)], fill=shade(top, 16))
        R(12, 49, 36, 52, shade(top, 26))
        E(13, 34, 4, 7, C(top)); E(35, 34, 4, 7, C(top))  # sleeves
        E(13, 42, 3, 3, C(skin)); E(35, 42, 3, 3, C(skin))
    else:
        R(15, 28, 33, 45, C(top))
        E(16, 30, 4, 4, C(top)); E(32, 30, 4, 4, C(top))  # shoulders
        R(30, 28, 33, 45, shade(top, 18))  # right-side shading
        if is_prof:
            R(22, 31, 26, 45, (170, 190, 220, 255))
            d.polygon([(24, 31), (26, 31), (25, 39)], fill=(40, 80, 92, 255))  # tie
            d.polygon([(20, 28), (24, 33), (21, 36)], fill=shade(top, 20))
            d.polygon([(28, 28), (24, 33), (27, 36)], fill=shade(top, 20))
        else:
            R(22, 31, 26, 45, (240, 240, 240, 255))  # shirt
            d.line([24, 31, 24, 45], fill=shade(top, 30), width=1)
            if cap:  # backpack strap (player)
                d.line([17, 29, 29, 44], fill=(160, 70, 60, 255), width=3)
        R(11, 31, 15, 43, shade(top, 14)); R(33, 31, 37, 43, shade(top, 22))  # arms
        E(13, 45, 3, 3, C(skin)); E(35, 45, 3, 3, C(skin))

    # --- head ---
    E(14, 17, 3, 3, C(skin)); E(34, 17, 3, 3, C(skin))  # ears
    E(24, 16, 10, 11, C(skin))
    E(30, 19, 5, 8, shade(skin, 15))  # face right-side shading
    if facing == "up":
        E(24, 15, 10, 11, C(hair))
        E(16, 22, 4, 5, C(hair)); E(32, 22, 4, 5, C(hair))
        E(24, 8, 7, 4, shade(hair, 18))
    elif facing == "side":
        E(32, 19, 2, 2, C(skin))  # nose bump
        E(26, 18, 2, 3, (255, 255, 255, 255))
        E(27, 19, 1, 2, (36, 32, 40, 255))
        E(19, 10, 9, 6, C(hair))
        E(14, 16, 4, 8, C(hair))
    else:
        E(24, 9, 11, 7, C(hair))
        E(17, 13, 4, 3, C(hair)); E(24, 12, 4, 3, C(hair)); E(31, 13, 4, 3, C(hair))
        R(13, 12, 16, 21, C(hair)); R(32, 12, 35, 21, C(hair))  # sideburns
        E(19, 18, 2, 3, (255, 255, 255, 255)); E(29, 18, 2, 3, (255, 255, 255, 255))
        E(19, 19, 1, 2, (36, 32, 40, 255)); E(29, 19, 1, 2, (36, 32, 40, 255))
        d.line([23, 23, 25, 23], fill=(120, 70, 60, 255), width=1)
    if palette.get("long_hair"):
        R(11, 14, 15, 34, C(hair)); R(33, 14, 37, 34, C(hair))
    # --- cap (player) ---
    if cap:
        E(24, 8, 11, 6, C(cap))
        E(24, 11, 11, 3, shade(cap, 28))
        if facing == "down":
            E(24, 13, 12, 3, shade(cap, 38))
        elif facing == "side":
            d.polygon([(28, 10), (43, 12), (43, 15), (28, 14)], fill=shade(cap, 30))
        elif facing == "up":
            E(24, 12, 11, 3, shade(cap, 38))
    img = img.resize((32, 48), Image.NEAREST)
    return add_outline(img)


player_pal = {"hair": (74, 48, 32), "skin": (244, 200, 160), "top": (32, 150, 160),
              "bottom": (52, 64, 110), "shoe": (200, 60, 60), "cap": (206, 52, 52)}
npc_pal = {"hair": (232, 196, 96), "skin": (250, 210, 170), "top": (232, 120, 48),
           "bottom": (232, 120, 48), "shoe": (120, 70, 40), "dress": True, "long_hair": True}
prof_pal = {"hair": (200, 200, 206), "skin": (244, 204, 168), "top": (242, 242, 246),
            "bottom": (70, 72, 84), "shoe": (52, 52, 58)}

for facing in ("down", "up", "side"):
    for frame in (0, 1):
        save(trainer(player_pal, facing, frame), f"player_{facing}_{frame}.png")
        if facing == "down":
            save(trainer(npc_pal, facing, frame), f"npc_down_{frame}.png")
            save(trainer(prof_pal, facing, frame), f"prof_down_{frame}.png")
for frame in (0, 1):
    img = Image.open(os.path.join(OUT, f"player_side_{frame}.png"))
    save(img.transpose(Image.FLIP_LEFT_RIGHT), f"player_left_{frame}.png")

print("generated:", sorted(f for f in os.listdir(OUT) if f.endswith(".png")))
