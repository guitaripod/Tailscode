"""Cuts the cub out of its pictures, hair by hair: BiRefNet at 2048, a few frames at once, alpha as 8 bit PNGs."""
import sys, pathlib, torch, cv2, numpy as np
from concurrent.futures import ThreadPoolExecutor
sys.path.insert(0, ".")
from biref.birefnet import BiRefNet
from biref.BiRefNet_config import BiRefNetConfig
from safetensors.torch import load_file

_net = None
def net():
    global _net
    if _net is None:
        torch.set_float32_matmul_precision("high")
        m = BiRefNet(bb_pretrained=False, config=BiRefNetConfig(bb_pretrained=False))
        m.load_state_dict(load_file("biref/model.safetensors"))
        _net = m.eval().half().cuda()
    return _net

MEAN = torch.tensor([0.485, 0.456, 0.406]).view(1, 3, 1, 1).cuda().half(); STD = torch.tensor([0.229, 0.224, 0.225]).view(1, 3, 1, 1).cuda().half()

@torch.inference_mode()
def alphas(images, side=2048, batch=2):
    """`images` are BGR arrays of one size."""
    out = []
    for i in range(0, len(images), batch):
        x = torch.from_numpy(np.stack(images[i:i + batch])[..., ::-1].copy()).cuda().permute(0, 3, 1, 2).half() / 255
        h, w = x.shape[-2:]
        k = side / max(h, w); hh, ww = round(h * k / 32) * 32, round(w * k / 32) * 32
        y = torch.nn.functional.interpolate(x, (hh, ww), mode="bicubic", align_corners=False)
        p = net()((y.clamp(0, 1) - MEAN) / STD)[-1].sigmoid()
        p = torch.nn.functional.interpolate(p.float(), (h, w), mode="area")
        out += list((p[:, 0].clamp(0, 1) * 255).round().byte().cpu().numpy())
    return out

if __name__ == "__main__":
    for folder in map(pathlib.Path, sys.argv[1:]):
        files = sorted(folder.glob("*.png")) if folder.is_dir() else [folder]
        with ThreadPoolExecutor(8) as pool:
            images = list(pool.map(lambda f: cv2.imread(str(f)), files))
            to = pathlib.Path("mattes") / (folder.name if folder.is_dir() else ".")
            to.mkdir(parents=True, exist_ok=True)
            list(pool.map(lambda p: cv2.imwrite(str(to / p[0].name), p[1]), zip(files, alphas(images))))
        print(to, len(files), flush=True)
