"""Turns the pictures `bake.py` left into the reels the hunt plays: keeps only as many as the movement between them
asks for, finds how every bit goes from each to the next, and writes both. What is left out is made again from what is
kept and measured against what was filmed. `python pack.py leap` reads frames/<name>.npz and writes reels/<name>.reel."""
import sys, struct, pathlib, json, cv2, numpy as np, torch
import torch.nn.functional as F
from torchvision.models.optical_flow import raft_large, Raft_Large_Weights

W, H, FPS, GRAIN = 640, 400, 50.0, 250.0
"""When each frame of a film is, in seconds: what it is held up for in the filming goes by in a moment."""
CLOCK = {
    "swat": [(10, 0), (20, 0.22), (25, 0.30), (40, 0.40), (52, 0.62), (62, 0.82)], "hurt": [(14, 0), (22, 0.16), (30, 0.30), (54, 0.55), (63, 0.80), (70, 0.92)],
    "roar": [(6, 0), (22, 0.30), (30, 0.40), (52, 0.85), (72, 1.15), (80, 1.30)], "turn": [(4, 0), (12, 0.12), (36, 0.52), (46, 0.66)],
    "ready": [(0, 0), (120, 2.7)], "down": [(0, 0), (104, 2.7)], "doze": [(0, 0), (120, 3.4)], "wake": [(20, 0), (100, 1.7)], "stalk": [(0, 0), (96, 1.15)], "gallop": [(0, 0), (107, 0.40)],
}
ROUND = ("ready", "doze", "stalk", "gallop")
CROUCH, SETTLE = 0.62, 0.86
LIMIT, FAR = 14.0, 14
"""No two pictures are closer than this in seconds: nobody is shown many more than sixty of them in one. The gallop is
close to twice as many, for its legs go too far in a sixtieth to be made out of the two on either side."""
CLOSE = {"gallop": 0.006}
dev = "cuda" if torch.cuda.is_available() else "cpu"
grid = torch.stack(torch.meshgrid(torch.arange(H), torch.arange(W), indexing="ij")[::-1]).float().to(dev)
net = None

def warp(p, f):
    g = grid + f; g = torch.stack([(g[:, 0] + 0.5) / W * 2 - 1, (g[:, 1] + 0.5) / H * 2 - 1], -1)
    return F.grid_sample(p, g, mode="bilinear", padding_mode="border", align_corners=False)

@torch.no_grad()
def raft(a, b):
    global net
    if net is None: net = raft_large(weights=Raft_Large_Weights.C_T_SKHT_V2).to(dev).eval()
    def side(p): return (p[:, :3] * p[:, 3:] + 0.5 * (1 - p[:, 3:])) * 2 - 1
    return torch.cat([net(side(a[i:i + 4]), side(b[i:i + 4]), num_flow_updates=10)[-1] for i in range(0, len(a), 4)])

def blur(p, r):
    k = torch.exp(-0.5 * (torch.arange(-3 * r, 3 * r + 1, device=p.device) / r) ** 2); k = k / k.sum(); c = p.shape[1]
    p = F.conv2d(F.pad(p, (3 * r, 3 * r, 0, 0), mode="replicate"), k[None, None, None].expand(c, 1, 1, -1), groups=c)
    return F.conv2d(F.pad(p, (0, 0, 3 * r, 3 * r), mode="replicate"), k[None, None, :, None].expand(c, 1, -1, 1), groups=c)

def scatter(flow, weight, to):
    """Every bit's movement laid down where `to` says it is half way, over whatever it is surer of than."""
    out, total = torch.zeros(1, 2, H * W, device=flow.device), torch.zeros(1, 1, H * W, device=flow.device)
    at = grid[None] + to; low = at.floor(); part = at - low; low = low.long()
    for dy in (0, 1):
        for dx in (0, 1):
            x, y = low[:, 0] + dx, low[:, 1] + dy; inside = (x >= 0) & (x < W) & (y >= 0) & (y < H)
            w = (part[:, 0] if dx else 1 - part[:, 0]) * (part[:, 1] if dy else 1 - part[:, 1]) * weight[:, 0] * inside
            i = (y.clamp(0, H - 1) * W + x.clamp(0, W - 1)).flatten()
            out.index_add_(2, i, (flow * w[:, None]).flatten(2)); total.index_add_(2, i, w.flatten()[None, None])
    return out.view(1, 2, H, W), total.view(1, 1, H, W)

@torch.no_grad()
def between(a, b):
    """The movement from a to b as it is half way, told only by what is the cub's own, and carried on past its edges so that
    nothing of what has gone by then is left standing."""
    there, back = raft(a, b), raft(b, a)
    def sure(p, q, f, g):
        off = (show(p) - warp(show(q), f)).abs().mean(1, keepdim=True); turn = (f + warp(g, f)).norm(dim=1, keepdim=True)
        return ((p[:, 3:] > 0.5) & (warp(q[:, 3:], f) > 0.3)) * torch.exp(-off * 22 - turn * 0.6) + (p[:, 3:] > 0.5) * 1e-4
    u, wu = scatter(there, sure(a, b, there, back), 0.5 * there); v, wv = scatter(-back, sure(b, a, back, there), 0.5 * back)
    f, w = u + v, wu + wv; solid = (w > 0.15).float(); f = f / w.clamp_min(1e-6) * solid
    out, known = blur(f, 1), blur(solid, 1); out = out / known.clamp_min(1e-4); done = (known > 0.35).float(); out = out * done
    for r in (2, 4, 9, 20, 48):
        g, gw = blur(f, r), blur(solid, r); take = (1 - done) * (gw > 0.02).float()
        out = out + g / gw.clamp_min(1e-4) * take; done = torch.maximum(done, take)
    return F.interpolate(out, (H // 4, W // 4), mode="area")

def show(p): return p[:, :3] * p[:, 3:] + torch.tensor([0.30, 0.36, 0.34], device=p.device)[None, :, None, None] * (1 - p[:, 3:])

def tween(a, b, small, t):
    f = F.interpolate(small, (H, W), mode="bilinear", align_corners=False)
    p, q = warp(torch.cat([a[:, :3] * a[:, 3:], a[:, 3:]], 1), -t * f), warp(torch.cat([b[:, :3] * b[:, 3:], b[:, 3:]], 1), (1 - t) * f)
    m = p * (1 - t) + q * t
    return torch.cat([m[:, :3] / m[:, 3:].clamp_min(1e-3), m[:, 3:]], 1)

def off(a, b):
    """The worst of any patch of the picture, in steps of 255, wherever it is best held against the other: a picture that
    is only a pixel further along is no worse for it."""
    a, b, worst = show(a), show(b), None
    for y in (0, -1, 1, -2, 2):
        for x in (0, -1, 1, -2, 2):
            d = F.avg_pool2d((torch.roll(a, (y, x), (2, 3)) - b).abs().mean(1, keepdim=True) * 255, 24, 12)
            worst = d if worst is None else torch.minimum(worst, d)
    return worst.amax((1, 2, 3))

def clock(name, at, leaves, lands):
    if name != "leap": return np.interp(at, *np.array(CLOCK[name], float).T)
    air = 0.42; n = np.arange(len(at), dtype=float); count = len(n)
    return np.where(n <= leaves, n / leaves * CROUCH, np.where(n <= lands, CROUCH + (n - leaves) / (lands - leaves) * air, CROUCH + air + (n - lands) / (count - 1 - lands) * SETTLE))

@torch.no_grad()
def loop(name, p):
    """The first and the last of the frames that go round: for a film that is all one round its own ends, and else the two
    that are the most alike a round apart, with what comes after either as alike."""
    n = len(p)
    if name in ("ready", "doze", "stalk"): return 0, n - 1
    small = F.avg_pool2d(show(p), 4); least = int(n * (0.80 if name == "gallop" else 0.34)); best = None
    for a in range(0, 1 if name == "gallop" else n - least - 2):
        for b in range(a + least, n - (0 if name == "gallop" else 1)):
            d = float((small[a] - small[b]).abs().mean()) + (float((small[a + 1] - small[b + 1]).abs().mean()) if b + 1 < n else 0)
            if best is None or d < best[0]: best = (d, a, b)
    print(name, "goes round from", best[1], "to", best[2], "off by", round(best[0] * 255, 2)); return best[1], best[2]

def pack(name, limit=LIMIT):
    z = np.load(f"frames/{name}.npz"); rgba, way, x, lift = z["rgba"], z["way"], z["x"], z["lift"]; leaves, lands = int(z["leaves"]), int(z["lands"])
    time = clock(name, z["at"], leaves, lands); p = torch.from_numpy(rgba).to(dev).permute(0, 3, 1, 2).float() / 255
    if name in ROUND:
        a, b = loop(name, p); order = [*range(a, b), a]; time = time[a:b + 1] - time[a]; x = x[a:b + 1] - x[a]; rgba, way, lift, p = rgba[order], way[order], lift[order], p[order]
    count = len(rgba)
    must = {0, count - 1} | ({leaves, lands} if lands > leaves else set())
    keys, flows, worst, k = [0], [], [], 0
    while k < count - 1:
        stop = min([m for m in must if m > k] + [k + FAR]); g = stop - k; best = None; least = next((n for n in range(1, g + 1) if time[k + n] - time[k] >= CLOSE.get(name, 0.0145)), g)
        while True:
            small = between(p[k:k + 1], p[k + g:k + g + 1])
            mids = sorted({k + max(1, round(g * s)) for s in (0.25, 0.5, 0.75)} - {k + g}) if g > 1 else []
            e = max([float(off(tween(p[k:k + 1], p[k + g:k + g + 1], small, (m - k) / g), p[m:m + 1])) for m in mids], default=0.0)
            best = (g, small, e)
            if e <= limit or g <= least: break
            g = max(least, min(g - 1, int(g * max(0.5, (limit / e) ** 0.7))))
        g, small, e = best; k += g; keys.append(k); flows.append(small[0].cpu().numpy()); worst.append(e)
    flows.append(np.zeros((2, H // 4, W // 4), np.float32))
    first = show(p[:1]); strays = [(show(p[i:i + 1]) - first).abs().mean().item() * 255 for i in keys]
    n = torch.from_numpy(way.astype(np.float32)).to(dev).permute(0, 3, 1, 2); ways = []
    for i in keys:
        full = F.interpolate(n[i:i + 1], (H, W), mode="bilinear"); total, weight = full.clone(), torch.ones_like(full[:, :1])
        near = [j for j in (i - 4, i - 2, i + 2, i + 4) if 0 <= j < count]
        f = raft(p[[i] * len(near)], p[near]); other = warp(F.interpolate(n[near], (H, W), mode="bilinear"), f); cover = warp(p[near], f)
        same = torch.exp(-((cover[:, :3] - p[i:i + 1, :3]).abs().mean(1, keepdim=True) / 0.08) ** 2) * (cover[:, 3:] > 0.5) * (p[i:i + 1, 3:] > 0.5)
        total += (other * same).sum(0, keepdim=True); weight += same.sum(0, keepdim=True)
        ways.append(F.interpolate(F.normalize(total / weight, dim=1), (H // 2, W // 2), mode="area")[0].cpu().numpy())
    rows, blobs = [], []
    for at, i in enumerate(keys):
        reach = max(1.0, float(np.abs(flows[at]).max())); cover = np.full((H + H // 2 + H // 4, W), 128, np.uint8)
        cover[:H] = rgba[i, :, :, 3]; step = lambda v: np.clip(np.round(128 + 127 * v), 1, 255).astype(np.uint8)
        cover[H:H + H // 2, :W // 2], cover[H:H + H // 2, W // 2:] = step(ways[at][0]), step(ways[at][1])
        cover[H + H // 2:, :W // 4], cover[H + H // 2:, W // 4:W // 2] = step(flows[at][0] / reach), step(flows[at][1] / reach)
        colour = cv2.imencode(".jpg", rgba[i, :, :, :3], [cv2.IMWRITE_JPEG_QUALITY, 78, cv2.IMWRITE_JPEG_OPTIMIZE, 1])[1].tobytes()
        blobs += [colour, cv2.imencode(".jpg", cover, [cv2.IMWRITE_JPEG_QUALITY, 78, cv2.IMWRITE_JPEG_OPTIMIZE, 1])[1].tobytes()]
        air = float(np.clip((time[i] - time[leaves]) / (time[lands] - time[leaves]), 0, 1)) if lands > leaves else 0.0
        rows.append((float(time[i]), float(x[i]), float(lift[i]), air, strays[at], reach))
    where = 32 + 40 * len(keys); out = bytearray(); table = bytearray()
    for at, row in enumerate(rows):
        table += struct.pack("<6f", *row)
        for blob in blobs[at * 2:at * 2 + 2]: table += struct.pack("<2I", where + len(out), len(blob)); out += blob
    head = struct.pack("<4s4H3f", b"TIGR", 1, len(keys), W, H, GRAIN, time[leaves] if lands > leaves else 0, time[lands] if lands > leaves else 0).ljust(32, b"\0")
    pathlib.Path("reels").mkdir(exist_ok=True); pathlib.Path(f"reels/{name}.reel").write_bytes(head + table + out)
    np.savez(f"frames/{name}.keys.npz", keys=keys, flows=np.stack(flows))
    print(f"{name}: {len(keys)} of {count}, {time[-1]:.2f} s, {(len(head) + len(table) + len(out)) / 1e6:.2f} MB, worst patch {max(worst):.1f} mean {np.mean(worst):.1f} of 255, furthest {max(r[5] for r in rows):.0f} px, strays {max(strays):.1f} last {strays[-1]:.2f}", flush=True)

if __name__ == "__main__":
    for name in sys.argv[1:]: pack(name)
