"""The outer skin of a generated mesh as one closed surface: marked in a grid, sealed, told inside from
outside by what the air can reach, and drawn round again."""

import sys, os, time, json, numpy as np
from scipy import ndimage as nd
from scipy.spatial import cKDTree
from topo import glb

N = int(os.environ.get("SOLID_N", "384"))
SEAL = int(os.environ.get("SOLID_SEAL", "9"))

"""Where a cloth comes out of the sculptor with dents: below which share of the height, and how many cells deep they are filled."""
DENTS = {"nullbody": (0.58, 5)}


def sample(V, T, count, rng):
    a, b, c = V[T[:, 0]], V[T[:, 1]], V[T[:, 2]]
    n = np.cross(b - a, c - a)
    area = np.linalg.norm(n, axis=1).astype(np.float64) * 0.5
    p = area / area.sum()
    per = rng.multinomial(count, p)
    idx = np.repeat(np.arange(len(T)), per)
    u = rng.random((len(idx), 2))
    f = u.sum(1) > 1
    u[f] = 1 - u[f]
    n = n / np.maximum(np.linalg.norm(n, axis=1, keepdims=True), 1e-12)
    return (a[idx] + (b[idx] - a[idx]) * u[:, :1] + (c[idx] - a[idx]) * u[:, 1:]).astype(np.float32), n[idx].astype(np.float32)


def nets(S, inside):
    """Naive surface nets on a field that is negative inside."""
    s = S < 0
    X, Y, Z = S.shape
    act = np.zeros((X - 1, Y - 1, Z - 1), np.uint8)
    for i in range(8):
        act += s[i & 1 : X - 1 + (i & 1), (i >> 1) & 1 : Y - 1 + ((i >> 1) & 1), (i >> 2) & 1 : Z - 1 + ((i >> 2) & 1)]
    cells = np.argwhere((act > 0) & (act < 8))
    ids = -np.ones(act.shape, np.int32)
    ids[tuple(cells.T)] = np.arange(len(cells))
    P = np.zeros((len(cells), 3), np.float32)
    W = np.zeros(len(cells), np.float32)
    corner = [np.array([i & 1, (i >> 1) & 1, (i >> 2) & 1]) for i in range(8)]
    for i in range(8):
        for ax in range(3):
            j = i | (1 << ax)
            if j == i:
                continue
            a = S[tuple((cells + corner[i]).T)]
            b = S[tuple((cells + corner[j]).T)]
            m = (a < 0) != (b < 0)
            t = np.where(m, a / np.where(m, a - b, 1), 0)
            q = corner[i] + t[:, None] * (corner[j] - corner[i])
            P[m] += q[m]
            W[m] += 1
    V = cells + P / np.maximum(W, 1)[:, None]
    F = []
    for ax in range(3):
        o = [i for i in range(3) if i != ax]
        hi = [slice(None)] * 3
        lo = [slice(None)] * 3
        lo[ax] = slice(0, -1)
        hi[ax] = slice(1, None)
        d = s[tuple(lo)] != s[tuple(hi)]
        e = np.argwhere(d)
        keep = (e[:, o[0]] > 0) & (e[:, o[1]] > 0) & (e[:, o[0]] < S.shape[o[0]] - 1) & (e[:, o[1]] < S.shape[o[1]] - 1)
        e = e[keep]
        q = []
        for du, dv in ((1, 1), (0, 1), (0, 0), (1, 0)):
            c = e.copy()
            c[:, o[0]] -= du
            c[:, o[1]] -= dv
            q.append(ids[tuple(c.T)])
        q = np.stack(q, 1)
        neg = s[tuple(e.T)]
        flip = neg if ax != 1 else ~neg
        q[~flip] = q[~flip][:, ::-1]
        F.append(q)
    F = np.concatenate(F)
    F = F[(F >= 0).all(1)]
    a = np.linalg.norm(V[F[:, 0]] - V[F[:, 2]], axis=1)
    b = np.linalg.norm(V[F[:, 1]] - V[F[:, 3]], axis=1)
    m = a <= b
    T = np.concatenate([F[m][:, [0, 1, 2]], F[m][:, [0, 2, 3]], F[~m][:, [1, 2, 3]], F[~m][:, [1, 3, 0]]])
    return V.astype(np.float32), T


def votes(mark, dirs=128):
    """For every place, the share of the ways out of it that end on the mesh."""
    import torch, torch.nn.functional as TF

    d = torch.device("cuda")
    m = torch.from_numpy(mark).to(d)[None, None].float()
    m = TF.max_pool3d(m, 3, 1, 1)[0, 0] > 0
    k = np.arange(dirs) + 0.5
    phi = np.arccos(1 - 2 * k / dirs)
    th = np.pi * (1 + 5**0.5) * k
    D = np.stack([np.cos(th) * np.sin(phi), np.sin(th) * np.sin(phi), np.cos(phi)], 1)
    out = torch.zeros(m.shape, dtype=torch.int16, device=d)
    steps = int(np.ceil(np.log2(max(m.shape) * 1.2)))

    def shifted(a, o):
        r = torch.zeros_like(a)
        src = []
        dst = []
        for n, v in zip(a.shape, o):
            if abs(v) >= n:
                return r
            src.append(slice(max(v, 0), n + min(v, 0)))
            dst.append(slice(max(-v, 0), n + min(-v, 0)))
        r[tuple(dst)] = a[tuple(src)]
        return r

    for v in D:
        h = shifted(m, [int(round(x)) for x in v])
        h |= m
        for j in range(1, steps):
            h |= shifted(h, [int(round(x * 2**j)) for x in v])
        out += h
    return (out.float() / dirs).cpu().numpy()


def run(name, src, out, thr=float(os.environ.get("SOLID_VOTE", "0.82"))):
    t0 = time.time()
    rng = np.random.default_rng(1)
    V, T = glb(f"{src}/{name}_hi.glb")
    V = V.astype(np.float32)
    lo = V.min(0)
    hi = V.max(0)
    step = (hi - lo).max() / N
    pad = 10
    o = lo - pad * step
    dim = np.ceil((hi - lo) / step).astype(int) + 2 * pad + 1
    dim += dim % 2
    P, Nn = sample(V, T, 6_000_000, rng)
    g = np.floor((P - o) / step).astype(np.int32)
    mark = np.zeros(dim, bool)
    mark[tuple(g.T)] = True
    import torch, torch.nn.functional as TF

    half = mark.reshape(dim[0] // 2, 2, dim[1] // 2, 2, dim[2] // 2, 2).any((1, 3, 5))
    vote = votes(half)
    up = (
        TF.interpolate(torch.from_numpy(vote)[None, None].cuda(), size=tuple(int(x) for x in dim), mode="trilinear", align_corners=False)[0, 0]
        .cpu()
        .numpy()
    )
    solid = (up > thr) | mark
    ball = nd.generate_binary_structure(3, 1)
    solid = nd.binary_closing(solid, ball, iterations=1)
    if name in DENTS:
        share, deep = DENTS[name]
        top = pad + int(share * (dim[1] - 2 * pad))
        filled = nd.binary_closing(solid[:, : top + 2 * deep], nd.generate_binary_structure(3, 2), iterations=deep)
        solid[:, :top] |= filled[:, :top]
    lab, k = nd.label(solid)
    size = np.bincount(lab.ravel())
    size[0] = 0
    keep = np.zeros(len(size), bool)
    keep[size > max(600, size.max() * 0.0004)] = True
    solid = keep[lab]
    air, k2 = nd.label(~solid)
    solid = air != air[0, 0, 0]
    print(
        name,
        "grid",
        tuple(int(x) for x in dim),
        "parts",
        k,
        "kept",
        int(keep.sum()),
        "filled",
        round(float(solid.mean()), 4),
        round(time.time() - t0, 1),
        flush=True,
    )
    F = torch.from_numpy(np.where(solid, -1.0, 1.0).astype(np.float32)).cuda()[None, None]
    s = 1.0
    r = 4
    x = torch.arange(-r, r + 1, device="cuda").float()
    w = torch.exp(-x * x / (2 * s * s))
    w /= w.sum()
    for ax in range(3):
        sh = [1, 1, 1, 1, 1]
        sh[2 + ax] = 2 * r + 1
        pd = [0, 0, 0]
        pd[ax] = r
        F = TF.conv3d(F, w.view(sh), padding=pd) if True else F
    F = F[0, 0].cpu().numpy()
    F[[0, -1]] = 1
    F[:, [0, -1]] = 1
    F[:, :, [0, -1]] = 1
    A, B = nets(F, None)
    A = A + 0.5
    pick = rng.permutation(len(P))[:2_000_000]
    tree = cKDTree((P[pick] - o) / step)
    NN = Nn[pick]
    e = np.concatenate([B[:, [0, 1]], B[:, [1, 2]], B[:, [2, 0]]])
    cnt = np.maximum(np.bincount(e.ravel(), minlength=len(A)), 1)

    def smooth(A, k):
        acc = np.stack([np.bincount(e[:, 0], A[e[:, 1], a], len(A)) + np.bincount(e[:, 1], A[e[:, 0], a], len(A)) for a in range(3)], 1)
        return A + (acc / cnt[:, None] - A) * k

    def normals(A):
        n = np.cross(A[B[:, 1]] - A[B[:, 0]], A[B[:, 2]] - A[B[:, 0]])
        m = np.stack([np.bincount(B.ravel(), np.repeat(n[:, a], 3), len(A)) for a in range(3)], 1)
        return m / np.maximum(np.linalg.norm(m, axis=1, keepdims=True), 1e-9)

    for k in range(3):
        n = normals(A)
        d, i = tree.query(A, k=8, workers=8)
        same = (NN[i] * n[:, None, :]).sum(2) > 0.2
        off = ((tree.data[i] - A[:, None, :]) * n[:, None, :]).sum(2)
        off = np.where(same & (d < 3.0), off, np.nan)
        ok = np.isfinite(off).any(1)
        h = np.zeros(len(A))
        h[ok] = np.nanmean(off[ok], 1)
        A = A + n * np.clip(h, -1.5, 1.5)[:, None] * 0.8
        A = smooth(A, 0.18 if k < 2 else 0.08)
    A = (A * step + o).astype(np.float32)
    np.savez(out, V=A, T=B.astype(np.int32))
    s = np.sort(e, 1)
    _, cc = np.unique(s[:, 0].astype(np.int64) * 10**8 + s[:, 1], return_counts=True)
    print(
        name,
        "skin V",
        len(A),
        "F",
        len(B),
        "edges",
        dict(zip(*[x.tolist() for x in np.unique(cc, return_counts=True)])),
        "chi",
        len(A) - len(cc) + len(B),
        round(time.time() - t0, 1),
        flush=True,
    )


if __name__ == "__main__":
    for n in sys.argv[2:]:
        run(n, sys.argv[1], f"bake/{n}_skin.npz")
