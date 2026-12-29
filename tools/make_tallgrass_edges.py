#!/usr/bin/env python3
"""Tall-grass edge autotiles from the authentic RSE tile + flower-tile base
match + character outline pop. Run after import_generated.py.

- Base tile: assets/raw/rse_long_grass_16px.png (user-supplied authentic RSE
  sprite), upscaled nearest to 32x32 (centre crop).
- Edge variants tallgrass_edge_<mask>.png: mask bits N=1,E=2,S=4,W=8 where a
  SET bit means "neighbour is also tall grass" (interior side, opaque);
  clear bits get a 9px alpha feather so the mint grass beneath shows and
  the patch boundary blends instead of a hard rectangle.
- Interior (mask 15) flips already exist as tallgrass{,2,3,4}.png.
- flower.png: flower pixels from the old procedural flower tile composited
  onto the current generated grass.png so the base colour matches exactly.
- Characters: 1px dark outline + slight saturation/contrast at final 32x48,
  frame-1s re-derived by the leg-region swap.
"""
from PIL import Image, ImageFilter, ImageEnhance
import os

OUT = "assets/overworld"
FEATHER = 9


def load_rse_tile():
    src = "assets/raw/rse_long_grass_16px.png"
    im = Image.open(src).convert("RGBA")
    big = im.resize((32, int(im.height * 32 / im.width)), Image.NEAREST)
    y = (big.height - 32) // 2
    return big.crop((0, y, 32, y + 32))


def feathered(tile, mask):
    img = tile.copy()
    px = img.load()
    for y in range(32):
        for x in range(32):
            r, g, b, a = px[x, y]
            f = 1.0
            if not mask & 1:  # north neighbour not tall grass -> fade top
                f = min(f, min(1.0, y / FEATHER))
            if not mask & 4:  # south
                f = min(f, min(1.0, (31 - y) / FEATHER))
            if not mask & 8:  # west
                f = min(f, min(1.0, x / FEATHER))
            if not mask & 2:  # east
                f = min(f, min(1.0, (31 - x) / FEATHER))
            px[x, y] = (r, g, b, int(a * f))
    return img


def legs_swap(img):
    out = img.copy()
    region = img.crop((0, 30, 32, 48)).transpose(Image.FLIP_LEFT_RIGHT)
    out.paste(region, (0, 30), region)
    return out


def pop_outline(img):
    img = ImageEnhance.Color(img).enhance(1.12)
    img = ImageEnhance.Contrast(img).enhance(1.05)
    alpha = img.split()[3]
    expanded = alpha.filter(ImageFilter.MaxFilter(3))
    sil = Image.new("RGBA", img.size, (42, 38, 48, 255))
    out = Image.new("RGBA", img.size, (0, 0, 0, 0))
    out.paste(sil, (0, 0), expanded.point(lambda v: 255 if v > 0 else 0))
    out.paste(img, (0, 0), img)
    return out


def main():
    base = load_rse_tile()
    base.save(os.path.join(OUT, "tallgrass.png"))
    base.transpose(Image.FLIP_LEFT_RIGHT).save(os.path.join(OUT, "tallgrass2.png"))
    base.transpose(Image.ROTATE_180).save(os.path.join(OUT, "tallgrass3.png"))
    base.transpose(Image.FLIP_TOP_BOTTOM).save(os.path.join(OUT, "tallgrass4.png"))
    for mask in range(16):
        feathered(base, mask).save(os.path.join(OUT, f"tallgrass_edge_{mask}.png"))
    print("tallgrass edge variants written")

    # flower tile: flower pixels from the procedural backup onto generated grass
    grass = Image.open(os.path.join(OUT, "grass.png")).convert("RGBA")
    proc_flower = Image.open(os.path.join(OUT, "proc_backup", "flower.png")).convert("RGBA")
    out = grass.copy()
    gp, pp = out.load(), proc_flower.load()
    for y in range(32):
        for x in range(32):
            r, g, b, a = pp[x, y]
            is_pink_white = r > 170 and b > 110 and g > 90
            is_yellow = r > 180 and g > 160 and b < 130
            if is_pink_white or is_yellow:
                gp[x, y] = (r, g, b, a)
    out.save(os.path.join(OUT, "flower.png"))
    print("flower.png rebased onto generated grass")

    # characters: outline pop at final size, then re-derive frame-1s
    def loadg(name):
        return Image.open(os.path.join(OUT, name)).convert("RGBA")

    down0 = pop_outline(loadg("player_down_0.png"))
    up0 = pop_outline(loadg("player_up_0.png"))
    side0 = pop_outline(loadg("player_side_0.png"))
    prof0 = pop_outline(loadg("prof_down_0.png"))
    for name, im in [("player_down_0", down0), ("player_down_1", legs_swap(down0)),
                     ("player_up_0", up0), ("player_up_1", legs_swap(up0)),
                     ("player_side_0", side0), ("player_side_1", legs_swap(side0)),
                     ("player_left_0", side0.transpose(Image.FLIP_LEFT_RIGHT)),
                     ("player_left_1", legs_swap(side0).transpose(Image.FLIP_LEFT_RIGHT)),
                     ("prof_down_0", prof0), ("prof_down_1", legs_swap(prof0))]:
        im.save(os.path.join(OUT, name + ".png"))
    print("character outlines popped")

    # contact sheet for visual check
    sheet = Image.new("RGBA", (64 * 4 + 40, 48 + 16), (90, 90, 90, 255))
    for i, m in enumerate([0, 5, 10, 15]):
        t = feathered(base, m).resize((64, 64), Image.NEAREST)
        bg = Image.open(os.path.join(OUT, "grass.png")).resize((64, 64), Image.NEAREST)
        bg.paste(t, (0, 0), t)
        sheet.paste(bg, (i * 72 + 8, 8))
    sheet.save("/tmp/opencode/check_tallgrass_edges.png")
    print("contact sheet -> /tmp/opencode/check_tallgrass_edges.png")


if __name__ == "__main__":
    main()
