"""Draws the soldiers' sheet: each of the four carved once, stood in five ways and seen from two sides: `troops.py <folder>`."""

import sys, os

sys.path.append(os.path.join(os.path.dirname(os.path.abspath(__file__)), "py"))
import numpy as np, torch, torch.nn.functional as TF, cv2
from PIL import Image
from frame import turn, own

D = torch.device("cuda")
CELL = 224
SS = 4
BODY = 0.60
FOOT = 0.07
KINDS = ["footman", "lancer", "mage", "archer"]


def R(x=0, y=0, z=0):
    x, y, z = np.radians([x, y, z])
    X = np.array([[1, 0, 0], [0, np.cos(x), -np.sin(x)], [0, np.sin(x), np.cos(x)]])
    Y = np.array([[np.cos(y), 0, np.sin(y)], [0, 1, 0], [-np.sin(y), 0, np.cos(y)]])
    Z = np.array([[np.cos(z), -np.sin(z), 0], [np.sin(z), np.cos(z), 0], [0, 0, 1]])
    return Y @ X @ Z


"""How each stands, bone by bone: degrees leaning forward, turning to its left, and raising its left side."""


def poses(kind):
    near = kind in ("footman", "lancer")
    ready = dict(
        spine=(6, 0, 0),
        head=(-4, 0, 0),
        armR=(-18, 0, 0),
        handR=(26, 0, 0),
        armL=(-22, 0, -6),
        thighL=(-10, 0, 3),
        thighR=(12, 0, -3),
        shinL=(12, 0, 0),
        shinR=(6, 0, 0),
    )
    if kind == "footman":
        wind = dict(
            spine=(-10, -26, 0),
            head=(6, 18, 0),
            armR=(-150, 0, -14),
            foreR=(-20, 0, 0),
            handR=(128, 0, 0),
            armL=(-50, 0, -6),
            thighL=(-22, 0, 3),
            thighR=(20, 0, -3),
            shinL=(18, 0, 0),
            shinR=(12, 0, 0),
        )
        hit = dict(
            spine=(30, 30, 0),
            chest=(8, 8, 0),
            head=(-20, -20, 0),
            armR=(-62, 0, 10),
            foreR=(10, 0, 0),
            handR=(136, 0, 0),
            armL=(24, 0, 16),
            thighL=(-46, 0, 3),
            thighR=(34, 0, -3),
            shinL=(34, 0, 0),
            shinR=(8, 0, 0),
        )
    elif kind == "lancer":
        wind = dict(
            spine=(-6, -34, 0),
            head=(4, 28, 0),
            armR=(20, 0, -20),
            foreR=(-64, 0, 0),
            handR=(122, 0, 0),
            armL=(-54, 0, -8),
            thighL=(-24, 0, 3),
            thighR=(24, 0, -3),
            shinL=(20, 0, 0),
            shinR=(12, 0, 0),
        )
        hit = dict(
            spine=(24, 34, 0),
            chest=(6, 8, 0),
            head=(-18, -28, 0),
            armR=(-78, 0, 4),
            foreR=(-6, 0, 0),
            handR=(168, 0, 0),
            armL=(26, 0, 18),
            thighL=(-50, 0, 3),
            thighR=(38, 0, -3),
            shinL=(36, 0, 0),
            shinR=(8, 0, 0),
        )
    elif kind == "mage":
        wind = dict(spine=(-8, 0, 0), head=(-6, 0, 0), armR=(-120, 0, -10), foreR=(-14, 0, 0), handR=(128, 0, 0), armL=(-70, 0, 20))
        hit = dict(spine=(18, 10, 0), head=(-10, -8, 0), armR=(-84, 0, 4), handR=(112, 0, 0), armL=(-96, 0, 14), foreL=(-8, 0, 0))
    else:
        wind = dict(
            spine=(-4, -44, 0),
            head=(2, 40, 0),
            armR=(-86, 0, -24),
            handR=(84, 0, 0),
            armL=(-60, 0, 10),
            foreL=(-110, 0, 0),
            thighL=(-12, 0, 3),
            thighR=(16, 0, -3),
            shinL=(12, 0, 0),
        )
        hit = dict(
            spine=(-2, -40, 0),
            head=(0, 38, 0),
            armR=(-88, 0, -24),
            handR=(86, 0, 0),
            armL=(-30, 0, 54),
            foreL=(-30, 0, 0),
            thighL=(-12, 0, 3),
            thighR=(16, 0, -3),
            shinL=(12, 0, 0),
        )
    down = dict(
        spine=(-10, 0, 8),
        head=(-14, 0, 10),
        armR=(-60, 0, -60),
        armL=(-50, 0, 64),
        thighL=(-54, 0, 14),
        thighR=(-22, 0, -12),
        shinL=(58, 0, 0),
        shinR=(22, 0, 0),
    )
    cheer = dict(
        spine=(-10, 0, 0),
        head=(-16, 0, 0),
        armR=(-162, 0, -16),
        foreR=(-6, 0, 0),
        handR=(158, 0, 0),
        armL=(-150, 0, 22),
        foreL=(-12, 0, 0),
        thighL=(-6, 0, 6),
        thighR=(4, 0, -6),
    )
    return [(ready, None), (wind, None), (hit, None), (down, -82), (cheer, None)]


def clean(kind, C, P):
    """Steel is grey: the blue and teal the sculptor's paint left where no picture reached is taken out of it, and what is dark is lifted."""
    cold = (
        np.clip((np.maximum(C[:, 2], C[:, 1]) - C[:, 0] - 0.03) / 0.08, 0, 1)[:, None]
        if kind in ("footman", "lancer")
        else np.zeros((len(C), 1), np.float32)
    )
    if kind == "mage":
        v = C.max(1)
        red = (
            ((C[:, 0] > C[:, 1] * 1.7) & (C[:, 0] > C[:, 2] * 1.25) | (v < 0.16))
            & (np.abs(P[:, 0] + 0.055) > -1)
            & ~((P[:, 2] > 0.02) & (P[:, 1] > 0.56) & (P[:, 1] < 0.86) & (v < 0.16))
        )
        C = np.where(red[:, None], np.array([0.64, 0.045, 0.065], np.float32) * (0.72 + 0.35 * np.clip(v, 0, 0.7))[:, None], C)
    C = C * (1 - cold) + C.max(1, keepdims=True) * 0.92 * cold
    return (C**0.86 * 1.12).astype(np.float32)


"""What each holds, as a line from its foot to its point and how thick it is there: it goes with the hand and never bends."""
HELD = dict(
    footman=((-0.285, 0.40), (-0.36, 0.86), 0.05), lancer=((-0.215, 0.03), (-0.365, 1.0), 0.045), archer=((-0.215, 0.17), (-0.385, 1.0), 0.062)
)


def held(kind, P, W, hand):
    if kind not in HELD:
        return W
    a, b, r = [torch.tensor(v, device=D, dtype=torch.float32) for v in HELD[kind]]
    k = ((P[:, :2] - a) @ (b - a) / ((b - a) @ (b - a))).clamp(0, 1)
    d = (P[:, :2] - a - k[:, None] * (b - a)).norm(dim=1) < r
    if kind == "archer":
        d = d & (P[:, 2] > 0.07)
    W = W.clone()
    W[d] = 0
    W[d, hand] = 1
    return W


def load(kind):
    B = np.load(f"bake/{kind}.npz")
    c = B["cover"]
    P = own(kind, turn(B["pos"][c])).astype(np.float32)
    N = turn(B["normal"][c]).astype(np.float32)
    C = np.load(f"bake/{kind}_paint.npz")["color"][c].astype(np.float32)
    ao = B["ao"][c].astype(np.float32)
    C = clean(kind, C, P)
    rig = np.load(f"bake/{kind}_rig.npz")
    V = own(kind, turn(np.load(f"bake/{kind}_mesh.npz")["V"])).astype(np.float32)
    names = [str(n) for n in rig["names"]]
    used = [str(n) for n in rig["used"]]
    w = rig["w"]
    full = np.zeros((len(V), len(names)), np.float32)
    for i, n in enumerate(used):
        full[:, names.index(n)] = w[:, i]
    vt = torch.tensor(V, device=D)
    ft = torch.tensor(full, device=D)
    W = []
    for a in range(0, len(P), 60000):
        d = torch.cdist(torch.tensor(P[a : a + 60000], device=D), vt)
        t = d.topk(6, 1, largest=False)
        k = 1 / (t.values + 0.004) ** 2
        k = k / k.sum(1, keepdim=True)
        W.append((ft[t.indices] * k[..., None]).sum(1))
    from rigs import RIGS

    par = {n: RIGS[kind][n][0] for n in names}
    return dict(
        P=torch.tensor(P, device=D),
        N=torch.tensor(N, device=D),
        C=torch.tensor(C, device=D),
        ao=torch.tensor(ao, device=D),
        W=held(kind, torch.tensor(P, device=D), torch.cat(W), names.index("handR")),
        names=names,
        J=dict(zip(names, rig["joints"])),
        par=par,
    )


def staff(m):
    """The mage's staff, which the sculptor left hanging in the air: a rod, the hand round it and the crystal over it."""
    rng = np.random.default_rng(3)
    keep = m["P"][:, 0] < 0.20
    hand = m["names"].index("handR")
    P, N, C = [], [], []
    n = 60000
    a = rng.uniform(0, 2 * np.pi, n)
    y = rng.uniform(0.06, 0.86, n)
    r = 0.016 + 0.004 * np.sin(y * 40) * 0.4 + 0.010 * np.clip((y - 0.80) / 0.06, 0, 1)
    nx = np.stack([np.cos(a), 0 * a, np.sin(a)], 1)
    P.append(np.stack([0.245 + r * np.cos(a) + 0.012 * np.sin(y * 6), y, 0.13 + r * np.sin(a)], 1))
    N.append(nx)
    C.append(np.tile([0.40, 0.20, 0.10], (n, 1)))
    d = rng.normal(size=(n, 3))
    d /= np.linalg.norm(d, axis=1, keepdims=True)
    P.append(d * [0.048, 0.040, 0.044] + [0.235, 0.515, 0.125])
    N.append(d)
    C.append(np.tile([0.055, 0.05, 0.06], (n, 1)))
    k = rng.uniform(0, 1, n)[:, None]
    P.append(np.array([0.17, 0.52, 0.10]) * (1 - k) + np.array([0.235, 0.515, 0.125]) * k + d * 0.036)
    N.append(d)
    C.append(np.tile([0.60, 0.045, 0.065], (n, 1)))
    s = np.abs(d).sum(1, keepdims=True)
    o = d / s
    f = np.sign(o)
    f /= np.linalg.norm(f, axis=1, keepdims=True)
    P.append(o * [0.046, 0.085, 0.046] + [0.247, 0.935, 0.13])
    N.append(f)
    C.append(np.tile([0.60, 1.05, 1.2], (n, 1)))
    P, N, C = [torch.tensor(np.concatenate(v), device=D, dtype=torch.float32) for v in (P, N, C)]
    W = torch.zeros(len(P), m["W"].shape[1], device=D)
    W[:, hand] = 1
    W[2 * n : 3 * n, hand] = 0
    W[2 * n : 3 * n, m["names"].index("foreR")] = 1
    m = dict(m)
    m["P"] = torch.cat([m["P"][keep], P])
    m["N"] = torch.cat([m["N"][keep], N])
    m["C"] = torch.cat([m["C"][keep], C])
    m["ao"] = torch.cat([m["ao"][keep], torch.ones(len(P), device=D)])
    m["W"] = torch.cat([m["W"][keep], W])
    return m


def stand(m, pose):
    F = {}
    for n in m["names"]:
        j = np.array(m["J"][n], np.float64)
        r = R(*pose.get(n, (0, 0, 0)))
        if m["par"][n] is None:
            F[n] = (r, j)
        else:
            pr, pt = F[m["par"][n]]
            pj = np.array(m["J"][m["par"][n]], np.float64)
            F[n] = (pr @ r, pt + pr @ (j - pj))
    rows = np.stack([np.concatenate([F[n][0], (F[n][1] - F[n][0] @ np.array(m["J"][n], np.float64))[:, None]], 1) for n in m["names"]])
    M = (m["W"] @ torch.tensor(rows.reshape(len(rows), 12), device=D, dtype=torch.float32)).view(-1, 3, 4)
    return (M[..., :3] @ m["P"][..., None])[..., 0] + M[..., 3], TF.normalize((M[..., :3] @ m["N"][..., None])[..., 0], dim=1)


def shot(P, N, C, ao, yaw, pitch, tall, lies):
    Y = torch.tensor(R(0, yaw, 0) @ R(0, 0, 0), device=D, dtype=torch.float32)
    X = torch.tensor(R(pitch, 0, 0), device=D, dtype=torch.float32)
    if lies is not None:
        L = torch.tensor(R(lies, 0, 0), device=D, dtype=torch.float32)
        mid = torch.tensor([0, 0.42, 0.0], device=D)
        P = (P - mid) @ L.T + torch.tensor([0, 0.16, 0.0], device=D)
        N = N @ L.T
    P = P @ Y.T @ X.T
    N = N @ Y.T @ X.T
    if lies is not None:
        P = P - torch.tensor([0, float(P[:, 1].min()) + 0.06, 0], device=D)
    l = TF.normalize(torch.tensor([-0.42, 0.74, 0.52], device=D), dim=0)
    rim = TF.normalize(torch.tensor([0.3, 0.55, -0.8], device=D), dim=0)
    lit = 0.42 + 0.70 * (N @ l).clamp(min=0) + 0.42 * (1 - N[:, 2].clamp(0, 1)) ** 2 * (N @ rim * 0.5 + 0.5).clamp(min=0)
    c = (C * (lit * ao.clamp(0.15, 1) ** 0.8)[:, None]).clamp(0, 1.2)
    S = CELL * SS
    k = BODY / tall
    x = ((P[:, 0] * k + 0.5) * S).long()
    y = ((1 - FOOT - P[:, 1] * k) * S).long()
    z = -P[:, 2]
    ok = (x >= 0) & (x < S) & (y >= 0) & (y < S)
    i = (y * S + x)[ok]
    dep = torch.full((S * S,), 1e9, device=D).scatter_reduce(0, i, z[ok], "amin")
    near = z[ok] <= dep[i] + 0.012
    acc = torch.zeros(S * S, 4, device=D)
    acc.index_add_(0, i[near], torch.cat([c[ok][near], torch.ones(int(near.sum()), 1, device=D)], 1))
    w = acc[:, 3:4]
    img = (acc[:, :3] / w.clamp(min=1)).view(1, S, S, 3).permute(0, 3, 1, 2)
    m = (w > 0).float().view(1, 1, S, S)
    for _ in range(2):
        ww = TF.avg_pool2d(m, 3, 1, 1)
        f = TF.avg_pool2d(img * m, 3, 1, 1) / ww.clamp(min=1e-6)
        full = (ww > 0.40).float()
        img = torch.where(m > 0, img, f * full)
        m = torch.maximum(m, full)
    a = TF.avg_pool2d(m, SS)
    return TF.avg_pool2d(img * m, SS) / a.clamp(min=1e-5), a


def run(out):
    views = [(180, -14), (142, -14)]
    sheet = torch.zeros(1, 3, CELL * 4, CELL * 10, device=D)
    alpha = torch.zeros(1, 1, CELL * 4, CELL * 10, device=D)
    for r, kind in enumerate(KINDS):
        if ONLY and kind not in ONLY:
            continue
        m = load(kind)
        m = staff(m) if kind == "mage" else m
        tall = TALLS[kind]
        side = -1 if kind == "mage" else 1
        for v, (yaw, pitch) in enumerate(views):
            for p, (pose, lies) in enumerate(poses(kind)):
                P, N = stand(m, {k: (v[0], v[1] * side, v[2] * side) for k, v in pose.items()})
                if lies is None:
                    P = P - torch.tensor([0, float(P[:, 1].kthvalue(max(1, len(P) // 600)).values), 0], device=D)
                img, a = shot(P, N, m["C"], m["ao"], yaw, -pitch, tall, lies)
                x, y = (v * 5 + p) * CELL, r * CELL
                sheet[..., y : y + CELL, x : x + CELL] = img
                alpha[..., y : y + CELL, x : x + CELL] = a
    m = (alpha > 0.02).float()
    t = sheet * m
    for _ in range(10):
        k = TF.avg_pool2d(m, 3, 1, 1)
        f = TF.avg_pool2d(t, 3, 1, 1) / k.clamp(min=1e-6)
        new = (m == 0) & (k > 0)
        t = torch.where(new, f, t)
        m = torch.where(new, torch.ones_like(m), m)
    os.makedirs(out, exist_ok=True)
    rgb = (t[0].permute(1, 2, 0).clamp(0, 1).cpu().numpy() * 255 + 0.5).astype(np.uint8)
    al = (alpha[0, 0].clamp(0, 1).cpu().numpy() * 255 + 0.5).astype(np.uint8)
    Image.fromarray(rgb).save(f"{out}/troops.jpg", quality=90, subsampling=0, optimize=True)
    Image.fromarray(al).save(f"{out}/troops.alpha.jpg", quality=88, optimize=True)
    look = (rgb * (al[..., None] / 255.0) + np.array([52, 56, 66]) * (1 - al[..., None] / 255.0)).astype(np.uint8)
    Image.fromarray(look).save("looks/troops.jpg", quality=90)
    print("TROOPS", {f: os.path.getsize(f"{out}/{f}") // 1024 for f in os.listdir(out)})


TALLS = dict(footman=0.93, lancer=0.93, mage=0.90, archer=0.95)
if __name__ == "__main__":
    ONLY = sys.argv[2:]
    run(sys.argv[1])
