"""Turns a film of the tiger into pictures all on one canvas: cut out hair by hair, its colours carried on past its edges, its
way through the film taken out of it and written down beside it, with the way its fur faces and where every bit of it
goes next. `python bake.py leap` reads clips/<take> and writes frames/<name>.npz."""
import sys, pathlib, cv2, numpy as np
from concurrent.futures import ProcessPoolExecutor, ThreadPoolExecutor

W, H, AX, AY = 640, 400, 320, 384
GRAIN = 250.0
CLOSE, FAR = dict(high=465.0, line=742.0), dict(high=372.0, line=628.0)

def smooth(v, s):
    r = int(4 * s + 1); k = np.exp(-0.5 * (np.arange(-r, r + 1) / s) ** 2); k /= k.sum()
    return np.convolve(np.pad(v, r, mode="edge"), k, "valid")

def ease(v): v = np.clip(v, 0, 1); return v * v * (3 - 2 * v)

def middles(mattes): return np.array([(np.arange(m.shape[1]) * m.sum(0, dtype=np.float64)).sum() / m.sum(dtype=np.float64) for m in mattes])

def flight(mattes, view, cx):
    """How high the tiger is over the ground in every frame, and when it leaves it and is back: by the lowest of it, which is
    a paw while it stands. It is only gone once the paws it pushes off with are."""
    low = np.array([np.nonzero((m > 128).sum(1) > 4)[0].max() for m in mattes], float)
    lift = np.clip(np.median(low[:9]) - low, 0, None)
    up = np.nonzero(lift > 9)[0]; a, b = int(up.min()) - 1, int(up.max()) + 1
    n = np.arange(len(mattes)); lift = np.where((n > a) & (n < b), lift, 0); lift = smooth(lift, 1.5); lift[:a] = 0; lift[b + 1:] = 0
    high = np.nonzero(lift > 0.045 * view["high"])[0]
    return lift, int(high.min()), int(high.max())

def lay(args):
    from pymatting import estimate_foreground_ml
    image, matte, x, lift, view, way, tone = args
    f, a = image.astype(np.float64) / 255, np.clip((matte.astype(np.float64) / 255 - 0.03) / 0.94, 0, 1)
    k = GRAIN / view["high"]; s = 3; f = np.clip(f * tone, 0, 1)
    m = np.array([[k, 0, AX - x * k], [0, k, AY - (view["line"] - lift) * k]]) * s + np.array([[0, 0, (s - 1) / 2]] * 2)
    pre = max(1.0, 1 / (k * s) / 2)
    def put(p): return cv2.resize(cv2.warpAffine(cv2.GaussianBlur(p, (0, 0), 0.5 * pre) if pre > 1.2 else p, m, (W * s, H * s), flags=cv2.INTER_CUBIC), (W, H), interpolation=cv2.INTER_AREA)
    fg = estimate_foreground_ml(f, a)
    A = np.clip(put(a), 0, 1); F = put(fg * a[..., None]) / np.maximum(put(a), 1e-3)[..., None]
    known = (A > 0.35).astype(np.float64); C = F * known[..., None]
    fill = np.where(known[..., None] > 0, F, 0); weight = known.copy()
    for r in (2, 4, 8, 16, 32, 64):
        b, bw = cv2.GaussianBlur(C, (0, 0), r), cv2.GaussianBlur(known, (0, 0), r)
        take = (weight < 0.5) & (bw > 0.02); fill[take] = (b / np.maximum(bw, 1e-4)[..., None])[take]; weight[take] = 1
    fill[weight < 0.5] = F[known > 0].mean(0)
    edge = np.clip(A / 0.35, 0, 1)[..., None]
    skin = np.clip(np.where(A[..., None] > 0.02, F * edge + fill * (1 - edge), fill), 0, 1)
    way = cv2.bilateralFilter(way.astype(np.float32), 9, 0.25, 5)
    n = np.dstack([put(way[..., c] * a) for c in range(3)]) / np.maximum(A, 1e-2)[..., None]
    lum = cv2.cvtColor(skin.astype(np.float32), cv2.COLOR_BGR2GRAY); fine = lum - cv2.GaussianBlur(lum, (0, 0), 3)
    n[..., 0] -= cv2.Sobel(fine, cv2.CV_32F, 1, 0) * 0.55; n[..., 1] -= cv2.Sobel(fine, cv2.CV_32F, 0, 1) * 0.55
    inside = cv2.GaussianBlur(A.astype(np.float32), (0, 0), 5); rim = np.clip((0.96 - inside) / 0.46, 0, 1)
    n[..., 0] -= cv2.Sobel(inside, cv2.CV_32F, 1, 0) * 3.5 * rim; n[..., 1] -= cv2.Sobel(inside, cv2.CV_32F, 0, 1) * 3.5 * rim
    n[..., 2] = np.maximum(n[..., 2], 0.05); n /= np.linalg.norm(n, axis=2, keepdims=True)
    n = np.where(A[..., None] > 0.01, n, np.array([0, 0, 1.0]))
    return (np.dstack([skin, A]) * 255).round().astype(np.uint8), cv2.resize(n, (W // 2, H // 2), interpolation=cv2.INTER_AREA).astype(np.float16)

FILMS = {
    "ready": ("guard_1", CLOSE, range(0, 121, 2)), "stalk": ("even_5", CLOSE, range(0, 97)), "gallop": ("re909g80_1", CLOSE, range(0, 105, 2)), "leap": ("leap_1", CLOSE, range(0, 97)),
    "swat": ("swat_1", CLOSE, range(10, 63)), "hurt": ("hurt_1", CLOSE, range(14, 71)), "roar": ("roar_1", CLOSE, range(6, 81, 2)), "turn": ("turn_1", CLOSE, range(4, 47)),
    "down": ("down_1", CLOSE, range(0, 105, 2)), "doze": ("doze_1", CLOSE, range(0, 121, 3)), "wake": ("wake_1", CLOSE, range(20, 101, 2)),
}
"""How many of its heights the tiger goes in a film whose camera went along, and in how many frames."""
STRIDES = {"gallop": (107, 1.95), "stalk": (96, 1.50)}

def tone(image, matte):
    c = image[matte > 220].astype(np.float64); warm = c[c[:, 2] > c[:, 0] * 1.35]; return warm.mean(0)

def bake(name, pool):
    import matte, skin
    take, view, wanted = FILMS[name]
    files = [pathlib.Path(f"clips/{take}/{n:04d}.png") for n in wanted]; count = len(files); to = pathlib.Path(f"mattes/{take}"); to.mkdir(parents=True, exist_ok=True)
    pictures = list(ThreadPoolExecutor(6).map(lambda f: cv2.imread(str(f)), files))
    left = [n for n, f in enumerate(files) if not (to / f.name).exists()]
    for i in range(0, len(left), 4):
        for n, m in zip(left[i:i + 4], matte.alphas([pictures[n] for n in left[i:i + 4]], batch=4)): cv2.imwrite(str(to / files[n].name), m)
    mattes = [cv2.imread(str(to / f.name), 0) for f in files]
    guard = cv2.imread("clips/guard_1/0000.png"), cv2.imread("mattes/guard_1/0000.png", 0)
    x, lift, leaves, lands, warm = np.full(count, 640.0), np.zeros(count), -1, -1, np.ones(3)
    if name == "leap":
        cx = middles(mattes); home = (middles([guard[1]])[0] - 640) * view["high"] / CLOSE["high"]; x = smooth(cx, 2.2); x += cx[0] - home - x[0]
    if name == "leap": lift, leaves, lands = flight(mattes, view, x)
    if name in STRIDES: warm = np.clip(tone(*guard) / tone(pictures[0], mattes[0]), 0.8, 1.25); print("tone", warm.round(3))
    done, waiting = [], []
    for at in range(count):
        waiting.append(pool.submit(lay_cropped, (pictures[at], mattes[at], x[at], lift[at], view, skin.normals([pictures[at]])[0].astype(np.float32), warm))); pictures[at] = None
        if len(waiting) >= 12: done.append(waiting.pop(0).result())
    done += [w.result() for w in waiting]
    goes = np.array(wanted) / STRIDES[name][0] * STRIDES[name][1] if name in STRIDES else (x - x[0]) / view["high"]; pathlib.Path("frames").mkdir(exist_ok=True)
    np.savez(f"frames/{name}.npz", rgba=np.stack([d[0] for d in done]), way=np.stack([d[1] for d in done]), x=goes, lift=lift / view["high"], leaves=leaves, lands=lands, at=np.array(wanted))
    print(name, count, "goes", round(float(goes[-1]), 2), "up", round(float(lift.max()) / view["high"], 2), "air", leaves, lands, flush=True)

def lay_cropped(args):
    """The same with only the part of the picture the cub is in, which is all that is looked at."""
    image, matte, x, lift, view, way, tone = args
    r, c = np.nonzero((matte > 6).any(1))[0], np.nonzero((matte > 6).any(0))[0]
    t, b, l, w = max(0, r.min() - 24), r.max() + 25, max(0, c.min() - 24), c.max() + 25
    return lay((image[t:b, l:w], matte[t:b, l:w], x - l, lift, dict(view, line=view["line"] - t), way[t:b, l:w], tone))

if __name__ == "__main__":
    import multiprocessing
    with ProcessPoolExecutor(6, mp_context=multiprocessing.get_context("spawn")) as pool:
        for name in sys.argv[1:]: bake(name, pool)
