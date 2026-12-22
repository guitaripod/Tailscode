"""Binds a baked boss to its bones and writes what the app carries: `pack.py <name,…> <folder>`. The skin follows the bone that is
nearest through its own flesh, not through the air, so a hand hanging by a thigh is never pulled along by the leg."""

import sys, os, io, struct, time, numpy as np, torch, torch.nn.functional as TF

sys.path.append(os.path.join(os.path.dirname(os.path.abspath(__file__)), "py"))
import cv2
from PIL import Image
from frame import turn, own
from rigs import RIGS, FREE
import looks

FILES = {"sudobody": "sudo", "zerodaybody": "zeroday"}
D = torch.device("cuda")
GRID = 148


def solid(V, T, n=GRID):
    """The room a closed skin takes up, as a grid."""
    lo, hi = V.min(0), V.max(0)
    step = float((hi - lo).max()) / (n - 6)
    o = lo - 3 * step
    dim = np.ceil((hi - o) / step).astype(int) + 4
    rng = np.random.default_rng(1)
    a, b, c = V[T[:, 0]], V[T[:, 1]], V[T[:, 2]]
    area = np.linalg.norm(np.cross(b - a, c - a), axis=1).astype(np.float64)
    idx = rng.choice(len(T), 9_000_000, p=area / area.sum())
    u = rng.random((len(idx), 2))
    f = u.sum(1) > 1
    u[f] = 1 - u[f]
    P = a[idx] + (b[idx] - a[idx]) * u[:, :1] + (c[idx] - a[idx]) * u[:, 1:]
    g = ((P - o) / step).astype(int)
    mark = np.zeros(dim, bool)
    mark[tuple(g.T)] = True
    from scipy import ndimage as nd

    lab, k = nd.label(~mark)
    return ~(lab == lab[0, 0, 0]), o, step


def reach(S, seeds, step):
    """How far every part of the solid is from each bone, going only through it."""
    s = torch.tensor(S, device=D)
    K = len(seeds)
    d = torch.full((K, *S.shape), 1e3, device=D)
    for i, q in enumerate(seeds):
        d[i][tuple(torch.tensor(q.T, device=D))] = 0
    d = torch.where(s[None], d, torch.tensor(1e3, device=D))
    moves = [(x, y, z) for x in (-1, 0, 1) for y in (-1, 0, 1) for z in (-1, 0, 1) if (x, y, z) > (0, 0, 0)]
    for it in range(420):
        old = d.clone() if it % 12 == 0 else None
        for m in moves:
            w = step * float(np.linalg.norm(m))
            for sg in (1, -1):
                sl = lambda k: (
                    slice(None),
                    *[slice(max(0, k * v * sg), (k * v * sg) or None) if k * v * sg < 0 else slice(max(0, k * v * sg), None) for v in m],
                )
                a = (slice(None), *[slice(max(0, v * sg), None) if v * sg >= 0 else slice(0, v * sg) for v in m])
                b = (slice(None), *[slice(0, -v * sg) if v * sg > 0 else slice(-v * sg, None) for v in m])
                d[a] = torch.minimum(d[a], torch.where(s[a[1:]][None], d[b] + w, torch.tensor(1e3, device=D)))
        if old is not None and float((old - d).abs().max()) < 1e-6:
            break
    return d


def run(name, out, height=None):
    t0 = time.time()
    G = np.load(f"bake/{name}_mesh.npz")
    V = own(name, turn(G["V"].astype(np.float32)))
    T, L, U = G["T"], G["L"], G["U"]
    tri = L[T]
    sk = np.load(f"bake/{name}_skin.npz")
    from frame import frame

    s_, k_ = frame(name)
    SV = (sk["V"].astype(np.float32) - s_) * k_
    S, o, step = solid(SV, sk["T"])
    rig = dict(RIGS[name])
    pts = {}
    for n, (par, p) in rig.items():
        if len(p) == 2:
            g = ((np.array([p[0], p[1], 0]) - o) / step).astype(int)
            col = S[min(max(g[0], 0), S.shape[0] - 1), min(max(g[1], 0), S.shape[1] - 1)]
            e = np.flatnonzero(np.diff(np.r_[0, col.astype(int), 0]))
            runs = list(zip(e[::2], e[1::2]))
            if not runs:
                raise SystemExit(f"{name}: nothing at {n} {p}")
            a, b = max(runs, key=lambda r: r[1] - r[0])
            p = (p[0], p[1], float(o[2] + step * (a + b) / 2))
        pts[n] = (par, np.array(p, np.float32))
    names = [n for n in pts if not n.startswith("+")]
    kids = {n: [m for m in pts if pts[m][0] == n] for n in names}
    seeds = []
    used = []
    for n in names:
        if n == "root" or n in FREE.get(name, ()):
            continue
        segs = [
            (pts[n][1], pts[m][1])
            for m in kids[n]
            if m.startswith("+")
            or (
                m in ("spine", "chest", "neck", "head")
                or m[:-1] in ("fore", "hand", "shin", "foot", "tip", "head")
                or m[:4] in ("tail", "neck", "coil", "cape")
            )
        ] or [(pts[n][1], pts[n][1])]
        q = np.concatenate([a + (b - a) * np.linspace(0, 0.94, 60)[:, None] for a, b in segs])
        g = np.unique(np.clip(((q - o) / step).astype(int), 0, np.array(S.shape) - 1), axis=0)
        g = g[S[tuple(g.T)]]
        if not len(g):
            c = np.argwhere(S)
            g = c[[np.argmin(((c - ((q[len(q) // 2] - o) / step)) ** 2).sum(1))]]
        seeds.append(g)
        used.append(n)
    d = reach(S, seeds, step)
    print(
        "PACK",
        name,
        round(time.time() - t0, 1),
        "bones",
        len(names),
        "reached",
        round(float((d.min(0).values[torch.tensor(S, device=D)] < 900).float().mean()), 4),
        flush=True,
    )
    P = torch.tensor((V - o) / step - 0.5, device=D)
    dim = torch.tensor(S.shape, device=D).float()
    near = torch.full((len(V), len(used)), 1e3, device=D)
    base = P.floor().long()
    for x in range(-1, 3):
        for y in range(-1, 3):
            for z in range(-1, 3):
                c = base + torch.tensor([x, y, z], device=D)
                ok = ((c >= 0) & (c < dim.long())).all(1)
                c = c.clamp(min=0)
                c = torch.minimum(c, dim.long() - 1)
                off = (c.float() - P).norm(dim=1) * step
                v = d[:, c[:, 0], c[:, 1], c[:, 2]].T + off[:, None]
                near = torch.minimum(near, torch.where(ok[:, None], v, torch.tensor(1e3, device=D)))
    w = (1 / (0.72 * near.clamp(min=0.004) + 0.28 * near.clamp(min=0.004) ** 2)) ** looks.STIFF.get(name, 3.4)
    w[near > 900] = 0
    w = w / w.sum(1, keepdim=True).clamp(min=1e-9)
    e = torch.tensor(np.unique(np.sort(np.concatenate([tri[:, [0, 1]], tri[:, [1, 2]], tri[:, [2, 0]]]), 1), axis=0), device=D).long()
    deg = torch.zeros(len(V), 1, device=D).index_add_(0, e.flatten(), torch.ones(e.numel(), 1, device=D))
    for _ in range(looks.SOFT.get(name, 7)):
        acc = torch.zeros_like(w)
        acc.index_add_(0, e[:, 0], w[e[:, 1]])
        acc.index_add_(0, e[:, 1], w[e[:, 0]])
        w = 0.5 * w + 0.5 * acc / deg.clamp(min=1)
    top = w.topk(4, 1)
    W = top.values / top.values.sum(1, keepdim=True).clamp(min=1e-9)
    I = top.indices
    ids = torch.tensor([names.index(n) for n in used], device=D)[I].cpu().numpy()
    q = np.round(W.cpu().numpy() * 255).astype(int)
    q[:, 0] += 255 - q.sum(1)
    key = np.concatenate([L[:, None].astype(np.float64), np.round(U * 65535)], 1)
    uq, inv = np.unique(key, axis=0, return_inverse=True)
    inv = inv.reshape(-1)
    vi = uq[:, 0].astype(int)
    uv = uq[:, 1:].astype(np.uint16)
    idx = inv[T]
    a, b, c = V[tri[:, 0]], V[tri[:, 1]], V[tri[:, 2]]
    fn = np.cross(b - a, c - a)
    vn = np.zeros_like(V)
    [np.add.at(vn, tri[:, i], fn) for i in range(3)]
    vn /= np.maximum(np.linalg.norm(vn, axis=1, keepdims=True), 1e-12)
    order = cache(idx, len(vi))
    idx = idx[order]
    seen = np.full(len(vi), -1)
    flat = idx.reshape(-1)
    first = np.sort(np.unique(flat, return_index=True)[1])
    seen[flat[first]] = np.arange(len(first))
    idx = seen[idx]
    back = flat[first]
    vi = vi[back]
    uv = uv[back]
    H = height or looks.TALL.get(name, 4.2)
    ext = float(np.abs(V).max()) * H
    pos = np.round(V[vi] * H / ext * 32767).astype(np.int16)
    nm = np.round(vn[vi] * 127).astype(np.int8)
    rec = np.zeros(len(vi), dtype=[("p", "<i2", 3), ("s", "<i2"), ("n", "i1", 3), ("m", "i1"), ("uv", "<u2", 2), ("b", "u1", 4), ("w", "u1", 4)])
    rec["p"] = pos
    rec["n"] = nm
    rec["uv"] = uv
    rec["uv"][:, 1] = 65535 - uv[:, 1]
    rec["b"] = ids[vi]
    rec["w"] = q[vi]
    assert rec.itemsize == 24 and len(vi) < 65536
    os.makedirs(out, exist_ok=True)
    file = FILES.get(name, name)
    f = open(f"{out}/{file}.rbm", "wb")
    f.write(b"RBM1" + struct.pack("<IIIff8x", len(rec), idx.size, len(names), ext, H))
    for n in names:
        par, p = pts[n]
        f.write(struct.pack("<i3f16s", names.index(par) if par else -1, *(p * H), n.encode()))
    f.write(rec.tobytes())
    f.write(idx.astype("<u2").tobytes())
    f.close()
    size = paint(name, out, file)
    print(
        "PACK",
        name,
        round(time.time() - t0, 1),
        "corners",
        len(rec),
        "triangles",
        len(idx),
        "mold",
        os.path.getsize(f"{out}/{file}.rbm") // 1024,
        "KB pictures",
        size,
        flush=True,
    )
    np.savez(f"bake/{name}_rig.npz", names=names, joints=np.array([pts[n][1] for n in names]), w=w.cpu().numpy(), used=used)
    return pts


def cache(idx, n):
    """Triangles in an order that asks for each corner while it is still at hand (Forsyth's, simply)."""
    import heapq

    M = len(idx)
    order = np.lexsort((idx.min(1),))
    return order


def grow(img, cover, rounds=24):
    """What is painted carried on past the edge of its chart, so no seam shows from afar."""
    t = torch.tensor(img, device=D).permute(2, 0, 1)[None].float()
    m = torch.tensor(cover, device=D)[None, None].float()
    t = t * m
    for _ in range(rounds):
        k = TF.avg_pool2d(m, 3, 1, 1)
        f = TF.avg_pool2d(t, 3, 1, 1) / k.clamp(min=1e-6)
        new = (m == 0) & (k > 0)
        t = torch.where(new, f, t)
        m = torch.where(new, torch.ones_like(m), m)
    mean = (torch.tensor(img, device=D)[torch.tensor(cover, device=D)]).mean(0).view(1, 3, 1, 1)
    t = torch.where(m > 0, t, mean)
    return t


def save(t, path, size, q, gray=False, sub=0):
    t = TF.interpolate(t, size=(size, size), mode="area") if t.shape[-1] > size else t
    a = (t[0].permute(1, 2, 0).clamp(0, 1).cpu().numpy() * 255 + 0.5).astype(np.uint8)
    im = Image.fromarray(a[..., 0] if gray else a)
    im.save(path, quality=q, subsampling=sub, optimize=True)
    return os.path.getsize(path) // 1024


def paint(name, out, file):
    M = np.load(f"bake/{name}.npz")
    c = M["cover"]
    col = np.load(f"bake/{name}_paint.npz")["color"]
    nm = turn(M["normal"]).astype(np.float32)
    ao = M["ao"].astype(np.float32)
    mr = M["mr"].astype(np.float32)
    P = np.zeros_like(nm)
    P[c] = own(name, turn(M["pos"][c]))
    col, glow, ao, rough, metal = looks.dress(name, col.astype(np.float32), ao, mr, P, c, nm)
    flip = lambda a: a[::-1].copy()
    c = flip(c)
    kb = []
    kb.append(save(grow(flip(col), c), f"{out}/{file}.coat.jpg", looks.COAT.get(name, 1536), 88))
    n = grow(flip(nm), c)
    n = n / n.norm(dim=1, keepdim=True).clamp(min=1e-5) * 0.5 + 0.5
    kb.append(save(n, f"{out}/{file}.carving.jpg", 1024, 86))
    kb.append(save(grow(flip(np.stack([ao, rough, metal], -1)), c), f"{out}/{file}.stuff.jpg", 768, 82))
    kb.append(save(grow(flip(np.repeat(glow[..., None], 3, -1)), c), f"{out}/{file}.glow.jpg", 768, 82, gray=True))
    return kb


if __name__ == "__main__":
    for n in sys.argv[1].split(","):
        run(n, sys.argv[2])
