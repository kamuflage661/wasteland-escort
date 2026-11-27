"""Generate the game's pixel-art sprites into assets/.

Run from the project root:  python3 tools/make_sprites.py
Every sprite is drawn in code, so you can tweak colours and shapes here and regenerate.
Tile sprites put the hex centre at (TILE_W/2, height - 20); unit sprites put the feet at
the anchor written in assets/anchors.json, which the game reads.
"""
import math
import os
import random

import numpy as np
from PIL import Image, ImageDraw

OUT = os.path.join(os.path.dirname(__file__), "..", "assets")
os.makedirs(OUT, exist_ok=True)
random.seed(7)
np.random.seed(7)

SIZE = 32.0
ISO = 0.6
TILE_W = 58
anchors = {}

TEAM = {0: (72, 112, 160), 1: (162, 72, 56)}
SKIN = (204, 164, 124)
PANTS = (78, 68, 52)
BOOTS = (42, 34, 28)
HAIR = (58, 44, 32)
METAL = (70, 72, 76)
WOOD = (118, 80, 46)
OUTLINE = (24, 20, 18, 255)


# ---------------- helpers ----------------

def hex_pts(cx, cy, lift=0.0, scale=1.0):
    pts = []
    for i in range(6):
        a = math.radians(60 * i - 30)
        pts.append((cx + math.cos(a) * SIZE * scale, cy + math.sin(a) * SIZE * ISO * scale - lift))
    return pts


def noise(img, amount, mask=None):
    a = np.array(img).astype(np.int16)
    n = np.random.randint(-amount, amount + 1, a.shape[:2])
    for c in range(3):
        a[..., c] += n
    a[..., :3] = np.clip(a[..., :3], 0, 255)
    out = Image.fromarray(a.astype(np.uint8), "RGBA")
    if mask is not None:
        base = img.copy()
        base.paste(out, (0, 0), mask)
        return base
    return out


def outline(img):
    a = np.array(img)
    alpha = a[..., 3] > 0
    grown = alpha.copy()
    for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
        grown |= np.roll(np.roll(alpha, dy, 0), dx, 1)
    edge = grown & ~alpha
    a[edge] = OUTLINE
    return Image.fromarray(a, "RGBA")


def poly_mask(size, pts):
    m = Image.new("L", size, 0)
    ImageDraw.Draw(m).polygon(pts, fill=255)
    return m


def shade(c, k):
    return tuple(max(0, min(255, int(v * k))) for v in c[:3]) + (255,)


def save(img, name, anchor):
    img.save(os.path.join(OUT, name + ".png"))
    anchors[name] = list(anchor)


# ---------------- tiles ----------------

def floor_tile(name, base, speck, rubble=False):
    h = 40
    img = Image.new("RGBA", (TILE_W, h), (0, 0, 0, 0))
    pts = hex_pts(TILE_W / 2, h - 20, scale=1.02)
    ImageDraw.Draw(img).polygon(pts, fill=base + (255,))
    mask = poly_mask(img.size, pts)
    img = noise(img, 9, mask)
    d = ImageDraw.Draw(img)
    for _ in range(14):
        x, y = random.uniform(8, 50), random.uniform(6, 34)
        if mask.getpixel((int(x), int(y))):
            d.point((x, y), fill=speck + (255,))
    for _ in range(random.randint(0, 2)):
        x, y = random.uniform(14, 44), random.uniform(12, 28)
        d.line([(x, y), (x + random.uniform(-8, 8), y + random.uniform(-4, 4))], fill=shade(base, 0.7), width=1)
    if rubble:
        for _ in range(9):
            x, y = random.uniform(14, 44), random.uniform(12, 28)
            r = random.uniform(1.5, 3.5)
            d.ellipse([x - r, y - r * 0.7, x + r, y + r * 0.7], fill=(112, 104, 96, 255), outline=(60, 56, 52, 255))
    d.polygon(pts, outline=shade(base, 0.8))
    save(img, name, (TILE_W / 2, h - 20))


def prism(name, height, side, top, pattern):
    h = int(40 + height)
    img = Image.new("RGBA", (TILE_W, h), (0, 0, 0, 0))
    cx, cy = TILE_W / 2, h - 20
    b = hex_pts(cx, cy)
    t = hex_pts(cx, cy, lift=height)
    face_k = [0.78, 0.92, 0.66, 0.52]
    for i in range(4):
        quad = [b[i], b[i + 1], t[i + 1], t[i]]
        layer = Image.new("RGBA", img.size, shade(side, face_k[i]))
        ld = ImageDraw.Draw(layer)
        pattern(ld, b[i], b[i + 1], height, face_k[i], i)
        layer = noise(layer, 7)
        img.paste(layer, (0, 0), poly_mask(img.size, quad))
    top_layer = Image.new("RGBA", img.size, top + (255,))
    top_layer = noise(top_layer, 10)
    img.paste(top_layer, (0, 0), poly_mask(img.size, t))
    d = ImageDraw.Draw(img)
    d.polygon(t, outline=shade(top, 0.7))
    for i in range(4):
        d.line([b[i], t[i]], fill=shade(side, 0.4))
    d.line([b[4], t[4]], fill=shade(side, 0.4))
    save(img, name, (cx, cy))


def bricks(ld, p0, p1, height, k, i):
    row = 0
    y = 0.0
    while y < height:
        ld.line([(p0[0], p0[1] - y), (p1[0], p1[1] - y)], fill=shade((150, 140, 128), k * 0.7))
        n = 3
        for j in range(n):
            f = (j + (0.5 if row % 2 else 0.0)) / n
            x = p0[0] + (p1[0] - p0[0]) * f
            yy = p0[1] + (p1[1] - p0[1]) * f - y
            ld.line([(x, yy), (x, yy - 5)], fill=shade((150, 140, 128), k * 0.7))
        y += 5
        row += 1
    if random.random() < 0.5:   # grime and cracks
        x = p0[0] + (p1[0] - p0[0]) * random.random()
        ld.line([(x, p0[1] - 2), (x + 3, p0[1] - height * 0.6)], fill=(40, 34, 30, 255))


def planks(ld, p0, p1, height, k, i):
    for j in range(1, 4):
        f = j / 4
        x = p0[0] + (p1[0] - p0[0]) * f
        y = p0[1] + (p1[1] - p0[1]) * f
        ld.line([(x, y), (x, y - height)], fill=shade(WOOD, k * 0.55))
    ld.line([(p0[0], p0[1] - height / 2), (p1[0], p1[1] - height / 2)], fill=shade(WOOD, k * 0.55))
    ld.line([p0, (p1[0], p1[1] - height)], fill=shade(WOOD, k * 0.7))


def door_face(ld, p0, p1, height, k, i):
    if i in (1, 2):
        for j in range(1, 5):
            f = j / 5
            x = p0[0] + (p1[0] - p0[0]) * f
            y = p0[1] + (p1[1] - p0[1]) * f
            ld.line([(x, y), (x, y - height)], fill=shade(WOOD, k * 0.5))
        for yy in (5, height - 6):
            ld.line([(p0[0], p0[1] - yy), (p1[0], p1[1] - yy)], fill=shade(METAL, k * 1.2), width=2)
    else:
        bricks(ld, p0, p1, height, k, i)


# ---------------- people ----------------

def human(cls, team, posture):
    img = Image.new("RGBA", (36, 50), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    jacket = TEAM[team] if team in TEAM else (196, 186, 164)
    fx, fy = 16, 46          # feet anchor
    if posture == "prone":
        # body lying along x, head on the right
        d.rectangle([fx - 12, fy - 5, fx - 3, fy - 2], fill=PANTS)
        d.rectangle([fx - 15, fy - 5, fx - 12, fy - 2], fill=BOOTS)
        d.rectangle([fx - 3, fy - 7, fx + 8, fy - 1], fill=jacket)
        d.ellipse([fx + 8, fy - 9, fx + 14, fy - 3], fill=SKIN)
        head_x, head_y, hand = fx + 11, fy - 6, (fx + 12, fy - 3)
        if cls == "explosives":
            d.rectangle([fx - 2, fy - 10, fx + 5, fy - 7], fill=(92, 100, 60))
    else:
        crouch = posture == "crouch"
        hip = fy - (8 if crouch else 12)
        if crouch:
            d.polygon([(fx - 4, fy), (fx - 1, fy), (fx + 1, hip), (fx - 3, hip)], fill=PANTS)
            d.polygon([(fx + 2, fy - 4), (fx + 6, fy - 4), (fx + 5, hip), (fx + 1, hip)], fill=PANTS)
            d.rectangle([fx - 5, fy - 2, fx - 1, fy], fill=BOOTS)
            d.rectangle([fx + 2, fy - 5, fx + 6, fy - 3], fill=BOOTS)
        else:
            d.rectangle([fx - 4, hip, fx - 1, fy - 2], fill=PANTS)
            d.rectangle([fx + 1, hip, fx + 4, fy - 2], fill=PANTS)
            d.rectangle([fx - 5, fy - 3, fx - 1, fy], fill=BOOTS)
            d.rectangle([fx + 1, fy - 3, fx + 5, fy], fill=BOOTS)
        top = hip - 12
        if cls == "explosives":
            d.rectangle([fx - 8, top + 1, fx - 4, hip - 2], fill=(92, 100, 60))   # backpack
        d.rectangle([fx - 5, top, fx + 5, hip], fill=jacket)
        d.line([(fx - 5, hip - 1), (fx + 5, hip - 1)], fill=(60, 48, 34), width=2)  # belt
        d.rectangle([fx - 2, top - 2, fx + 2, top], fill=SKIN)                     # neck
        d.ellipse([fx - 4, top - 10, fx + 4, top - 2], fill=SKIN)
        head_x, head_y, hand = fx, top - 6, (fx + 6, top + 6)
        d.rectangle([fx + 3, top + 2, fx + 7, top + 7], fill=shade(jacket, 0.85))  # arm

    hx, hy = head_x, head_y
    if team == -1:   # captive: long hair, rags, chains
        d.rectangle([hx - 4, hy - 4, hx + 3, hy + 5], fill=HAIR)
        d.ellipse([hx - 3, hy - 3, hx + 3, hy + 3], fill=SKIN)
        d.point((hx + 1, hy - 1), fill=(30, 30, 30))
        d.rectangle([fx - 5, fy - 12, fx + 5, fy - 4], fill=(170, 160, 140))
        d.rectangle([fx + 3, fy - 21, fx + 7, fy - 18], fill=(140, 140, 150))     # cuffs
        return outline(img)

    d.point((hx + 2, hy - 1), fill=(30, 30, 30))   # eye
    if cls == "melee":
        d.chord([hx - 5, hy - 6, hx + 5, hy + 2], 180, 360, fill=(96, 70, 44))
        d.line([hand, (hand[0] + 7, hand[1] - 9)], fill=(190, 192, 196), width=2)
        d.line([hand, (hand[0] - 1, hand[1] + 2)], fill=WOOD, width=2)
    elif cls == "shotgun":
        d.rectangle([hx - 4, hy - 5, hx + 4, hy - 3], fill=(70, 80, 50))
        d.rectangle([hx + 2, hy - 4, hx + 6, hy - 3], fill=(70, 80, 50))
        d.rectangle([hand[0] - 5, hand[1] - 1, hand[0] + 9, hand[1] + 1], fill=METAL)
        d.rectangle([hand[0] - 8, hand[1], hand[0] - 4, hand[1] + 3], fill=WOOD)
    elif cls == "pistol":
        d.rectangle([hx - 4, hy - 1, hx + 4, hy + 1], fill=(170, 40, 36))
        d.rectangle([hand[0], hand[1] - 2, hand[0] + 5, hand[1]], fill=METAL)
    elif cls == "explosives":
        d.rectangle([hx - 4, hy - 2, hx + 4, hy], fill=(50, 50, 50))
        d.rectangle([hx + 1, hy - 2, hx + 3, hy], fill=(150, 200, 210))
        d.rectangle([hand[0] - 6, hand[1] - 3, hand[0] + 10, hand[1] + 1], fill=(88, 96, 58))
        d.rectangle([hand[0] + 9, hand[1] - 4, hand[0] + 11, hand[1] + 2], fill=(60, 66, 40))
    elif cls == "rifle":
        d.chord([hx - 6, hy - 7, hx + 5, hy + 5], 150, 390, fill=(96, 92, 70))
        d.rectangle([hand[0] - 8, hand[1] - 1, hand[0] + 13, hand[1]], fill=METAL)
        d.rectangle([hand[0] - 1, hand[1] - 3, hand[0] + 4, hand[1] - 2], fill=(30, 30, 30))
        d.rectangle([hand[0] - 10, hand[1] - 1, hand[0] - 7, hand[1] + 2], fill=WOOD)
    return outline(img)


def dog():
    img = Image.new("RGBA", (36, 28), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    c, dark = (128, 86, 48), (88, 58, 32)
    for x in (9, 12, 21, 24):
        d.rectangle([x, 17, x + 2, 25], fill=dark)
    d.ellipse([6, 9, 27, 19], fill=c)
    d.ellipse([22, 5, 31, 13], fill=c)
    d.polygon([(29, 8), (34, 10), (29, 12)], fill=c)          # snout
    d.polygon([(23, 6), (25, 1), (27, 6)], fill=dark)          # ear
    d.line([(7, 12), (2, 7)], fill=c, width=2)                 # tail
    d.point((28, 8), fill=(20, 20, 20))
    d.rectangle([20, 12, 23, 14], fill=(170, 40, 36))         # collar
    return outline(img)


def cat():
    img = Image.new("RGBA", (30, 24), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    c, dark = (112, 112, 118), (76, 76, 82)
    for x in (8, 10, 17, 19):
        d.rectangle([x, 15, x + 1, 21], fill=dark)
    d.ellipse([6, 9, 22, 17], fill=c)
    d.ellipse([18, 5, 26, 12], fill=c)
    d.polygon([(19, 6), (20, 1), (22, 5)], fill=c)
    d.polygon([(23, 5), (25, 1), (26, 6)], fill=c)
    d.line([(7, 12), (3, 3), (6, 1)], fill=c, width=2)
    d.point((23, 8), fill=(200, 220, 60))
    for y in (10, 13):
        d.line([(10, y), (16, y)], fill=dark)
    return outline(img)


# ---------------- props ----------------

def car():
    img = Image.new("RGBA", (84, 56), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    body, rust = (74, 120, 116), (140, 82, 44)
    d.polygon([(6, 34), (14, 24), (70, 24), (80, 32), (80, 44), (6, 44)], fill=body)
    d.polygon([(22, 24), (30, 12), (58, 12), (66, 24)], fill=shade(body, 0.85))
    d.polygon([(26, 23), (32, 14), (43, 14), (43, 23)], fill=(150, 180, 190))
    d.polygon([(46, 23), (46, 14), (56, 14), (62, 23)], fill=(150, 180, 190))
    d.line([(6, 36), (80, 36)], fill=shade(body, 0.6))
    for x, y in ((12, 30), (60, 38), (35, 41), (70, 28)):
        d.ellipse([x, y, x + 7, y + 4], fill=rust)
    for x in (20, 64):
        d.ellipse([x - 7, 37, x + 7, 51], fill=(28, 28, 28))
        d.ellipse([x - 3, 41, x + 3, 47], fill=(110, 110, 110))
    d.rectangle([76, 33, 80, 37], fill=(230, 210, 120))
    img = noise(img, 6, img.split()[3])
    save(outline(img), "car", (42, 46))


def ammo_box():
    img = Image.new("RGBA", (24, 18), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    d.polygon([(2, 8), (12, 4), (22, 8), (12, 12)], fill=(110, 120, 70))
    d.polygon([(2, 8), (12, 12), (12, 17), (2, 13)], fill=(80, 88, 50))
    d.polygon([(12, 12), (22, 8), (22, 13), (12, 17)], fill=(96, 104, 60))
    d.line([(5, 10), (10, 12)], fill=(210, 180, 60), width=2)
    save(outline(img), "ammo", (12, 14))


def machine_gun():
    img = Image.new("RGBA", (40, 16), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    d.rectangle([4, 5, 30, 8], fill=METAL)
    d.rectangle([30, 6, 38, 7], fill=(50, 50, 52))
    d.rectangle([12, 3, 20, 5], fill=(50, 50, 52))
    d.rectangle([2, 6, 8, 10], fill=WOOD)
    d.line([(26, 8), (22, 14)], fill=(50, 50, 52), width=1)
    d.line([(28, 8), (32, 14)], fill=(50, 50, 52), width=1)
    d.rectangle([16, 8, 20, 12], fill=(120, 110, 60))
    save(outline(img), "machinegun", (20, 12))


def blood():
    img = Image.new("RGBA", (36, 16), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    for _ in range(7):
        x, y = random.uniform(8, 28), random.uniform(5, 11)
        r = random.uniform(3, 7)
        d.ellipse([x - r, y - r * 0.5, x + r, y + r * 0.5], fill=(96, 12, 10, 220))
    save(img, "blood", (18, 8))


# ---------------- build everything ----------------

for i in range(4):
    floor_tile("floor_%d" % i, (112 + i * 3, 98 + i * 2, 74), (86, 74, 56))
floor_tile("rubble", (104, 94, 78), (80, 72, 60), rubble=True)
prism("wall", 26, (150, 140, 126), (126, 118, 108), bricks)
prism("crate", 12, WOOD, (150, 108, 66), planks)
prism("door", 26, (150, 140, 126), (126, 118, 108), door_face)

for team in (0, 1):
    for cls in ("melee", "shotgun", "pistol", "explosives", "rifle"):
        for posture in ("stand", "crouch", "prone"):
            save(human(cls, team, posture), "%s_%d_%s" % (cls, team, posture), (16, 46))
save(human("captive", -1, "stand"), "captive", (16, 46))
save(dog(), "dog", (17, 25))
save(cat(), "cat", (14, 21))
car()
ammo_box()
machine_gun()
blood()

# Anchors as a GDScript constant, so exported games need no JSON file.
with open(os.path.join(OUT, "anchors.gd"), "w") as f:
    f.write("extends RefCounted\n## Generated by tools/make_sprites.py. Do not edit by hand.\n")
    f.write("## Where each sprite's feet (or hex centre) sit, in pixels from its top-left corner.\n\n")
    f.write("const ANCHORS := {\n")
    for k, v in anchors.items():
        f.write('\t"%s": Vector2(%g, %g),\n' % (k, v[0], v[1]))
    f.write("}\n")
print("wrote %d sprites to %s" % (len(anchors), os.path.abspath(OUT)))
