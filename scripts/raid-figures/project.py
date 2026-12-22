"""Lays the painted picture back on the front of the mesh that was made from it: finds where the
picture was looked at from, bends what is left to fit, and keeps the baked colour everywhere the
picture could not see."""

import sys, os, time, json, numpy as np, torch, torch.nn.functional as TF, colorsys

sys.path.append(os.path.join(os.path.dirname(os.path.abspath(__file__)), "py"))
import cv2
from PIL import Image
from scipy.optimize import minimize

D = torch.device("cuda")


def rays(p):
    """The camera of `p`: yaw, pitch, roll, distance, scale, x, y."""
    y, x, r, d, s, tx, ty = p
    cy, sy, cx, sx, cr, sr = np.cos(y), np.sin(y), np.cos(x), np.sin(x), np.cos(r), np.sin(r)
    Y = np.array([[cy, 0, sy], [0, 1, 0], [-sy, 0, cy]])
    X = np.array([[1, 0, 0], [0, cx, -sx], [0, sx, cx]])
    R = np.array([[cr, -sr, 0], [sr, cr, 0], [0, 0, 1]])
    return torch.tensor(R @ X @ Y, device=D, dtype=torch.float32), float(d), float(s), float(tx), float(ty)


def project(P, p, size):
    """`P` with y up and the front at +z, on a picture `size` large: pixels and how far away."""
    R, d, s, tx, ty = rays(p)
    Q = P @ R.T
    z = d - Q[:, 2]
    k = d * s / z
    return torch.stack([(Q[:, 0] * k + tx + 0.5) * size, (0.5 - Q[:, 1] * k - ty) * size], 1), z, R


def splat(P, C, p, size, grow=1):
    xy, z, _ = project(P, p, size)
    i = xy.floor().long()
    ok = (i[:, 0] >= 0) & (i[:, 0] < size) & (i[:, 1] >= 0) & (i[:, 1] < size)
    idx = (i[:, 1] * size + i[:, 0])[ok]
    zz = z[ok]
    depth = torch.full((size * size,), 1e9, device=D).scatter_reduce(0, idx, zz, "amin")
    near = zz <= depth[idx] + 0.012
    acc = torch.zeros(size * size, 4, device=D)
    acc.index_add_(0, idx[near], torch.cat([C[ok][near], torch.ones(int(near.sum()), 1, device=D)], 1))
    w = acc[:, 3:4]
    img = (acc[:, :3] / w.clamp(min=1)).view(size, size, 3).permute(2, 0, 1)[None]
    m = (w > 0).float().view(1, 1, size, size)
    for _ in range(grow):
        ww = TF.avg_pool2d(m, 3, 1, 1)
        f = TF.avg_pool2d(img * m, 3, 1, 1) / ww.clamp(min=1e-6)
        full = (ww > 0.30).float()
        img = torch.where(m > 0, img, f * full)
        m = torch.maximum(m, full)
    return img, m, depth.view(size, size)


def fit(P, C, pic, mask, log):
    best = None

    def targets(size):
        a = TF.interpolate(pic, size=(size, size), mode="area")
        b = TF.interpolate(mask, size=(size, size), mode="area")
        return a, b

    def norm(img, m):
        w = m.sum().clamp(min=1)
        mean = (img * m).sum((2, 3), keepdim=True) / w
        sd = (((img - mean) ** 2 * m).sum((2, 3), keepdim=True) / w).sqrt() + 0.03
        return (img - mean) / sd * m

    k = torch.ones(1, 1, 3, 3, device=D) / 9

    def loss(p, size, a, b, na):
        img, m, _ = splat(P, C, p, size, 2 if size > 200 else 1)
        img = TF.avg_pool2d(img * m, 3, 1, 1) / TF.avg_pool2d(m, 3, 1, 1).clamp(min=1e-4)
        inter = (m * b).sum()
        uni = (torch.maximum(m, b)).sum()
        both = m * b
        c = ((norm(img, m) - na).abs().mean(1, keepdim=True) * both).sum() / both.sum().clamp(min=1)
        return float((1 - inter / uni) * 2.2 + c * 0.55)

    lo, hi = P.min(0).values, P.max(0).values
    size = 128
    a, b = targets(size)
    na = norm(a, b)
    ys, xs = torch.where(b[0, 0] > 0.5)
    top, bot, le, ri = [float(v) / size for v in (ys.min(), ys.max() + 1, xs.min(), xs.max() + 1)]
    sc = (bot - top) / float(hi[1] - lo[1])
    starts = []
    for yaw in np.radians([-24, -12, 0, 12, 24]):
        for pitch in np.radians([-4, 4, 12]):
            for d in (2.2, 4.5):
                p = np.array([yaw, pitch, 0, d, sc, 0, 0])
                xy, _, _ = project(P, p, 1.0)
                mn, mx = xy.min(0).values, xy.max(0).values
                f = (bot - top) / float(mx[1] - mn[1])
                p[4] *= f
                xy, _, _ = project(P, p, 1.0)
                mn, mx = xy.min(0).values, xy.max(0).values
                p[5] += (le + ri) / 2 - float(mn[0] + mx[0]) / 2
                p[6] -= (top + bot) / 2 - float(mn[1] + mx[1]) / 2
                starts.append((loss(p, size, a, b, na), p))
    starts.sort(key=lambda x: x[0])
    unit = np.array([0.10, 0.08, 0.03, 0.8, 0.03, 0.015, 0.015])
    out = []
    for l, p in starts[:5]:
        f = lambda q: loss(p + q * unit, size, a, b, na)
        r = minimize(
            f,
            np.zeros(7),
            method="Nelder-Mead",
            options=dict(maxfev=420, xatol=0.02, fatol=1e-4, initial_simplex=np.vstack([np.zeros(7), np.eye(7)])),
        )
        out.append((r.fun, p + r.x * unit))
    out.sort(key=lambda x: x[0])
    p = out[0][1]
    size = 320
    a, b = targets(size)
    na = norm(a, b)
    unit = unit * 0.25
    r = minimize(
        lambda q: loss(p + q * unit, size, a, b, na),
        np.zeros(7),
        method="Nelder-Mead",
        options=dict(maxfev=500, xatol=0.02, fatol=1e-5, initial_simplex=np.vstack([np.zeros(7), np.eye(7)])),
    )
    p = p + r.x * unit
    log("camera yaw %.1f pitch %.1f roll %.1f distance %.2f scale %.3f loss %.3f -> %.3f" % (*np.degrees(p[:3]), p[3], p[4], starts[0][0], r.fun))
    return p


def run(name, src, seed=None):
    t0 = time.time()
    log = lambda *a: print("PROJECT", name, round(time.time() - t0, 1), *a, flush=True)
    M = np.load(f"bake/{name}.npz")
    G = np.load(f"bake/{name}_mesh.npz")
    cover = M["cover"]
    H = cover.shape[0]
    turn = lambda a: np.stack([a[..., 0], a[..., 2], -a[..., 1]], -1)
    pos = torch.tensor(turn(M["pos"])[cover], device=D)
    gn = torch.tensor(turn(M["geo"])[cover], device=D)
    gn = gn / gn.norm(dim=1, keepdim=True).clamp(min=1e-6)
    lin = M["color"][cover]
    col = torch.tensor(np.clip(lin, 0, 1), device=D)
    pic = Image.open(f"{src}/{name}_cut.png").convert("RGB")
    W = pic.size[0]
    im = np.asarray(pic).astype(np.float32) / 255
    mk = (im.max(2) > 0.012).astype(np.uint8)
    n, lab, st, _ = cv2.connectedComponentsWithStats(mk, connectivity=4)
    keep = np.isin(lab, [i for i in range(1, n) if st[i, 4] > W * W * 0.0006])
    inv = (~keep).astype(np.uint8)
    n, lab, st, _ = cv2.connectedComponentsWithStats(inv, connectivity=4)
    hole = np.isin(lab, [i for i in range(1, n) if st[i, 4] < W * W * 0.002])
    mk = (keep | hole).astype(np.float32)
    ti = torch.tensor(im, device=D).permute(2, 0, 1)[None]
    tm = torch.tensor(mk, device=D)[None, None]
    nm = torch.tensor(turn(M["normal"])[cover], device=D)
    ao = torch.tensor(M["ao"][cover], device=D)
    lumi = (col * torch.tensor([0.3, 0.55, 0.15], device=D)).sum(1)
    valid = torch.tensor(M["colored"][cover], device=D) & (lumi > 0.012)
    lo, hi = pos.min(0).values, pos.max(0).values
    span = float((hi - lo).max())
    mid = (hi + lo) / 2
    g = ((pos - mid) / span * 0.94 + 0.5).clamp(0.001, 0.999)

    def diffuse(v, w, G=112, sig=(0.8, 2.0, 5.0, 14.0)):
        i = (g * G).long()
        idx = (i[:, 0] * G + i[:, 1]) * G + i[:, 2]
        acc = torch.zeros(G**3, v.shape[1] + 1, device=D)
        acc.index_add_(0, idx, torch.cat([v * w[:, None], w[:, None]], 1))
        acc = acc.T.view(1, -1, G, G, G)
        C = acc.shape[1]
        out = None
        at = (g * 2 - 1).flip(1).view(1, 1, 1, -1, 3)
        for s in reversed(sig):
            r = int(np.ceil(s * 3))
            x = torch.arange(-r, r + 1, device=D).float()
            k = torch.exp(-x * x / (2 * s * s))
            k /= k.sum()
            f = acc
            for ax in range(3):
                sh = [1, 1, 1, 1, 1]
                sh[2 + ax] = 2 * r + 1
                pd = [0, 0, 0]
                pd[ax] = r
                f = TF.conv3d(f, k.view(sh).expand(C, 1, *sh[2:]), padding=pd, groups=C)
            q = TF.grid_sample(f, at, align_corners=False)[0, :, 0, 0].T
            m = q[:, -1:]
            here = q[:, :-1] / m.clamp(min=1e-9)
            c = m / (m + 0.02)
            out = here if out is None else out + (here - out) * c
        return out

    fill = diffuse(col, valid.float())
    col = torch.where(valid[:, None], col, fill)
    s = torch.randperm(len(pos), device=D)[:350000]
    p = fit(pos[s], col[s], ti, tm, log)
    l = torch.tensor([-0.35, 0.72, 0.60], device=D)
    l = l / l.norm()
    shade = (0.30 + 0.85 * (nm @ l).clamp(min=0)) * ao.clamp(0.15, 1) ** 0.8
    lit = col * shade[:, None]
    ren, rm, depth = splat(pos, lit, p, W, 3)
    depth = -TF.max_pool2d(-depth[None, None], 5, 1, 2)[0, 0]
    lum = lambda a: (a * torch.tensor([0.3, 0.55, 0.15], device=D).view(1, 3, 1, 1)).sum(1, keepdim=True)

    def eq(a, m, r=22):
        a = np.sqrt(np.maximum(lum(a)[0, 0].cpu().numpy(), 0))
        g = cv2.GaussianBlur(a * m, (0, 0), r) / np.maximum(cv2.GaussianBlur(m, (0, 0), r), 1e-3)
        v = np.sqrt(np.maximum(cv2.GaussianBlur((a - g) ** 2 * m, (0, 0), r) / np.maximum(cv2.GaussianBlur(m, (0, 0), r), 1e-3), 1e-5))
        return np.clip((((a - g) / (v + 0.02) * 0.17 + 0.62) * m) * 255, 0, 255).astype(np.uint8)

    rmn = rm[0, 0].cpu().numpy()
    A = eq(ren, rmn)
    flow = np.zeros((W, W, 2), np.float32)
    yy, xx = np.mgrid[0:W, 0:W].astype(np.float32)
    a3 = im
    n_, idx = cv2.distanceTransformWithLabels(
        (1 - (cv2.erode(mk, np.ones((5, 5))) > 0)).astype(np.uint8), cv2.DIST_L2, 5, labelType=cv2.DIST_LABEL_PIXEL
    )
    core = cv2.erode(mk, np.ones((5, 5))) > 0
    lut = np.zeros((idx.max() + 1, 3), np.float32)
    lut[idx[core]] = im[core]
    wide = lut[idx]
    for step, (most, r) in enumerate(((60, 34), (60, 22), (70, 14), (70, 9))):
        wm = cv2.remap(mk, xx + flow[..., 0], yy + flow[..., 1], cv2.INTER_LINEAR)
        wi = np.stack([cv2.remap(im[..., c], xx + flow[..., 0], yy + flow[..., 1], cv2.INTER_LINEAR) for c in range(3)], 2)
        B = eq(torch.tensor(wi, device=D).permute(2, 0, 1)[None], (wm > 0.5).astype(np.float32), r)
        A = eq(ren, rmn, r)
        dis = cv2.DISOpticalFlow_create(cv2.DISOPTICAL_FLOW_PRESET_MEDIUM)
        dis.setFinestScale(1 if step > 1 else 2)
        dis.setVariationalRefinementAlpha(30.0)
        dis.setVariationalRefinementIterations(10)
        d = dis.calc(A, B, None)
        both = ((rmn > 0) | (wm > 0.5)).astype(np.float32)
        sg = (14, 10, 7, 5)[step]
        w = cv2.GaussianBlur(both, (0, 0), sg)
        d = cv2.GaussianBlur(d * both[..., None], (0, 0), sg) / np.maximum(w, 1e-2)[..., None]
        flow = np.stack([cv2.remap(flow[..., c], xx + d[..., 0], yy + d[..., 1], cv2.INTER_LINEAR) for c in range(2)], 2) + d
        mag = np.linalg.norm(flow, axis=2)
        flow *= np.minimum(1, most / np.maximum(mag, 1e-3))[..., None]
    wm = cv2.remap(mk, xx + flow[..., 0], yy + flow[..., 1], cv2.INTER_LINEAR) > 0.5
    b0 = (rmn > 0) & (mk > 0)
    mag = np.linalg.norm(flow, axis=2)
    log(
        "bend median %.1f p95 %.1f px, overlap %.3f -> %.3f"
        % (np.median(mag[b0]), np.percentile(mag[b0], 95), b0.sum() / ((rmn > 0) | (mk > 0)).sum(), ((rmn > 0) & wm).sum() / ((rmn > 0) | wm).sum())
    )
    xy, z, R = project(pos, p, W)
    eye = torch.tensor([0, 0, 1.0], device=D) * p[3]
    Q = pos @ R.T
    vd = eye - Q
    vd = vd / vd.norm(dim=1, keepdim=True)
    face = ((gn @ R.T) * vd).sum(1)

    def look(img, q, mode="bilinear"):
        g = (q / W * 2 - 1).view(1, 1, -1, 2)
        return TF.grid_sample(img, g, mode=mode, align_corners=False, padding_mode="border")[0, :, 0].T

    fl = torch.tensor(flow, device=D).permute(2, 0, 1)[None]
    q = xy + look(fl, xy)
    far = cv2.distanceTransform((~core).astype(np.uint8), cv2.DIST_L2, 5)
    off = look(torch.tensor(far, device=D)[None, None], q)[:, 0]
    dn = look(depth[None, None].clamp(max=99), xy, "nearest")[:, 0]
    vis = ((dn + 0.016 - z) / 0.010).clamp(0, 1)
    ss = lambda x, a, b: ((x - a) / (b - a)).clamp(0, 1) ** 2 * (3 - 2 * ((x - a) / (b - a)).clamp(0, 1))
    w = ss(face, 0.10, 0.38) * vis * (1 - ss(off, 8.0, 16.0))
    got = look(torch.tensor(wide, device=D).permute(2, 0, 1)[None], q)
    L = lambda c: (c * torch.tensor([0.3, 0.55, 0.15], device=D)).sum(1)
    use = (w > 0.8) & (got.max(1).values < 0.85)
    la, lb = L(col[use]), L(got[use])
    pick = torch.randperm(len(la), device=D)[:400000]
    qs = torch.linspace(0.02, 0.98, 25, device=D)
    qa = torch.quantile(la[pick], qs) + torch.arange(25, device=D) * 1e-5
    qb = torch.quantile(lb[pick], qs)
    lb0 = L(col)
    i = torch.searchsorted(qa, lb0.contiguous()).clamp(1, 24)
    t = ((lb0 - qa[i - 1]) / (qa[i] - qa[i - 1])).clamp(-0.5, 1.6)
    new = (qb[i - 1] + (qb[i] - qb[i - 1]) * t).clamp(0.004, 1)
    base = (col * (new / lb0.clamp(min=0.004)).clamp(0.2, 8)[:, None]).clamp(0, 1)
    sat = lambda c: float(((c.max(1).values - c.min(1).values) / c.max(1).values.clamp(min=0.02)).mean())
    ks = min(1.2, max(0.3, sat(got[use]) / max(sat(base[use]), 1e-3)))
    base = (L(base)[:, None] + (base - L(base)[:, None]) * ks).clamp(0, 1)
    lr = torch.log((got + 0.03) / (base + 0.03)).clamp(-1.2, 1.2)
    dl = diffuse(lr, ss(w, 0.5, 0.95), sig=(3.0, 6.0, 16.0))
    base = ((base + 0.03) * torch.exp(dl * 0.85) - 0.03).clamp(0, 1)
    out = base + (got - base) * w[:, None]
    full = np.zeros((H, H, 3), np.float32)
    full[cover] = out.cpu().numpy()
    wt = np.zeros((H, H), np.float32)
    wt[cover] = w.cpu().numpy()
    np.savez(f"bake/{name}_paint.npz", color=full, weight=wt, camera=p)
    log("painted share", round(float(w.mean()), 3), "saturation", round(ks, 2))
    f = lambda t: Image.fromarray((np.clip(t, 0, 1) * 255).astype(np.uint8))
    o, om, _ = splat(pos, out, p, W, 3)
    hw = torch.tensor(np.stack([cv2.remap(im[..., c], xx + flow[..., 0], yy + flow[..., 1], cv2.INTER_LINEAR) for c in range(3)], 2))
    sh = Image.new("RGB", (W * 4, W))
    [
        sh.paste(x, (i * W, 0))
        for i, x in enumerate((f(im), f(ren[0].permute(1, 2, 0).cpu().numpy() * 1.6), f(hw.numpy()), f(o[0].permute(1, 2, 0).cpu().numpy())))
    ]
    sh.resize((W * 4 // 2, W // 2)).save(f"looks/{name}_fit.jpg", quality=88)


if __name__ == "__main__":
    for n in sys.argv[2:]:
        run(n, sys.argv[1])
