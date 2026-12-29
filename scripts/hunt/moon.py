"""Puts the upright painting's broken moon and its shards into the wide one: the light of them over their own sky, laid over
the wide sky with its old moon painted out, and evens the two seams that moving the moon had left. `python moon.py wide.png tall.png out.png`."""
import sys, cv2, numpy as np
def plane(im, mask, order=3):
    h, w = im.shape[:2]; y, x = np.mgrid[0:h, 0:w]; x = x / w * 2 - 1; y = y / h * 2 - 1
    terms = [x ** i * y ** j for i in range(order + 1) for j in range(order + 1 - i)]; A = np.stack([t[mask] for t in terms], 1); B = np.stack([t.ravel() for t in terms], 1)
    out = []
    for c in range(3):
        v = im[..., c][mask]; keep = np.ones(len(v), bool)
        for _ in range(6): k = np.linalg.lstsq(A[keep][::7], v[keep][::7], rcond=None)[0]; r = v - A @ k; keep = r < max(2.0, np.std(r[keep]) * 1.6)
        out.append((B @ k).reshape(h, w))
    return np.dstack(out)
wide, tall = (cv2.imread(p).astype(np.float64) for p in sys.argv[1:3]); q, p = wide.shape[1] / 1984, tall.shape[1] / 1344
def disc(shape, cx, cy, r): y, x = np.mgrid[0:shape[0], 0:shape[1]]; return np.hypot(x - cx, y - cy) / r
"""The light of the moon in the upright one."""
x0, y0, x1, y1 = [round(v * p) for v in (330, 90, 1000, 760)]; cut = tall[y0:y1, x0:x1]; d = disc(cut.shape, (636 - 330) * p, (418 - 90) * p, 184 * p); s = disc(cut.shape, (838 - 330) * p, (420 - 90) * p, 100 * p)
sky = plane(cut, (d > 1.32) & (s > 1)); light = np.clip(cut - sky - 1.5, 0, None)
light *= np.clip((1.75 - np.minimum(d, 0.6 + s * .8)) / .35, 0, 1)[..., None]
light = np.where((d < 1.12)[..., None] | (s < 1.0)[..., None], light, cv2.GaussianBlur(light, (0, 0), 6 * p))
"""The wide sky without its own."""
cx, cy, r = 998 * q, 575 * q, 144 * q; a, b, c, e = [round(v) for v in (cy - 3.0 * r, cy + 1.62 * r, cx - 3.0 * r, cx + 3.0 * r)]; part = wide[a:b, c:e]; near = disc(part.shape, cx - c, cy - a, r)
near = np.minimum(near, disc(part.shape, 1190 * q - c, 590 * q - a, 110 * q) * 1.5)
soft = cv2.GaussianBlur(part, (0, 0), 7 * q); l, h = round((3.0 - 2.35) * r), round((3.0 + 2.6) * r); left, right = soft[:, l - round(20 * q):l].mean(1), soft[:, h:h + round(20 * q)].mean(1)
t = np.clip((np.arange(part.shape[1]) - l) / (h - l), 0, 1)[None, :, None]; clean = left[:, None] * (1 - t) + right[:, None] * t; clean = cv2.GaussianBlur(clean, (0, 0), sigmaX=1, sigmaY=10 * q)
rng = np.random.default_rng(3); clean += cv2.GaussianBlur(rng.normal(size=part.shape[:2]), (0, 0), 1.0)[..., None] * 2.0
w = np.clip((2.15 - near) / .55, 0, 1); w = (w * w * (3 - 2 * w))[..., None] * np.clip((772 * q - np.arange(a, b)) / (46 * q), 0, 1)[:, None, None]; wide[a:b, c:e] = part * (1 - w) + clean * w
"""The seams, from side to side."""
for at, top, bottom in ((1392, 330, 735), (652, 330, 735)):
    x, y0s, y1s, half = round(at * q), round(top * q), round(bottom * q), round(150 * q); strip = wide[y0s:y1s, x - 2 * half:x + 2 * half].copy()
    low, lower = cv2.GaussianBlur(strip, (0, 0), 9 * q), cv2.GaussianBlur(strip, (0, 0), sigmaX=70 * q, sigmaY=14 * q)
    xs = np.abs(np.arange(-2 * half, 2 * half)) / half; m = np.clip(1.5 - 1.5 * xs, 0, 1)[None, :, None]; ys = np.arange(y1s - y0s) / (y1s - y0s); m = m * np.clip(np.minimum(ys * 6, (1 - ys) * 9), 0, 1)[:, None, None]
    wide[y0s:y1s, x - 2 * half:x + 2 * half] = strip + (lower - low) * m
size = float(sys.argv[4]) if len(sys.argv) > 4 else 0.92; k = size * q / p
shine = light.mean(2); solid = np.clip((shine - 34) / 40, 0, 1) * np.clip((1.75 - np.minimum(d, 0.6 + s * .8)) / .35, 0, 1); inside = (d < 1.0) & (cut.mean(2) - sky.mean(2) > 14); solid = np.maximum(solid, cv2.GaussianBlur(inside.astype(float), (0, 0), 1.0) * np.clip((shine - 10) / 30, 0, 1))
halo = cv2.GaussianBlur(shine * (solid > .5), (0, 0), 26 * p) * .36 + cv2.GaussianBlur(shine * (solid > .5), (0, 0), 70 * p) * .30; tint = np.array([1.0, .98, .72])
size2 = lambda m: cv2.resize(m, None, fx=k, fy=k, interpolation=cv2.INTER_AREA); moon, solid, halo = size2(cut), size2(solid)[..., None], size2(halo)[..., None] * tint
hh, ww = moon.shape[:2]; mx, my = round(cx - (636 - 330) * p * k + 14 * q), round(cy - 22 * q - (418 - 90) * p * k); edge = np.minimum.reduce([np.arange(ww)[None] / (60 * q) * np.ones((hh, 1)), (ww - 1 - np.arange(ww))[None] / (60 * q) * np.ones((hh, 1)), np.arange(hh)[:, None] / (60 * q) * np.ones((1, ww)), (hh - 1 - np.arange(hh))[:, None] / (60 * q) * np.ones((1, ww))]).clip(0, 1)[..., None]
under = wide[my:my + hh, mx:mx + ww] + halo * edge * (1 - solid); wide[my:my + hh, mx:mx + ww] = under * (1 - solid) + moon * solid
cv2.imwrite(sys.argv[3], np.clip(wide, 0, 255).round().astype(np.uint8)); print("moon", (cx + 14 * q) / wide.shape[1], (cy - 22 * q) / wide.shape[0], "round", 184 * p * k / wide.shape[1])
