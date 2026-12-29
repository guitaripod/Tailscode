"""Lets the broken moon of a painting down towards the horizon, so that nothing that is read over the sky lies on it.
`python sink.py from.png to.png cx cy r down reach ends` takes where the moon is and how large in pixels, how far it goes
down, how many of its radii to the right its shards reach, and the row under which there is more than sky."""
import sys
import cv2
import numpy as np

source, to = sys.argv[1:3]
cx, cy, r, down, reach, ends = map(float, sys.argv[3:9])
whole = cv2.imread(source).astype(np.float64)
high, wide = whole.shape[:2]
left, right = int(max(0, cx - 3.0 * r)), int(min(wide, cx + (reach + 2.2) * r))
top, foot = int(max(0, cy - 2.6 * r)), int(cy + 2.6 * r)
part = whole[top:foot, left:right]
y, x = np.mgrid[top:foot, left:right].astype(np.float64)
moon = np.hypot(x - cx, y - cy) / r
shards = np.hypot((x - cx - reach * 0.55 * r) / (reach * 0.62), (y - cy) / 0.95) / r
near = np.minimum(moon, shards * 1.1)


def smooth(low, up, v):
    t = np.clip((v - low) / (up - low), 0, 1)
    return t * t * (3 - 2 * t)


"""The sky without it: a surface laid through all of the sky round it, and the grain that sky has."""
outside = (near > 1.75) & (y < ends)
u, v = (x - cx) / (3 * r), (y - cy) / (3 * r)
terms = [u ** i * v ** j for i in range(5) for j in range(5 - i)]
base = np.stack([t[outside][::11] for t in terms], 1)
every = np.stack([t.ravel() for t in terms], 1)
sky = np.dstack([(every @ np.linalg.lstsq(base, part[..., c][outside][::11], rcond=None)[0]).reshape(part.shape[:2]) for c in range(3)])
"""What the surface misses at the rim of the hole is carried in from there."""
miss, share = (part - sky) * outside[..., None], outside.astype(np.float64)
fill = sum(w * cv2.GaussianBlur(miss, (0, 0), s) / np.maximum(cv2.GaussianBlur(share, (0, 0), s)[..., None], 1e-3) for s, w in ((r * 0.5, 0.5), (r * 0.9, 0.5)))
rng = np.random.default_rng(3)
sky = sky + fill + cv2.GaussianBlur(rng.normal(size=part.shape[:2]), (0, 0), 1.0)[..., None] * 1.6
hides = (1 - smooth(1.55, 2.1, near)) * (1 - smooth(ends - 0.35 * r, ends, y))
clean = whole.copy()
clean[top:foot, left:right] = part * (1 - hides[..., None]) + sky * hides[..., None]

"""The moon and its shards by themselves, with the light round them."""
over = (part - sky).mean(2)
inside = (moon < 0.997) | ((shards < 1.0) & (moon > 1.05)) | ((moon < 1.05) & (x > cx) & (shards < 1.0))
solid = smooth(18, 46, over) * inside
bare = (1 - cv2.dilate(solid, np.ones((9, 9))))[..., None] * ((moon > 1.03) | (shards < 1.0))[..., None]
glow = np.clip(part - sky, 0, None) * bare
light = cv2.GaussianBlur(glow, (0, 0), 14) / np.maximum(cv2.GaussianBlur(bare[..., 0], (0, 0), 14)[..., None], 0.02)
light *= ((1 - smooth(1.5, 2.1, near)) * (1 - smooth(ends - 0.25 * r, ends, y + down)))[..., None]
a, b = top + int(down), foot + int(down)
under = clean[a:b, left:right]
clean[a:b, left:right] = (under + light) * (1 - solid[..., None]) + part * solid[..., None]
cv2.imwrite(to, np.clip(clean, 0, 255).round().astype(np.uint8))
print("moon", cx / wide, (cy + int(down)) / high, "round", r / wide)
