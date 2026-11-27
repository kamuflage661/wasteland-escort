"""Render MagicaVoxel models into isometric sprites that match the game's camera.

The game squashes the ground by 0.6, which is a camera tilted ~37 degrees above the ground:
screen_x = X, screen_y = 0.6 * Y - 0.8 * Z (Y points toward the viewer, Z up).
Each visible voxel face is drawn as a polygon, back to front, supersampled then shrunk.
"""
import math

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

SIN_E = 0.6   # ground squash
COS_E = 0.8   # height factor
LIGHT = np.array([-0.5, 0.35, 0.8])  # from the upper left, slightly toward the viewer
LIGHT = LIGHT / np.linalg.norm(LIGHT)

FACES = {  # normal -> 4 corner offsets of the unit cube face
    (0, 0, 1): [(0, 0, 1), (1, 0, 1), (1, 1, 1), (0, 1, 1)],
    (1, 0, 0): [(1, 0, 0), (1, 1, 0), (1, 1, 1), (1, 0, 1)],
    (-1, 0, 0): [(0, 0, 0), (0, 1, 0), (0, 1, 1), (0, 0, 1)],
    (0, 1, 0): [(0, 1, 0), (1, 1, 0), (1, 1, 1), (0, 1, 1)],
    (0, -1, 0): [(0, 0, 0), (1, 0, 0), (1, 0, 1), (0, 0, 1)],
}


def render(vox, colors, angle, voxel_px, canvas, anchor, center, ss=4, outline=True):
    """vox: [N,4] x,y,z,index. colors: dict index -> (r,g,b). angle: radians the model's
    +x axis turns toward. anchor: pixel (in final image) where `center` (model x,y at z=0) lands."""
    W, H = canvas
    S = voxel_px * ss
    img = Image.new("RGBA", (W * ss, H * ss), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    occ = set(map(tuple, vox[:, :3].tolist()))
    ca, sa = math.cos(angle), math.sin(angle)
    cx, cy = center

    def proj(x, y, z):
        # model y grows "north" in MagicaVoxel; flip so +y points away from the viewer
        X = (x - cx) * ca - (-(y - cy)) * sa
        Y = (x - cx) * sa + (-(y - cy)) * ca
        return (anchor[0] * ss + X * S, anchor[1] * ss + (Y * SIN_E - z * COS_E) * S), Y * COS_E + z * SIN_E

    polys = []
    for x, y, z, ci in vox.tolist():
        base = colors.get(ci)
        if base is None:
            continue
        for n, corners in FACES.items():
            if (x + n[0], y + n[1], z + n[2]) in occ:
                continue
            # rotated normal (model y flipped)
            nx, ny = n[0], -n[1]
            rx, ry = nx * ca - ny * sa, nx * sa + ny * ca
            if n[2] == 0 and ry <= 0.01:
                continue   # faces away from the viewer
            pts = []
            depth = 0.0
            for ox, oy, oz in corners:
                p, dep = proj(x + ox, y + oy, z + oz)
                pts.append(p)
                depth += dep
            lam = 0.55 + 0.45 * max(0.0, rx * LIGHT[0] + ry * LIGHT[1] + n[2] * LIGHT[2])
            col = tuple(int(min(255, c * lam)) for c in base) + (255,)
            polys.append((depth / 4.0, pts, col))
    polys.sort(key=lambda p: p[0])
    for _, pts, col in polys:
        d.polygon(pts, fill=col)
    img = img.resize((W, H), Image.LANCZOS)
    a = np.array(img)
    a[..., 3] = np.where(a[..., 3] > 110, 255, 0)
    if outline:
        alpha = a[..., 3] > 0
        grown = alpha.copy()
        for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
            grown |= np.roll(np.roll(alpha, dy, 0), dx, 1)
        a[grown & ~alpha] = (22, 18, 16, 255)
    return Image.fromarray(a, "RGBA")


def bounds(vox):
    mn = vox[:, :3].min(0)
    mx = vox[:, :3].max(0) + 1
    return mn, mx
