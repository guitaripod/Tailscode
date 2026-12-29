"""The walk's one round with its movement spread evenly over it, and made out once more, so that no leg is hurried and none is
blurred. `python evenwalk.py rewalk_1 36 .909 5 .7` writes clips/even_<seed>."""
import sys, pathlib, subprocess, cv2, numpy as np, torch, torch.nn.functional as F
import comfy, film, rewalk
W, H, COUNT = 1280, 832, 97
take, a, start, seed, strength = sys.argv[1], int(sys.argv[2]), float(sys.argv[3]), int(sys.argv[4]), float(sys.argv[5])
def even():
    from torchvision.models.optical_flow import raft_large, Raft_Large_Weights
    dev = "cuda"; net = raft_large(weights=Raft_Large_Weights.C_T_SKHT_V2).to(dev).eval(); files = sorted(pathlib.Path(f"clips/{take}").glob("*.png"))[a:]
    load = lambda f: torch.from_numpy(cv2.imread(str(f))[..., ::-1].copy()).permute(2, 0, 1)[None].float().to(dev) / 255
    pics = [load(f) for f in files]; half = [F.interpolate(p, scale_factor=.5, mode="area") * 2 - 1 for p in pics]
    grid = torch.stack(torch.meshgrid(torch.arange(H), torch.arange(W), indexing="ij")[::-1]).float().to(dev)
    def warp(p, f): g = grid + f; return F.grid_sample(p, torch.stack([(g[:, 0] + .5) / W * 2 - 1, (g[:, 1] + .5) / H * 2 - 1], -1), mode="bilinear", padding_mode="border", align_corners=False)
    with torch.no_grad():
        go = lambda p, q: F.interpolate(net(p, q)[-1], scale_factor=2, mode="bilinear") * 2
        flows = [(go(p, q), go(q, p)) for p, q in zip(half, half[1:])]
        moved = np.array([float(f.norm(dim=1).flatten().topk(W * H // 60)[0].mean()) for f, _ in flows]); print("moves", moved.round(1).tolist())
        far = np.concatenate([[0], np.cumsum(np.maximum(moved, .6))]); at = np.interp(np.linspace(0, far[-1], COUNT), far, np.arange(len(far)))
        to = pathlib.Path("clips/slowwalk"); [f.unlink() for f in to.glob("*.png")]
        for n, t in enumerate(at):
            i = min(int(t), len(flows) - 1); t = t - i; ab, ba = flows[i]; p = warp(pics[i], ba * t) * (1 - t) + warp(pics[i + 1], ab * (1 - t)) * t
            cv2.imwrite(str(to / f"{n:04d}.png"), (p[0].permute(1, 2, 0).cpu().numpy()[..., ::-1] * 255).clip(0, 255).astype(np.uint8))
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-framerate", "50", "-i", "clips/slowwalk/%04d.png", "-c:v", "libx264", "-crf", "3", "-pix_fmt", "yuv444p", "pics/evenwalk.mp4"], check=True); torch.cuda.empty_cache()
even(); graph, orig = {}, comfy.queue; comfy.queue = lambda g: graph.update(g) or "x"
film.film(rewalk.WORDS, [("pics/walk_0.png", 0, 1.0), ("pics/walk_0.png", COUNT - 1, 1.0)] if strength else [], COUNT, 50, seed, W, H, name="even"); comfy.queue = orig
graph["lv"] = {"class_type": "LoadVideo", "inputs": {"file": comfy.upload("pics/evenwalk.mp4")}}
graph["gv"] = {"class_type": "GetVideoComponents", "inputs": {"video": ["lv", 0]}}
graph["e"] = {"class_type": "VAEEncodeTiled", "inputs": {"pixels": ["gv", 0], "vae": ["v", 0], "tile_size": 768, "overlap": 96, "temporal_size": 64, "temporal_overlap": 16}}
ladder = [float(s) for s in film.DISTILLED.split(",")]; graph["s"]["inputs"]["sigmas"] = ", ".join(map(str, [start] + [s for s in ladder if s < start - .01]))
film.sheet(film.fetch(comfy.queue(graph), "even", seed), f"out/even_{seed}.jpg", 18, "6x", 420); print("even", seed, flush=True)
