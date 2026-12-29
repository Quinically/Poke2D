#!/usr/bin/env python3
"""Import user-generated Nano Banana sprites from /home/xero/Pictures/FYAI
into assets/overworld/ at exact game sizes (nearest-neighbor, white keyed
out). Run AFTER gen_overworld_art.py if that is ever re-run (it would
overwrite these names with procedural versions).

Mapping (download order):
  Gemini_Generated_Image.jpeg     bush
  Gemini_Generated_Image (1).jpeg tree
  Gemini_Generated_Image (2).jpeg house (red roof)
  Gemini_Generated_Image (3).jpeg tall grass clusters
  Gemini_Generated_Image (4).jpeg grass tile
  Gemini_Generated_Image (5).jpeg path tile
  Gemini_Generated_Image (6).jpeg water tile
Shop is derived from the house by recoloring the red roof blue.
Old procedural files are backed up to assets/overworld/proc_backup/ once.
"""
import os, shutil
from PIL import Image

SRC = "/home/xero/Pictures/FYAI"
OUT = "assets/overworld"
NAMES = {
    "bush": "Gemini_Generated_Image.jpeg",
    "tree": "Gemini_Generated_Image (1).jpeg",
    "house": "Gemini_Generated_Image (2).jpeg",
    "tallgrass": "Gemini_Generated_Image (3).jpeg",
    "grass": "Gemini_Generated_Image (4).jpeg",
    "path": "Gemini_Generated_Image (5).jpeg",
    "water": "Gemini_Generated_Image (6).jpeg",
}


def load(name):
    return Image.open(os.path.join(SRC, NAMES[name])).convert("RGBA")


def key_white(img):
    px = img.load()
    w, h = img.size
    for y in range(h):
        for x in range(w):
            r, g, b, a = px[x, y]
            m = min(r, g, b)
            px[x, y] = (r, g, b, 0 if m > 228 else max(0, min(255, (228 - m) * 8)))
    return img


def autocrop(img):
    bbox = img.split()[3].getbbox()
    return img.crop(bbox) if bbox else img


def fit(img, max_w, max_h, bottom=True):
    w, h = img.size
    s = min(max_w / w, max_h / h)
    nw, nh = max(1, int(w * s)), max(1, int(h * s))
    resized = img.resize((nw, nh), Image.NEAREST)
    canvas = Image.new("RGBA", (max_w, max_h), (0, 0, 0, 0))
    x = (max_w - nw) // 2
    y = (max_h - nh) if bottom else (max_h - nh) // 2
    canvas.paste(resized, (x, y), resized)
    return canvas


def full_tile(img, size=32):
    w, h = img.size
    side = min(w, h)
    crop = img.crop(((w - side) // 2, (h - side) // 2, (w + side) // 2, (h + side) // 2))
    return crop.resize((size, size), Image.NEAREST)


def save(img, name):
    img.save(os.path.join(OUT, name))
    print("saved", name, img.size)


def main():
    backup = os.path.join(OUT, "proc_backup")
    if not os.path.exists(backup):
        os.makedirs(backup, exist_ok=True)
        for f in os.listdir(OUT):
            if f.endswith(".png"):
                shutil.copy(os.path.join(OUT, f), os.path.join(backup, f))
        print("backed up procedural assets ->", backup)

    # seamless full-frame tiles
    grass = full_tile(load("grass"))
    # deepen the washed-out mint toward Emerald saturation (RGB only)
    _px = grass.load()
    for _y in range(32):
        for _x in range(32):
            _r, _g, _b, _a = _px[_x, _y]
            _px[_x, _y] = (int(_r * 0.90), int(_g * 0.97), int(_b * 0.92), _a)
    save(grass, "grass.png")
    save(grass.transpose(Image.FLIP_LEFT_RIGHT), "grass2.png")
    save(full_tile(load("path")), "path.png")
    water = full_tile(load("water"))
    save(water, "water0.png")
    save(water.transpose(Image.FLIP_LEFT_RIGHT), "water1.png")

    # tall grass: white-keyed clusters over transparent (grass drawn beneath in-game)
    tg = key_white(load("tallgrass"))
    # zoom-crop the cluster centre so clusters read big at 32px (not tiny stars)
    _w, _h = tg.size
    _s = int(min(_w, _h) * 0.62)
    tg_c = tg.crop(((_w - _s) // 2, (_h - _s) // 2, (_w + _s) // 2, (_h + _s) // 2))
    tg32 = tg_c.resize((32, 32), Image.NEAREST)
    tg32.save(os.path.join(OUT, "tallgrass.png"))
    tg32.rotate(90).save(os.path.join(OUT, "tallgrass2.png"))
    tg32.transpose(Image.FLIP_LEFT_RIGHT).save(os.path.join(OUT, "tallgrass3.png"))
    tg32.rotate(180).save(os.path.join(OUT, "tallgrass4.png"))
    tg32.transpose(Image.FLIP_TOP_BOTTOM).save(os.path.join(OUT, "tallgrass_fg.png"))
    print("saved tallgrass variants")

    # tree: keyed, autocropped, fit 64x80 bottom-centred (+ flip/darken variants)
    tree = fit(autocrop(key_white(load("tree"))), 64, 80)
    save(tree, "tree.png")
    save(tree.transpose(Image.FLIP_LEFT_RIGHT), "tree2.png")
    dark = tree.point(lambda v: int(v * 0.92))
    save(dark, "tree3.png")

    # bush: keyed, fit 32x32 bottom-centred
    bush = fit(autocrop(key_white(load("bush"))), 32, 32)
    save(bush, "bush.png")

    # house: keyed, fit 256x192 bottom-centred; shop = blue-roof recolor
    house_raw = fit(autocrop(key_white(load("house"))), 256, 192)
    save(house_raw, "house_big.png")
    shop = house_raw.copy()
    px = shop.load()
    w, h = shop.size
    for y in range(h):
        for x in range(w):
            r, g, b, a = px[x, y]
            if a > 0 and r > g + 28 and r > b + 28:  # reddish roof pixels -> blue
                px[x, y] = (int(b * 0.55), int(g * 0.82 + 24), int(r * 0.95), a)
    save(shop, "shop_big.png")
    # small variants for the home (176x144 draw size in overworld.gd)
    save(house_raw.resize((176, 144), Image.NEAREST), "house.png")
    save(shop.resize((176, 144), Image.NEAREST), "shop.png")
    print("import done")


if __name__ == "__main__":
    main()
