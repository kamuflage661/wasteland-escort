"""Render units, animals and the car from CC0 voxel models (PixVoxel by Tommy Ettinger)
into 8-direction isometric sprites. Called by make_sprites.py.

Models live in tools/models/ (CC0, from github.com/tommyettinger/PixVoxelAssets).
"""
import math
import os

import numpy as np

from render_vox import render
from vox import read_vox

HERE = os.path.dirname(__file__)
MODELS = os.path.join(HERE, "models")

VOXEL_PX = 1.55          # screen pixels per voxel
CANVAS = (72, 76)
ANCHOR = (36, 66)        # where the feet land in each sprite
DIRS = 8                 # sprite k faces angle k * 45 degrees (0 = screen right, 2 = toward viewer)

HIDDEN = {117, 161, 201, 205}   # filler and attachment markers in PixVoxel models
HEAD = (17.5, 19.5, 33)

TEAM_SHIRT = {0: ((66, 96, 134), (50, 74, 104)), 1: ((140, 62, 48), (108, 46, 36)), -1: ((176, 166, 146), (150, 140, 120))}
SKINS = [(204, 156, 114), (164, 116, 82), (222, 182, 142), (132, 92, 64), (190, 140, 100)]
HAIRS = [((70, 50, 30), (55, 40, 25)), ((30, 26, 22), (22, 18, 16)), ((120, 92, 56), (96, 72, 44)),
         ((40, 32, 26), (30, 24, 20)), ((110, 110, 108), (86, 86, 84))]

# class: pants colours, hat model, hat colours, skin/hair variant
CLASSES = {
    "melee": {"pants": ((96, 70, 46), (78, 56, 36)), "hat": "Thug", "hat_col": (58, 56, 54), "look": 1},
    "shotgun": {"pants": ((88, 92, 58), (70, 74, 46)), "hat": "Officer", "hat_col": (86, 90, 56), "look": 0},
    "pistol": {"pants": ((64, 74, 98), (50, 58, 78)), "hat": "Thief", "hat_col": (44, 44, 48), "look": 2},
    "explosives": {"pants": ((128, 112, 78), (104, 90, 62)), "hat": "Captain", "hat_col": (78, 86, 54), "look": 3},
    "rifle": {"pants": ((82, 88, 72), (66, 70, 58)), "hat": "Sheriff", "hat_col": (120, 96, 66), "look": 4},
}

GUNMETAL = (58, 60, 64)
DARKMETAL = (38, 40, 44)
WOOD = (112, 76, 44)
OLIVE = (84, 92, 56)
STEEL = (178, 182, 186)

# extra colour indices used by our own voxels (weapons, backpack, cuffs)
C_GUN, C_DARK, C_WOOD, C_OLIVE, C_STEEL, C_HAT, C_HAT2, C_CUFF = 300, 301, 302, 303, 304, 305, 306, 307


def load(name):
    _, v, _ = read_vox(os.path.join(MODELS, name + ".vox"))
    return v.astype(np.int64)


def box(x0, x1, y0, y1, z0, z1, c):
    xs, ys, zs = np.meshgrid(np.arange(x0, x1 + 1), np.arange(y0, y1 + 1), np.arange(z0, z1 + 1), indexing="ij")
    n = xs.size
    return np.stack([xs.ravel(), ys.ravel(), zs.ravel(), np.full(n, c)], 1)


def weapon(cls):
    """Voxels for the weapon, held in the hand at x16-19, y8-11, z8-11, pointing +x (forward)."""
    if cls == "melee":       # machete
        return np.concatenate([box(18, 20, 9, 10, 9, 10, C_WOOD), box(21, 31, 9, 9, 10, 11, C_STEEL)])
    if cls == "shotgun":
        return np.concatenate([box(11, 17, 9, 10, 9, 11, C_WOOD), box(18, 31, 9, 10, 11, 12, C_GUN),
                               box(20, 26, 9, 10, 10, 10, C_DARK)])
    if cls == "pistol":
        return np.concatenate([box(19, 20, 9, 10, 8, 10, C_DARK), box(19, 25, 9, 10, 11, 12, C_GUN)])
    if cls == "explosives":  # launcher tube on the shoulder, backpack on the back
        return np.concatenate([box(8, 32, 8, 10, 25, 27, C_OLIVE), box(30, 32, 8, 10, 24, 28, C_DARK),
                               box(16, 17, 9, 10, 18, 24, C_DARK), box(12, 14, 13, 25, 14, 25, C_OLIVE)])
    if cls == "rifle":
        return np.concatenate([box(10, 16, 9, 10, 9, 11, C_WOOD), box(17, 36, 9, 9, 11, 12, C_GUN),
                               box(20, 25, 9, 9, 13, 14, C_DARK)])
    if cls == "machinegun":
        return np.concatenate([box(12, 34, 8, 10, 10, 12, C_GUN), box(20, 23, 8, 10, 7, 9, C_OLIVE)])
    return np.zeros((0, 4), np.int64)


def hat(name):
    v = load(name + "_Hat_W")
    mn, mx = v[:, :3].min(0), v[:, :3].max(0)
    v[:, 0] += int(round(HEAD[0] - (mn[0] + mx[0]) / 2))
    v[:, 1] += int(round(HEAD[1] - (mn[1] + mx[1]) / 2))
    v[:, 2] += HEAD[2] - mn[2]
    main = sorted(set(v[:, 3].tolist()))[0]
    v[:, 3] = np.where(v[:, 3] == main, C_HAT, C_HAT2)
    return v


def crouch(v):
    """Drop the shins: remove z 4..9 and lower everything above by 6."""
    keep = (v[:, 2] < 4) | (v[:, 2] >= 10)
    out = v[keep].copy()
    out[out[:, 2] >= 10, 2] -= 6
    return out


def prone(v):
    """Lie face down, head forward (+x)."""
    out = v.copy()
    x, z = v[:, 0], v[:, 2]
    out[:, 0] = z - 8
    out[:, 2] = x.max() - x
    return out


def palette(team, look, pants):
    shirt = TEAM_SHIRT[team]
    hair = HAIRS[look]
    return {209: (24, 20, 18), 217: SKINS[look], 221: tuple(int(c * 0.8) for c in SKINS[look]),
            225: hair[0], 229: hair[1], 233: shirt[0], 237: shirt[1], 241: pants[0], 245: pants[1],
            249: (44, 36, 30), 253: (30, 24, 20),
            C_GUN: GUNMETAL, C_DARK: DARKMETAL, C_WOOD: WOOD, C_OLIVE: OLIVE, C_STEEL: STEEL, C_CUFF: (130, 130, 136)}


def clean(v):
    return v[~np.isin(v[:, 3], list(HIDDEN))]


def human_poses(sex):
    base = clean(load("Human_%s_Large_W" % sex))
    walks = [clean(load("Human_%s_Walk_%d_Large_W" % (sex, i))) for i in range(4)]
    return base, walks


def build(save, out_dir):
    """save(img, name, anchor) stores a sprite. Returns the number of sprites written."""
    count = 0
    male, male_walks = human_poses("Male")
    female, female_walks = human_poses("Female")
    center = (19.5, 20.0)

    def dirs(prefix, v, cols, anchor=ANCHOR, canvas=CANVAS, ctr=center, px=VOXEL_PX):
        nonlocal count
        for k in range(DIRS):
            img = render(v, cols, math.radians(45 * k), px, canvas, anchor, ctr)
            save(img, "%s_%d" % (prefix, k), anchor)
            count += 1

    for cls, info in CLASSES.items():
        hv = hat(info["hat"])
        wv = weapon(cls)
        for team in (0, 1):
            cols = palette(team, info["look"], info["pants"])
            cols[C_HAT] = info["hat_col"]
            cols[C_HAT2] = tuple(int(c * 0.75) for c in info["hat_col"])
            stand = np.concatenate([male, hv, wv])
            dirs("%s_%d_stand" % (cls, team), stand, cols)
            for i, w in enumerate(male_walks):
                dirs("%s_%d_walk%d" % (cls, team, i), np.concatenate([w, hv, wv]), cols)
            dirs("%s_%d_crouch" % (cls, team), crouch(stand), cols)
            lying = np.concatenate([prone(np.concatenate([male, hv])), weapon_prone(cls)])
            dirs("%s_%d_prone" % (cls, team), lying, cols, anchor=(52, 66), canvas=(104, 76), ctr=(10.0, 20.0))

    # The captive: a woman in rags, wrists chained.
    cols = palette(-1, 1, ((150, 138, 116), (126, 116, 96)))
    cuffs = np.concatenate([box(16, 19, 8, 11, 12, 12, C_CUFF), box(16, 19, 28, 31, 12, 12, C_CUFF)])
    dirs("captive_stand", np.concatenate([female, cuffs]), cols)
    for i, w in enumerate(female_walks):
        dirs("captive_walk%d" % i, np.concatenate([w, cuffs]), cols)

    # Dog: the wolf model in German-shepherd colours with a red collar.
    wolf = load("Wolf_Large_W")
    wolf = wolf[wolf[:, 3] != 117]
    dog_cols = {137: (150, 104, 58), 141: (60, 44, 30), 209: (20, 16, 14), 213: (20, 16, 14), 217: (160, 40, 36),
                221: (24, 20, 18), 249: (52, 40, 30), 253: (40, 30, 24)}
    wolf_c = ((wolf[:, 0].min() + wolf[:, 0].max() + 1) / 2, (wolf[:, 1].min() + wolf[:, 1].max() + 1) / 2)
    dirs("dog", wolf, dog_cols, ctr=wolf_c, px=1.05)

    # Cat: the same model shrunk and grey, ears and tail kept.
    small = np.unique((wolf[:, :3] * 0.62).round().astype(np.int64), axis=0, return_index=True)
    cat = np.concatenate([small[0], wolf[small[1], 3:4]], 1)
    cat_cols = {137: (118, 118, 124), 141: (78, 78, 84), 209: (190, 210, 60), 213: (190, 210, 60),
                217: (118, 118, 124), 221: (200, 140, 140), 249: (90, 90, 96), 253: (70, 70, 76)}
    cat_c = ((cat[:, 0].min() + cat[:, 0].max() + 1) / 2, (cat[:, 1].min() + cat[:, 1].max() + 1) / 2)
    dirs("cat", cat, cat_cols, ctr=cat_c, px=1.3)

    # Escape car: the truck model, rusty and faded.
    truck = load("Truck_Large_W")
    truck = truck[truck[:, 3] != 117]
    truck_cols = {233: (92, 120, 112), 113: (120, 150, 156), 169: (140, 84, 46), 185: (226, 206, 120),
                  193: (50, 50, 52), 241: (104, 130, 136), 245: (70, 70, 72), 249: (34, 32, 30), 253: (26, 24, 22)}
    rng = np.random.default_rng(3)
    rust = (truck[:, 3] == 233) & (rng.random(len(truck)) < 0.18)
    truck[rust, 3] = 400
    truck_cols[400] = (132, 78, 42)
    t_c = ((truck[:, 0].min() + truck[:, 0].max() + 1) / 2, (truck[:, 1].min() + truck[:, 1].max() + 1) / 2)
    img = render(truck, truck_cols, math.radians(-25), 2.4, (130, 104), (65, 82), t_c)
    save(img, "car", (65, 82))
    count += 1

    # Rusty barrel: alternative low cover.
    barrel = load("Barrel_Huge_W")
    b_cols = {241: (128, 70, 40), 245: (108, 58, 34), 249: (90, 50, 30), 253: (70, 40, 24)}
    b_c = ((barrel[:, 0].min() + barrel[:, 0].max() + 1) / 2, (barrel[:, 1].min() + barrel[:, 1].max() + 1) / 2)
    img = render(barrel, b_cols, 0.3, 0.85, (58, 70), (29, 50), b_c)
    save(img, "barrel", (29, 50))
    count += 1
    return count


def weapon_prone(cls):
    """Weapon held forward along the ground for the prone pose."""
    w = weapon(cls)
    if len(w) == 0:
        return w
    w = w.copy()
    if cls == "explosives":
        w = w[w[:, 2] >= 24]          # just the tube
        w[:, 2] -= 22
        w[:, 0] += 6
    else:
        w[:, 2] = w[:, 2] - w[:, 2].min() + 1
        w[:, 0] += 12
    return w
