"""The walk filmed again from its first round, which is sharp, slowed to twice as long and ending on the picture it began
with, so that it goes round. `python rewalk.py .909 1 .7` writes clips/rewalk_<seed>."""
import sys, pathlib, subprocess, cv2, numpy as np, torch, torch.nn.functional as F
import comfy, film
from shoot import CUB, STILL
S, PER, LAST, HOLD = 1.25, 2, 56, (0, 14, 28, 40)
COUNT = LAST * PER + 1; W, H = 1280, 832
WORDS = CUB + STILL + "The camera moves along beside the cub, which stays in the middle of the picture. Sharp slow motion of a stalking walk with every leg moving smoothly all the time, the head low and still, the shoulders rolling, one paw after another set down on the ground."

def middle(p):
    s = cv2.cvtColor(p, cv2.COLOR_BGR2HSV)[..., 1].astype(float); m = np.clip(s - 60, 0, 60); m[:200] = 0
    return (m.sum(0) * np.arange(p.shape[1])).sum() / m.sum()

def slow():
    from torchvision.models.optical_flow import raft_large, Raft_Large_Weights
    net = raft_large(weights=Raft_Large_Weights.C_T_SKHT_V2).eval(); raw = [cv2.imread(f"clips/walk_1/{i:04d}.png") for i in range(LAST + 1)]
    at = np.arange(LAST + 1); fit = np.polyfit(at, [middle(p) for p in raw], 3); base = np.polyval(fit, at); print("goes", (base[-1] - base[0]) / 372, "heights")
    pics = []
    for i, im in enumerate(raw):
        m = np.float32([[S, 0, 640 - base[i] * S], [0, S, 742 - 628 * S]])
        p = cv2.warpAffine(im, m, (W, H), flags=cv2.INTER_CUBIC, borderMode=cv2.BORDER_REPLICATE)
        if i in HOLD: cv2.imwrite(f"pics/walk_{i}.png", p)
        pics.append(torch.from_numpy(p[..., ::-1].copy()).permute(2, 0, 1)[None].float() / 255)
    grid = torch.stack(torch.meshgrid(torch.arange(H), torch.arange(W), indexing="ij")[::-1]).float(); to = pathlib.Path("clips/slowwalk"); to.mkdir(exist_ok=True)
    def warp(p, f): g = grid + f; return F.grid_sample(p, torch.stack([(g[:, 0] + .5) / W * 2 - 1, (g[:, 1] + .5) / H * 2 - 1], -1), mode="bilinear", padding_mode="border", align_corners=False)
    half = [F.interpolate(p, scale_factor=.5, mode="area") * 2 - 1 for p in pics]
    with torch.no_grad():
        go = lambda a, b: F.interpolate(net(a, b)[-1], scale_factor=2, mode="bilinear") * 2
        for i in range(LAST):
            out = [pics[i]]; ab, ba = go(half[i], half[i + 1]), go(half[i + 1], half[i]); out.append((warp(pics[i], ba * .5) + warp(pics[i + 1], ab * .5)) / 2)
            for n, p in enumerate(out + ([pics[-1]] if i == LAST - 1 else [])): cv2.imwrite(str(to / f"{i * 2 + n:04d}.png"), (p[0].permute(1, 2, 0).numpy()[..., ::-1] * 255).clip(0, 255).astype(np.uint8))
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-framerate", "50", "-i", "clips/slowwalk/%04d.png", "-c:v", "libx264", "-crf", "3", "-pix_fmt", "yuv444p", "pics/slowwalk.mp4"], check=True)

if __name__ == "__main__":
    if not pathlib.Path("pics/slowwalk.mp4").exists(): slow()
    if len(sys.argv) < 2: sys.exit()
    start, seed, strength = float(sys.argv[1]), int(sys.argv[2]), float(sys.argv[3])
    graph, orig = {}, comfy.queue; comfy.queue = lambda g: graph.update(g) or "x"
    film.film(WORDS, [(f"pics/walk_{i}.png", i * PER // 8 * 8, strength) for i in HOLD] + [("pics/walk_0.png", COUNT - 1, 1.0)], COUNT, 50, seed, W, H, name="rewalk"); comfy.queue = orig
    graph["lv"] = {"class_type": "LoadVideo", "inputs": {"file": comfy.upload("pics/slowwalk.mp4")}}
    graph["gv"] = {"class_type": "GetVideoComponents", "inputs": {"video": ["lv", 0]}}
    graph["e"] = {"class_type": "VAEEncodeTiled", "inputs": {"pixels": ["gv", 0], "vae": ["v", 0], "tile_size": 768, "overlap": 96, "temporal_size": 64, "temporal_overlap": 16}}
    ladder = [float(s) for s in film.DISTILLED.split(",")]; graph["s"]["inputs"]["sigmas"] = ", ".join(map(str, [start] + [s for s in ladder if s < start - .01]))
    film.sheet(film.fetch(comfy.queue(graph), "rewalk", seed), f"out/rewalk_{seed}.jpg", 18, "6x", 420); print("rewalk", seed, flush=True)
