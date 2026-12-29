"""The gallop filmed again out of the film that moves right and is soft: slowed down along its own movement, half drowned in
noise and made out once more, held to the painted poses where they are. `python refilm.py .909 1` writes clips/run_<n>."""
import sys, pathlib, subprocess, cv2, numpy as np, torch, torch.nn.functional as F
import comfy, film
from shoot import CUB, STILL

S, PER, COUNT, AT = 1.25, 16 / 3, 105, 18
WORDS = CUB + STILL + "The camera moves along beside the cub, which stays in the middle of the picture. Sharp slow motion of a full gallop with every leg moving smoothly all the time: the front paws land, the back arches as the back legs swing forward under the belly, the back paws land, the front legs fold up and reach out, the body stretches out flat in the air, and the front paws land again."

def slow():
    from torchvision.models.optical_flow import raft_large, Raft_Large_Weights
    argv, sys.argv = sys.argv, sys.argv[:1]
    from stride import fit; sys.argv = argv
    net = raft_large(weights=Raft_Large_Weights.C_T_SKHT_V2).eval(); W, H = 1280, 832; pics = []
    for i in range(AT, AT + 22):
        m = np.float32([[S, 0, 640 - np.polyval(fit, i) * S], [0, S, 742 - 628 * S]])
        im = cv2.warpAffine(cv2.imread(f"clips/gallop_1/{i:04d}.png"), m, (W, H), flags=cv2.INTER_CUBIC, borderMode=cv2.BORDER_REPLICATE); pics.append(torch.from_numpy(im[..., ::-1].copy()).permute(2, 0, 1)[None].float() / 255)
    grid = torch.stack(torch.meshgrid(torch.arange(H), torch.arange(W), indexing="ij")[::-1]).float()
    def warp(p, f): g = grid + f; return F.grid_sample(p, torch.stack([(g[:, 0] + .5) / W * 2 - 1, (g[:, 1] + .5) / H * 2 - 1], -1), mode="bilinear", padding_mode="border", align_corners=False)
    to = pathlib.Path("clips/slow"); to.mkdir(exist_ok=True)
    with torch.no_grad():
        half = [F.interpolate(p, scale_factor=.5, mode="area") * 2 - 1 for p in pics]
        go = lambda a, b: F.interpolate(net(a, b)[-1], scale_factor=2, mode="bilinear") * 2
        flows = [(go(a, b), go(b, a)) for a, b in zip(half, half[1:])]
        for n in range(COUNT):
            at = n / PER; i = min(int(at), 20); t = at - i; ab, ba = flows[i]
            p = warp(pics[i], ba * t) * (1 - t) + warp(pics[i + 1], ab * (1 - t)) * t
            cv2.imwrite(str(to / f"{n:04d}.png"), (p[0].permute(1, 2, 0).cpu().numpy()[..., ::-1] * 255).clip(0, 255).astype(np.uint8))
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-framerate", "50", "-i", "clips/slow/%04d.png", "-c:v", "libx264", "-crf", "3", "-pix_fmt", "yuv444p", "pics/slow.mp4"], check=True)

def again(start, seed, strength, name):
    graph, orig = {}, comfy.queue; comfy.queue = lambda g: graph.update(g) or "x"
    guides = [(f"pics/p{i}_50.png", at, strength) for i, at in ((18, 0), (21, 16), (24, 32), (27, 48), (30, 64), (34, 85))] if strength else []
    film.film(WORDS, guides, COUNT, 50, seed, 1280, 832, name=name); comfy.queue = orig
    graph["lv"] = {"class_type": "LoadVideo", "inputs": {"file": comfy.upload("pics/slow.mp4")}}
    graph["gv"] = {"class_type": "GetVideoComponents", "inputs": {"video": ["lv", 0]}}
    graph["e"] = {"class_type": "VAEEncodeTiled", "inputs": {"pixels": ["gv", 0], "vae": ["v", 0], "tile_size": 768, "overlap": 96, "temporal_size": 64, "temporal_overlap": 16}}
    ladder = [float(s) for s in film.DISTILLED.split(",")]; ladder = [start] + [s for s in ladder if s < start - .01]
    graph["s"]["inputs"]["sigmas"] = ", ".join(map(str, ladder))
    return film.fetch(comfy.queue(graph), name, seed)

if __name__ == "__main__":
    if not pathlib.Path("pics/slow.mp4").exists(): slow(); torch.cuda.empty_cache()
    for a in sys.argv[1:]:
        start, seed, strength = map(float, a.split(":")); name = f"re{int(start*1000)}g{int(strength*100)}"
        d = again(start, int(seed), strength, name); film.sheet(d, f"out/{name}_{int(seed)}.jpg", 18, "6x", 420); print(name, flush=True)
