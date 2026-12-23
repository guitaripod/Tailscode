"""What each boss is made of beyond its paint: how tall it stands, what glows, what shines."""

import numpy as np, cv2

TALL = {
    "regression": 4.3,
    "daemon": 4.7,
    "leak": 4.3,
    "sudobody": 4.6,
    "duck": 3.6,
    "legacy": 4.7,
    "creep": 4.4,
    "panic": 4.6,
    "conflict": 4.7,
    "loop": 5.0,
    "zerodaybody": 4.6,
    "null": 4.7,
    "deadline": 5.0,
}
STIFF = {}
SOFT = {}
COAT = {"null": 2048, "deadline": 2048}


def hsv(c):
    m = cv2.cvtColor(np.clip(c, 0, 1).astype(np.float32), cv2.COLOR_RGB2HSV)
    return m[..., 0], m[..., 1], m[..., 2]


def step(x, a, b):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def hue(h, a, b, soft=8):
    """How much a hue lies between two, round the wheel."""
    mid = (a + (b - a) % 360 / 2) % 360
    half = ((b - a) % 360) / 2
    d = np.abs((h - mid + 180) % 360 - 180)
    return 1 - step(d, half, half + soft)


def ball(P, at, r, soft=0.02):
    return 1 - step(np.linalg.norm(P - np.array(at, np.float32), axis=-1), r, r + soft)


def mirrored(col, P, cover, nm, where, edge=0.012, good=-1):
    """The side a picture never saw painted like the other one, for a body that is the same on both."""
    from scipy.spatial import cKDTree

    side = np.sign(P[..., 0]) * good
    src = cover & where & (P[..., 0] * good > -0.004)
    dst = cover & where & (P[..., 0] * good < edge)
    A = np.concatenate([P[src], nm[src] * 0.05], 1).astype(np.float32)
    C = col[src]
    pick = np.random.default_rng(3).permutation(len(A))[:700000]
    tree = cKDTree(A[pick])
    C = C[pick]
    m = np.array([-1, 1, 1], np.float32)
    Q = np.concatenate([P[dst] * m, nm[dst] * m * 0.05], 1).astype(np.float32)
    d, i = tree.query(Q, k=4, workers=6)
    w = 1 / (d + 0.0008) ** 2
    w /= w.sum(1, keepdims=True)
    new = (C[i] * w[..., None]).sum(1)
    k = step(-P[dst][:, 0] * good, -edge, edge)[:, None]
    out = col.copy()
    out[dst] = col[dst] * (1 - k) + new * k
    return out.astype(np.float32)


def dress(name, col, ao, mr, P, cover, nm):
    h, s, v = hsv(col)
    rough = mr[..., 1].copy()
    metal = mr[..., 2].copy()
    glow = np.zeros_like(ao)
    if name == "regression":
        glow = hue(h, 18, 54) * step(s, 0.52, 0.74) * step(v, 0.60, 0.86)
        glow *= P[..., 2] > 0.02
        horn = (P[..., 1] > 0.80) & (np.abs(P[..., 0]) > 0.05) & (P[..., 1] < 1.1)
        eyes = ball(P, (0.055, 0.843, 0.16), 0.035) + ball(P, (-0.065, 0.843, 0.16), 0.035)
        glow = np.where(horn, glow * np.clip(eyes, 0, 1), glow)
        rough = np.clip(0.70 - 0.18 * step(v, 0.45, 0.75), 0.4, 0.9)
        metal[:] = 0
    elif name == "daemon":
        glow = hue(h, 6, 58) * step(s, 0.55, 0.78) * step(v, 0.42, 0.80)
        rough = np.clip(0.62 - 0.20 * step(v, 0.35, 0.65), 0.35, 0.9)
        metal[:] = 0.12
    elif name == "leak":
        eye = ball(P, (0.0, 0.775, 0.17), 0.105, 0.02)
        glow = eye * hue(h, 300, 345) * step(s, 0.45, 0.7) * 0.9
        gem = hue(h, 85, 165) * step(s, 0.25, 0.45)
        gear = hue(h, 28, 52) * step(s, 0.35, 0.55)
        teal = hue(h, 168, 200) * step(s, 0.3, 0.5)
        glow = np.maximum(glow, teal * 0.16)
        rough = np.full_like(rough, 0.24) + 0.25 * gem + 0.12 * gear
        metal = gear * 0.9
    elif name == "sudobody":
        glow = np.maximum(
            hue(h, 342, 18) * step(s, 0.62, 0.80) * step(v, 0.50, 0.74), ball(P, (0, 0.845, 0.12), 0.05, 0.03) * hue(h, 342, 18) * step(v, 0.35, 0.6)
        )
        robe = hue(h, 320, 20) * step(s, 0.30, 0.45) * step(0.62 - P[..., 1] * 1.0, 0.0, 0.08)
        steel = (1 - step(s, 0.25, 0.45)) * (1 - step(v, 0.6, 0.8))
        rough = np.clip(0.80 * robe + 0.36 * (1 - robe), 0.3, 0.9)
        metal = np.clip(steel * 0.8 * (1 - robe), 0, 1)
    elif name == "duck":
        crown = step(P[..., 1], 0.935, 0.95)
        rough = np.full_like(rough, 0.27)
        metal = crown * 0.9
        glow[:] = 0
    elif name == "legacy":
        glow = ball(P, (-0.01, 0.885, 0.15), 0.075, 0.03) * hue(h, 350, 64) * step(s, 0.62, 0.80) * step(v, 0.45, 0.75)
        gold = hue(h, 34, 54) * step(s, 0.35, 0.5) * step(P[..., 1], 0.89, 0.92)
        rust = hue(h, 8, 30) * step(s, 0.42, 0.58)
        cloth = hue(h, 330, 8) * step(s, 0.36, 0.5)
        metal = np.clip((1 - rust) * (1 - cloth) * step(v, 0.22, 0.40) * 0.8 + gold * 0.9, 0, 0.95)
        rough = np.clip(0.44 + 0.40 * rust + 0.46 * cloth - 0.10 * gold, 0.28, 0.95)
    elif name == "panic":
        heat = hue(h, 12, 40, 5) * step(s, 0.72, 0.86) * step(v, 0.72, 0.92) * step(0.44 - P[..., 1], 0, 0.02)
        eyes = np.clip(ball(P, (0.054, 0.762, 0.165), 0.034, 0.012) + ball(P, (-0.054, 0.762, 0.165), 0.034, 0.012), 0, 1)
        eyes = eyes * hue(h, 350, 58) * step(s, 0.45, 0.65) * step(v, 0.42, 0.68)
        cob = step(P[..., 1], 0.455, 0.475) * step(0.655 - P[..., 1], 0, 0.02) * step(0.165 - np.abs(P[..., 0]), 0, 0.01)
        seam = cob * hue(h, 14, 52) * step(0.62 - ao, 0, 0.22)
        glow = np.maximum(np.maximum(heat, eyes), seam * 0.75)
        col = col * (1 - seam[..., None]) + np.array([1.0, 0.36, 0.05], np.float32) * seam[..., None]
        burst = (1 - step(s, 0.22, 0.40)) * step(v, 0.45, 0.65)
        husk = hue(h, 70, 150) * step(s, 0.25, 0.45)
        rough = np.clip(0.34 + 0.44 * burst + 0.24 * husk, 0.25, 0.9)
        metal[:] = 0
    elif name == "conflict":
        seam = (
            step(0.030 - np.abs(P[..., 0] + 0.003), 0, 0.008)
            * step(P[..., 1], 0.515, 0.535)
            * step(0.81 - P[..., 1], 0, 0.02)
            * step(P[..., 2], 0.05, 0.08)
        )
        glow = seam * (1 - step(s, 0.30, 0.55)) * step(v, 0.45, 0.75)
        silver = (1 - step(s, 0.16, 0.30)) * step(v, 0.20, 0.34)
        bronze = hue(h, 28, 48, 6) * step(s, 0.22, 0.32) * (1 - step(s, 0.66, 0.78)) * step(np.abs(P[..., 0]), 0.05, 0.07)
        plate = (
            np.clip(silver + bronze, 0, 1)
            * (1 - seam)
            * (1 - step(P[..., 1], 0.90, 0.93) * step(0.18 - np.abs(P[..., 0]), 0, 0.02) * step(P[..., 2], 0.0, 0.03))
        )
        metal = plate * 0.85
        rough = np.clip(0.62 - 0.26 * plate, 0.3, 0.9)
        col = col * (1 + seam[..., None] * np.array([0.0, 0.05, 0.10], np.float32))
    elif name == "loop":
        col = mirrored(col, P, cover, nm, (np.abs(P[..., 0]) < 0.24) & (P[..., 1] > 0.195))
        h, s, v = hsv(col)
        glow = hue(h, 164, 192) * step(s, 0.42, 0.62) * step(v, 0.72, 0.92)
        rough = np.clip(0.46 + 0.10 * step(v, 0.6, 0.8), 0.3, 0.9)
        metal[:] = 0.05
    elif name == "zerodaybody":
        lilac = hue(h, 235, 335, 12) * (1 - step(s, 0.40, 0.60))
        col = col * (1 - lilac[..., None]) + (v * 0.92)[..., None] * np.array([0.95, 0.97, 1.0], np.float32) * lilac[..., None]
        h, s, v = hsv(col)
        red = hue(h, 345, 14) * step(s, 0.70, 0.86) * step(v, 0.38, 0.62) * step(P[..., 2], 0.03, 0.07)
        glow = red
        plate = (1 - step(s, 0.30, 0.50)) * step(v, 0.14, 0.30)
        metal = np.clip(plate * 0.88 * (1 - red), 0, 1)
        rough = np.clip(0.58 - 0.26 * plate - 0.2 * red, 0.2, 0.8)
    elif name == "null":
        stain = hue(h, 240, 20, 20) * (1 - step(s, 0.45, 0.65))
        col = col * (1 - stain[..., None]) + v[..., None] * np.array([0.98, 0.98, 1.0], np.float32) * stain[..., None]
        h, s, v = hsv(col)
        gold = hue(h, 26, 52) * step(s, 0.30, 0.46) * step(v, 0.24, 0.40)
        yy, xx = np.mgrid[: P.shape[0], : P.shape[1]] / np.array([P.shape[0], P.shape[1]]).reshape(2, 1, 1)
        sign = (yy > 0.67) & (xx < 0.66)
        plug = (~sign) * step(P[..., 1], 0.756, 0.762) * step(0.074 - np.abs(P[..., 0]), 0, 0.005)
        col = np.where(sign[..., None], np.array([1.0, 0.78, 0.38], np.float32) * (0.45 + 0.55 * v[..., None]), col * (1 - 0.96 * plug[..., None]))
        white = step(v, 0.40, 0.60) * (1 - gold) * (1 - plug)
        gold = np.where(sign, 1, gold * (1 - plug))
        rough = np.clip(0.34 - 0.10 * white - 0.08 * gold, 0.2, 0.8)
        metal = gold * 0.92
        glow = np.where(sign, 0.34, gold * 0.55)
    elif name == "deadline":
        fire = hue(h, 8, 44) * step(s, 0.62, 0.80) * step(v, 0.55, 0.78)
        violet = hue(h, 258, 306) * step(s, 0.42, 0.60) * step(v, 0.40, 0.60)
        glow = np.clip(np.maximum(fire, violet), 0, 1) * (1 - (P[..., 1] > 0.74) * (P[..., 2] > 0.10) * 0.9)
        eyes = ball(P, (0.047, 0.835, 0.105), 0.014, 0.008) + ball(P, (-0.047, 0.835, 0.105), 0.014, 0.008)
        glow = np.maximum(glow, np.clip(eyes, 0, 1) * step(v, 0.25, 0.5))
        rough = np.clip(0.56 - 0.10 * step(v, 0.2, 0.4), 0.3, 0.9)
        metal[:] = 0.06
        col = np.clip(col * 0.80, 0, 1)
    elif name == "creep":
        eyes = np.clip(ball(P, (-0.026, 0.842, 0.155), 0.020, 0.012) + ball(P, (0.050, 0.858, 0.150), 0.020, 0.012), 0, 1) * step(
            P[..., 2], 0.09, 0.12
        )
        glow = eyes * hue(h, 14, 58) * step(s, 0.55, 0.75) * step(v, 0.45, 0.70)
        bells = (P[..., 1] > 0.80) * (np.abs(P[..., 0]) > 0.085) * hue(h, 30, 60) * step(s, 0.28, 0.42)
        metal = bells * 0.9
        rough = np.clip(0.78 - 0.44 * bells, 0.3, 0.9)
    glow = cv2.GaussianBlur(glow.astype(np.float32), (0, 0), 1.1)
    return col, np.clip(glow, 0, 1).astype(np.float32), ao, rough.astype(np.float32), metal.astype(np.float32)
