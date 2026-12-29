"""Takes the moon of the wide painting out of its sky and hangs it lower and smaller, so that it is seen over a wide screen too."""
import cv2, numpy as np
im = cv2.imread("pics/n1_2.png").astype(np.float32); H, W = im.shape[:2]; k = W / 1100
cx, cy, r = 552.5 * k, 240 * k, 124.5 * k
yy, xx = np.mgrid[0:H, 0:W].astype(np.float32); d = np.hypot(xx - cx, yy - cy)
box = dict(x0=int(352 * k), x1=int(792 * k), y0=int(20 * k), y1=int(462 * k))
left, right = im[:, box["x0"] - 46:box["x0"]].mean(1), im[:, box["x1"]:box["x1"] + 46].mean(1)
left, right = [cv2.GaussianBlur(v.reshape(-1, 1, 3), (1, 0), sigmaX=.1, sigmaY=60).reshape(-1, 3) for v in (left, right)]
s = np.clip((xx - box["x0"]) / (box["x1"] - box["x0"]), 0, 1)[..., None]; s = s * s * (3 - 2 * s)
fill = left[:, None] * (1 - s) + right[:, None] * s + np.random.default_rng(3).normal(0, 1.1, (H, W, 1))
rng = np.random.default_rng(9)
for _ in range(46):
    x, y = rng.uniform(box["x0"], box["x1"]), rng.uniform(0, 330 * k); b = rng.uniform(30, 150); cv2.circle(fill, (int(x), int(y)), 0 if b < 110 else 1, tuple(map(float, fill[int(y), int(x)] + b)), -1, cv2.LINE_AA)
edge = np.minimum.reduce([xx - box["x0"], box["x1"] - xx, (yy - box["y0"]) * 3, (box["y1"] - yy) * 3]); m = np.clip(edge / (34 * k), 0, 1)[..., None]; m = m * m * (3 - 2 * m)
low = np.clip((yy - 395 * k) / (30 * k), 0, 1)[..., None]
sky = im * (1 - m) + fill * m; sky = sky * (1 - low) + im * low
gray = im.max(2); flat = gray - cv2.GaussianBlur(cv2.morphologyEx(gray, cv2.MORPH_OPEN, cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (45, 45))), (0, 0), 8)
near = (d < r * 1.75) & (xx > cx) & (yy < 392 * k); shard = ((flat > 34) & near & (d > r * .97)).astype(np.float32); shard = cv2.GaussianBlur(cv2.dilate(shard, np.ones((3, 3))), (0, 0), .9)
inside = np.clip((r + .5 - d) / 2.0, 0, 1); bite = np.clip((gray - 118) / 40, 0, 1)
hole = (xx > cx + 20 * k) & (yy > 176 * k) & (yy < 300 * k)
alpha = np.maximum(inside * np.where(hole, bite, 1), np.clip(shard, 0, 1))
S = .64; to = (552.5 * k, 318 * k)
A = np.float32([[S, 0, to[0] - cx * S], [0, S, to[1] - cy * S]])
pre = cv2.warpAffine(im * alpha[..., None], A, (W, H), flags=cv2.INTER_AREA); a = cv2.warpAffine(alpha, A, (W, H), flags=cv2.INTER_AREA)[..., None]
dd = np.hypot(xx - to[0], yy - to[1]) / (r * S); glow = np.exp(-np.clip(dd - 1, 0, None) * 2.0) * .20 + np.exp(-np.clip(dd - 1, 0, None) * 9) * .22
out = sky + glow[..., None] * np.float32([175, 180, 130]); out = out * (1 - a) + pre
cv2.imwrite("pics/wide.png", out.clip(0, 255).astype(np.uint8))
