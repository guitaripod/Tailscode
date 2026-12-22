"""A thin part made straight out of its picture, for what is as flat as one: `relief.py <name>`. What stands out of the plain ground is
cut out, given a front and a back that swell away from its rim, and bent as a wing is; the picture is its paint and its carving."""

import sys, os

sys.path.append(os.path.join(os.path.dirname(os.path.abspath(__file__)), "py"))
import numpy as np, cv2
from scipy.spatial import Delaunay
from frame import turn

back = lambda a: np.stack([a[..., 0], -a[..., 2], a[..., 1]], -1)


def halo(n=1024):
    """A ring of gold with rays, drawn."""
    im = np.full((n, n, 3), 190, np.uint8)
    c = n / 2
    k = 4
    big = np.full((n * k, n * k), 0, np.uint8)
    C = n * k / 2
    R = n * k * 0.30
    cv2.circle(big, (int(C), int(C)), int(R * 1.10), 255, -1, cv2.LINE_AA)
    cv2.circle(big, (int(C), int(C)), int(R * 0.90), 0, -1, cv2.LINE_AA)
    for i in range(24):
        a = np.pi * 2 * i / 24 - np.pi / 2
        long = 1.60 if i % 6 == 0 else (1.42 if i % 2 == 0 else 1.26)
        w = 0.052 if i % 2 == 0 else 0.034
        d = np.array([np.cos(a), np.sin(a)])
        s = np.array([-d[1], d[0]])
        p = (
            np.array(
                [
                    d * R * 1.06 + s * R * w,
                    d * R * 1.06 - s * R * w,
                    d * R * (1.06 + (long - 1.06) * 0.45) - s * R * w * 1.5,
                    d * R * long,
                    d * R * (1.06 + (long - 1.06) * 0.45) + s * R * w * 1.5,
                ]
            )
            + C
        )
        cv2.fillConvexPoly(big, p.astype(np.int32), 255, cv2.LINE_AA)
    m = cv2.resize(big, (n, n), interpolation=cv2.INTER_AREA).astype(np.float32) / 255
    yy, xx = np.mgrid[:n, :n]
    r = np.hypot(xx - c, yy - c) / (n * 0.30)
    shade = 0.72 + 0.28 * np.cos((r - 1) * 18) * np.exp(-(((r - 1) / 0.16) ** 2)) + 0.12 * (yy < c)
    gold = np.array([222, 168, 74], np.float32) * shade[..., None]
    return (im * (1 - m[..., None]) + gold * m[..., None]).clip(0, 255).astype(np.uint8)


"""For each: its picture, what of it is left out (polygons in shares of the picture), how thick, how it is bent, how far apart its
points are at the rim and inside."""
PARTS = {
    "feather": dict(
        src="concepts/nullwing_105.png",
        out=[[(0, 0.30), (0.135, 0.47), (0.205, 0.60), (0.33, 0.70), (0.33, 1), (0, 1)]],
        thick=0.020,
        sweep=lambda x, y: -0.34 * np.clip(x - 0.1, 0, 1) ** 1.4 + 0.05 * np.sin(np.clip(y, 0, 1) * 3.0),
        rim=8,
        inside=30,
        carve=0.010,
    ),
    "leather": dict(
        src="concepts/deadlinewing_106.png",
        out=[[(0, 0), (0.10, 0), (0.30, 0.44), (0.345, 0.52), (0.30, 0.66), (0.22, 1), (0, 1)]],
        thick=0.016,
        sweep=lambda x, y: -0.30 * np.clip(x - 0.2, 0, 1) ** 1.3 + 0.09 * np.sin(np.clip((x - 0.15) * 1.45, 0, 1) * np.pi) ** 2,
        rim=8,
        inside=32,
        carve=0.012,
    ),
    "halo": dict(src=halo, out=[], thick=0.014, sweep=lambda x, y: x * 0, rim=9, inside=26, carve=0.004),
}


def cut(im, out):
    f = im.astype(np.float32) / 255
    lum = f.mean(-1)
    sat = (f.max(-1) - f.min(-1)) / np.maximum(f.max(-1), 1e-3)
    m = ((lum < 0.40) | ((sat > 0.20) & (lum < 0.80))).astype(np.uint8)
    n = im.shape[0]
    for p in out:
        cv2.fillPoly(m, [(np.array(p) * n).astype(np.int32)], 0)
    m = cv2.morphologyEx(m, cv2.MORPH_CLOSE, np.ones((5, 5), np.uint8))
    m = cv2.morphologyEx(m, cv2.MORPH_OPEN, np.ones((4, 4), np.uint8))
    k, lab, st, _ = cv2.connectedComponentsWithStats(m)
    keep = (lab == 1 + np.argmax(st[1:, 4])).astype(np.uint8)
    hole = 1 - keep
    k, lab, st, _ = cv2.connectedComponentsWithStats(hole)
    for i in range(1, k):
        if st[i, 4] < (160 if not out else 60000) and not (lab[0, 0] == i or lab[-1, -1] == i or lab[0, -1] == i or lab[-1, 0] == i):
            keep[lab == i] = 1
    return keep


def run(name):
    p = PARTS[name]
    im = p["src"]() if callable(p["src"]) else cv2.cvtColor(cv2.imread(p["src"]), cv2.COLOR_BGR2RGB)
    n = im.shape[0]
    m = cut(im, p["out"])
    ys, xs = np.nonzero(m)
    lo = np.array([xs.min(), ys.min()])
    hi = np.array([xs.max(), ys.max()])
    S = float((hi - lo).max())
    pad = int(S * 0.03)
    a = lo - pad
    size = int(S + 2 * pad)
    M = np.float32([[1, 0, -a[0]], [0, 1, -a[1]]])
    im = cv2.warpAffine(im, M, (size, size), borderMode=cv2.BORDER_REPLICATE)
    m = cv2.warpAffine(m, M, (size, size))
    im = cv2.resize(im, (1024, 1024), interpolation=cv2.INTER_CUBIC)
    m = (cv2.resize(m * 255, (1024, 1024), interpolation=cv2.INTER_LINEAR) > 127).astype(np.uint8)
    n = 1024
    d = cv2.distanceTransform(m, cv2.DIST_L2, 5) / n
    lum = im.astype(np.float32).mean(-1) / 255
    L = np.where(m > 0, lum, lum[m > 0].mean())
    fine = cv2.GaussianBlur(L, (0, 0), 1.6) - cv2.GaussianBlur(L, (0, 0), 18)
    swell = p["thick"] * (1 - np.exp(-d / 0.012))
    hgt = (swell + np.clip(fine, -0.12, 0.12) * p["carve"] * np.minimum(1, d / 0.006) * 2) * (m > 0)
    yy, xx = np.mgrid[:n, :n].astype(np.float32)
    X = xx / n
    Y = 1 - yy / n
    Zs = p["sweep"](X, Y).astype(np.float32)

    def side(sign):
        P = np.stack([X, Y, Zs + sign * hgt], -1).astype(np.float32)
        dx = cv2.Sobel(P, cv2.CV_32F, 1, 0, ksize=3)
        dy = cv2.Sobel(P, cv2.CV_32F, 0, 1, ksize=3)
        N = np.cross(dx, -dy) * sign
        N /= np.maximum(np.linalg.norm(N, axis=-1, keepdims=True), 1e-9)
        return P, N

    F, FN = side(1)
    B, BN = side(-1)
    cs, _ = cv2.findContours(m, cv2.RETR_CCOMP, cv2.CHAIN_APPROX_NONE)
    rim = []
    for c in cs:
        c = c[:, 0, :].astype(np.float32)
        if len(c) < 24:
            continue
        rim.append(c[:: max(1, p["rim"])])
        q = cv2.approxPolyDP(c[:, None].astype(np.int32), 2.0, True)[:, 0].astype(np.float32)
        rim.append(q)
    rim = np.unique(np.concatenate(rim), axis=0)
    keep = []
    seen = {}
    for q in rim:
        k = (int(q[0] // 4), int(q[1] // 4))
        if k not in seen:
            seen[k] = 1
            keep.append(q)
    rim = np.array(keep)
    g = np.arange(p["inside"] / 2, n, p["inside"])
    gx, gy = np.meshgrid(g, g)
    gx = gx + (np.arange(len(g))[:, None] % 2) * p["inside"] / 2
    ins = np.stack([gx.ravel(), gy.ravel()], 1)
    ins = ins[(ins < n - 1).all(1)]
    ins = ins[d[ins[:, 1].astype(int), ins[:, 0].astype(int)] > p["inside"] * 0.42 / n]
    Q = np.concatenate([rim, ins])
    T = Delaunay(Q).simplices
    at = lambda q: m[np.clip(q[:, 1], 0, n - 1).astype(int), np.clip(q[:, 0], 0, n - 1).astype(int)] > 0
    a, b, c = Q[T[:, 0]], Q[T[:, 1]], Q[T[:, 2]]
    soft = cv2.dilate(m, np.ones((3, 3), np.uint8))
    on = lambda q: soft[np.clip(q[:, 1], 0, n - 1).astype(int), np.clip(q[:, 0], 0, n - 1).astype(int)] > 0
    T = T[at((a + b + c) / 3) & on((a + b) / 2) & on((b + c) / 2) & on((a + c) / 2)]
    a, b, c = Q[T[:, 0]], Q[T[:, 1]], Q[T[:, 2]]
    ccw = ((b - a)[:, 0] * -(c - a)[:, 1] - (-(b - a)[:, 1]) * (c - a)[:, 0]) > 0
    T[~ccw] = T[~ccw][:, ::-1]
    use = np.unique(T)
    re = np.full(len(Q), -1)
    re[use] = np.arange(len(use))
    Q = Q[use]
    T = re[T]
    r = np.minimum(Q.astype(int), n - 1)
    nr = len(rim)
    isrim = use < nr
    k = len(Q)
    front = F[r[:, 1], r[:, 0]].copy()
    rear = B[r[:, 1], r[:, 0]].copy()
    mid = (front + rear) / 2
    front[isrim] = mid[isrim]
    rear[isrim] = mid[isrim]
    num = np.where(isrim, np.arange(k), -1)
    inner = np.flatnonzero(~isrim)
    num[inner] = k + np.arange(len(inner))
    V = np.concatenate([front, rear[inner]])
    Lf = np.arange(k)
    Lb = num
    uv = Q / n
    col = im.astype(np.float32) / 255
    hsv = cv2.cvtColor(col, cv2.COLOR_RGB2HSV)
    gold = ((hsv[..., 0] > 25) & (hsv[..., 0] < 60) & (hsv[..., 1] > 0.30) & (hsv[..., 2] > 0.25)).astype(np.float32)
    gold = cv2.GaussianBlur(gold, (0, 0), 1.0)
    if name == "halo":
        gold[:] = 1
    mr = np.stack([np.zeros_like(gold), 0.58 - 0.28 * gold, 0.04 + 0.86 * gold], -1).astype(np.float32)
    ao = np.clip(1 + fine * 1.6, 0.55, 1).astype(np.float32)
    cov = cv2.erode(m, np.ones((2, 2), np.uint8)) > 0
    for tag, ax in (("", 1), ("up", 0)):
        off = np.array([1.0, 0]) if ax == 1 else np.array([0, 1.0])
        sc = np.array([0.5, 1]) if ax == 1 else np.array([1, 0.5])
        U = np.concatenate([uv * sc, (uv + off) * sc]).astype(np.float32)
        LL = np.concatenate([Lf, Lb]).astype(np.int32)
        TT = np.concatenate([T, T[:, ::-1] + k]).astype(np.int32)
        cat = lambda x, y: np.concatenate([x, y], ax)
        np.savez(f"bake/{name}{tag}_mesh.npz", V=back(V), N=np.zeros((1, 3)), T=TT, L=LL, U=U)
        np.savez(f"bake/{name}{tag}_skin.npz", V=back(V), T=LL[TT])
        np.savez(
            f"bake/{name}{tag}.npz",
            pos=back(cat(F, B)),
            cover=cat(cov, cov),
            color=cat(col, col),
            mr=cat(mr, mr),
            normal=back(cat(FN, BN)),
            ao=cat(ao, ao),
        )
        np.savez(f"bake/{name}{tag}_paint.npz", color=cat(col, col))
    e = np.sort(np.concatenate([LL[TT][:, [0, 1]], LL[TT][:, [1, 2]], LL[TT][:, [2, 0]]]), 1)
    _, c = np.unique(e, axis=0, return_counts=True)
    print(
        "RELIEF",
        name,
        "corners",
        len(LL),
        "triangles",
        len(TT),
        "edges by faces",
        dict(zip(*np.unique(c, return_counts=True))),
        "box",
        V.min(0).round(2),
        V.max(0).round(2),
    )
    o = np.concatenate([im, np.repeat(m[..., None] * 255, 3, -1), ((FN * 0.5 + 0.5) * 255).astype(np.uint8)], 1)
    pts = (Q).astype(int)
    [
        cv2.line(o, (int(x[0]) + 1024, int(x[1])), (int(y[0]) + 1024, int(y[1])), (90, 160, 255), 1)
        for t in T
        for x, y in ((Q[t[0]], Q[t[1]]), (Q[t[1]], Q[t[2]]))
    ]
    cv2.imwrite(f"looks/{name}_relief.jpg", cv2.cvtColor(cv2.resize(o, (1800, 600), interpolation=cv2.INTER_AREA), cv2.COLOR_RGB2BGR))


if __name__ == "__main__":
    for n in sys.argv[1:]:
        run(n)
