"""Front and side of a baked boss, flat on, with its own coordinates ruled over it: `grid.py <name,…> [paint|clay]`."""

import sys, numpy as np, torch
from PIL import Image, ImageDraw, ImageFont
from project import D
from frame import turn, own


def ortho(P, C, side, size, span, y0):
    a = P[:, 0] if side == 0 else -P[:, 2]
    d = -P[:, 2] if side == 0 else -P[:, 0] * -1
    if side == 1:
        a = P[:, 2]
        d = P[:, 0] * -1
    x = ((a / span + 0.5) * size).long()
    y = ((1 - (P[:, 1] - y0) / span) * size).long()
    ok = (x >= 0) & (x < size) & (y >= 0) & (y < size)
    i = (y * size + x)[ok]
    dep = d[ok]
    z = torch.full((size * size,), 1e9, device=D).scatter_reduce(0, i, dep, "amin")
    near = dep <= z[i] + 0.008
    acc = torch.zeros(size * size, 4, device=D)
    acc.index_add_(0, i[near], torch.cat([C[ok][near], torch.ones(int(near.sum()), 1, device=D)], 1))
    img = acc[:, :3] / acc[:, 3:].clamp(min=1)
    img[acc[:, 3] == 0] = 0.13
    return img.view(size, size, 3)


def run(name, what="paint", size=1100, span=1.16, y0=-0.08, joints=None, out=None):
    M = np.load(f"bake/{name}.npz")
    c = M["cover"]
    P = torch.tensor(own(name, turn(M["pos"][c])), device=D)
    N = torch.tensor(turn(M["normal"][c]), device=D)
    col = torch.tensor(np.load(f"bake/{name}_paint.npz")["color"][c], device=D) if what == "paint" else torch.full((len(P), 3), 0.6, device=D)
    pics = []
    for side in (0, 1):
        l = torch.tensor([-0.4, 0.6, 0.7] if side == 0 else [-0.7, 0.6, 0.4], device=D)
        l = l / l.norm()
        q = (col * (0.45 + 0.75 * (N @ l).clamp(min=0))[:, None]).clamp(0, 1)
        im = Image.fromarray((ortho(P, q, side, size, span, y0).cpu().numpy() * 255).astype(np.uint8))
        d = ImageDraw.Draw(im, "RGBA")
        f = ImageFont.truetype("/usr/share/fonts/noto/NotoSans-Bold.ttf", 17)
        for k in range(-6, 13):
            v = k * 0.1
            y = (1 - (v - y0) / span) * size
            x = (v / span + 0.5) * size
            strong = 90 if k % 5 == 0 else 45
            if 0 <= y < size:
                d.line([(0, y), (size, y)], fill=(255, 255, 255, strong))
                d.text((3, y - 19), f"{v:.1f}", font=f, fill=(255, 255, 120, 255))
            if 0 <= x < size:
                d.line([(x, 0), (x, size)], fill=(255, 255, 255, strong))
                d.text((x + 3, size - 21), f"{v:.1f}", font=f, fill=(120, 255, 255, 255))
        if joints:
            at = lambda j: (((j[0] if side == 0 else j[2]) / span + 0.5) * size, (1 - (j[1] - y0) / span) * size)
            for n, (parent, p) in joints.items():
                if parent:
                    d.line([at(joints[parent][1]), at(p)], fill=(255, 60, 200, 255), width=4)
            for n, (parent, p) in joints.items():
                x, y = at(p)
                d.ellipse([x - 6, y - 6, x + 6, y + 6], fill=(80, 255, 80, 255))
                d.text((x + 8, y - 9), n, font=ImageFont.truetype("/usr/share/fonts/noto/NotoSans-Bold.ttf", 14), fill=(255, 255, 255, 255))
        pics.append(im)
    sh = Image.new("RGB", (size * 2, size))
    sh.paste(pics[0], (0, 0))
    sh.paste(pics[1], (size, 0))
    sh.save(out or f"looks/{name}_grid.jpg", quality=88)


if __name__ == "__main__":
    for n in sys.argv[1].split(","):
        run(n, sys.argv[2] if len(sys.argv) > 2 else "paint")
        print(n)
