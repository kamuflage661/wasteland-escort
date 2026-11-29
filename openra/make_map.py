"""Build wasteland-escort.oramap: an OpenRA Red Alert map that plays the escort mode.

Run:  python3 openra/make_map.py
Output: openra/wasteland-escort.oramap (a zip OpenRA loads like any other map).
"""
import os
import random
import struct
import zipfile

HERE = os.path.dirname(os.path.abspath(__file__))
SRC = os.path.join(HERE, "map")
OUT = os.path.join(HERE, "wasteland-escort.oramap")
W, H = 64, 48
random.seed(4)

actors = []   # (name, type, x, y)
occupied = set()


def add(type_, x, y, name=None, w=1, h=1, force=False):
    cells = {(x + i, y + j) for i in range(w) for j in range(h)}
    if not force and cells & occupied:
        return False
    occupied.update(cells)
    actors.append((name or "Actor%d" % len(actors), type_, x, y))
    return True


def wall(type_, cells):
    for x, y in cells:
        add(type_, x, y)


def hline(x0, x1, y, gaps=()):
    return [(x, y) for x in range(x0, x1 + 1) if x not in gaps]


def vline(x, y0, y1, gaps=()):
    return [(x, y) for y in range(y0, y1 + 1) if y not in gaps]


# --- key points ------------------------------------------------------------
add("mpspawn", 6, 24, "AttackSpawn")
add("mpspawn", 44, 23, "DefendSpawn")
add("waypoint", 53, 23, "CaptiveHome")
for i, (x, y) in enumerate([(4, 4), (4, 43), (30, 3), (30, 44)]):
    add("waypoint", x, y, "CarSpot%d" % (i + 1))
for i, (x, y) in enumerate([(46, 20), (46, 26), (50, 30), (50, 16), (57, 23)]):
    add("waypoint", x, y, "Guard%d" % (i + 1))

# --- the jail: concrete walls, doorways west and south --------------------
wall("brik", hline(48, 58, 18))
wall("brik", hline(48, 58, 28, gaps=(52, 53)))
wall("brik", vline(48, 19, 27, gaps=(22, 23)))
wall("brik", vline(58, 19, 27))
for x, y in [(55, 20), (56, 26), (50, 26)]:
    add("boxes0%d" % random.randint(1, 9), x, y)

# --- a ruined town in the middle -----------------------------------------
houses2x2 = ["v01", "v02", "v03", "v04"]
houses2x1 = ["v05", "v06", "v07"]
small = ["v08", "v09", "v10", "v11"]
town = [(20, 10), (25, 9), (31, 11), (37, 9), (19, 17), (36, 16), (22, 30), (29, 33), (35, 29), (40, 36),
        (16, 36), (26, 21), (33, 22), (41, 12)]
for x, y in town:
    r = random.random()
    if r < 0.5:
        add(random.choice(houses2x2), x, y, w=2, h=2)
    elif r < 0.8:
        add(random.choice(houses2x1), x, y, w=2, h=1)
    else:
        add(random.choice(small), x, y)

# --- low cover: sandbag lines, fences, barrels, crates --------------------
for x0, y0, length, horiz in [(12, 20, 4, False), (14, 28, 4, True), (24, 15, 3, True), (30, 26, 4, True),
                              (38, 21, 4, False), (42, 30, 3, True), (27, 38, 4, True), (12, 12, 3, True),
                              (44, 14, 3, True), (34, 5, 3, True)]:
    cells = [(x0 + i, y0) for i in range(length)] if horiz else [(x0, y0 + i) for i in range(length)]
    wall("sbag", cells)
wall("fenc", hline(17, 21, 42))
wall("fenc", vline(10, 33, 37))
for _ in range(16):
    add(random.choice(["barl", "brl3"]), random.randint(10, 46), random.randint(5, 42))
for _ in range(12):
    add("boxes0%d" % random.randint(1, 9), random.randint(10, 46), random.randint(5, 42))

# --- trees and rocks around the edges -------------------------------------
trees = ["t01", "t02", "t03", "t05", "t06", "t07", "t08", "t10", "t11", "t12", "t13", "t14", "t15", "t16", "t17"]
for _ in range(70):
    x, y = random.randint(2, W - 3), random.randint(2, H - 3)
    edge = x < 9 or x > 59 or y < 6 or y > 41
    if edge or random.random() < 0.15:
        if (abs(x - 6) > 3 or abs(y - 24) > 4) and not (47 <= x <= 59 and 17 <= y <= 29):
            add(random.choice(trees), x, y)
for _ in range(8):
    add("rock%d" % random.randint(1, 7), random.randint(3, W - 4), random.randint(3, H - 4))


# --- map.bin: all clear ground ----------------------------------------------
def map_bin():
    data = bytearray()
    data += struct.pack("<BHH", 2, W, H)
    data += struct.pack("<III", 17, 0, 17 + 3 * W * H)
    for _x in range(W):
        for _y in range(H):
            data += struct.pack("<HB", 255, random.randint(0, 15) if random.random() < 0 else 0)
    for _x in range(W):
        for _y in range(H):
            data += struct.pack("<BB", 0, 0)
    return bytes(data)


def map_yaml():
    lines = ["MapFormat: 12", "", "RequiresMod: ra", "", "Title: Wasteland Escort", "",
             "Author: kamuflage661 & Claude", "", "Tileset: TEMPERAT", "", "MapSize: %d,%d" % (W, H), "",
             "Bounds: 1,1,%d,%d" % (W - 2, H - 2), "", "Visibility: Lobby", "", "Categories: Minigame", "",
             "Players:",
             "\tPlayerReference@Neutral:", "\t\tName: Neutral", "\t\tOwnsWorld: True", "\t\tNonCombatant: True",
             "\t\tFaction: allies"]
    for i, (other, team) in enumerate((("Multi1", 1), ("Multi0", 2))):
        lines += ["\tPlayerReference@Multi%d:" % i, "\t\tName: Multi%d" % i, "\t\tPlayable: True",
                  "\t\tLockFaction: True", "\t\tFaction: allies", "\t\tLockTeam: True", "\t\tTeam: %d" % team,
                  "\t\tEnemies: %s" % other]
    lines += ["", "Actors:"]
    for name, type_, x, y in actors:
        lines += ["\t%s: %s" % (name, type_), "\t\tLocation: %d,%d" % (x, y), "\t\tOwner: Neutral"]
    lines += ["", "Rules: rules.yaml", ""]
    return "\n".join(lines)


def preview(scale=1):
    """Minimap for the lobby (map.png), and a bigger labelled overview for the README."""
    from PIL import Image, ImageDraw
    img = Image.new("RGB", (W * scale, H * scale), (96, 104, 60))
    d = ImageDraw.Draw(img)
    colours = {"brik": (150, 150, 150), "sbag": (180, 160, 110), "fenc": (120, 110, 90), "barl": (200, 60, 40),
               "brl3": (200, 60, 40)}
    sizes = {}
    for name, t, x, y in actors:
        if t in ("mpspawn", "waypoint"):
            continue
        c = colours.get(t)
        w, h = 1, 1
        if t.startswith("v0") and t in ("v01", "v02", "v03", "v04"):
            c, w, h = (110, 90, 70), 2, 2
        elif t in ("v05", "v06", "v07"):
            c, w, h = (110, 90, 70), 2, 1
        elif t.startswith("v"):
            c = (110, 90, 70)
        elif t.startswith("t"):
            c = (40, 70, 30)
        elif t.startswith("rock"):
            c = (90, 90, 85)
        elif t.startswith("boxes"):
            c = (150, 120, 70)
        d.rectangle([x * scale, y * scale, (x + w) * scale - 1, (y + h) * scale - 1], fill=c or (140, 140, 140))
    if scale > 4:
        marks = {"AttackSpawn": ("Attackers", (80, 140, 255)), "DefendSpawn": ("Defenders", (255, 90, 70)),
                 "CaptiveHome": ("Captive", (255, 255, 255))}
        for name, t, x, y in actors:
            if name in marks:
                label, col = marks[name]
            elif name.startswith("CarSpot"):
                label, col = "car?", (80, 220, 220)
            else:
                continue
            cx, cy = (x + 0.5) * scale, (y + 0.5) * scale
            d.ellipse([cx - scale, cy - scale, cx + scale, cy + scale], outline=col, width=3)
            d.text((cx + scale + 3, cy - 6), label, fill=col)
    return img


preview(1).save(os.path.join(SRC, "map.png"))
preview(12).save(os.path.join(HERE, "overview.png"))

with zipfile.ZipFile(OUT, "w", zipfile.ZIP_DEFLATED) as z:
    z.writestr("map.yaml", map_yaml())
    z.writestr("map.bin", map_bin())
    for f in ("rules.yaml", "escort.lua"):
        z.write(os.path.join(SRC, f), f)
    if os.path.exists(os.path.join(SRC, "map.png")):
        z.write(os.path.join(SRC, "map.png"), "map.png")
print("wrote", OUT, "with", len(actors), "actors")
