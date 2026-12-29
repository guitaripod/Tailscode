"""Which way every bit of the cub faces: Metric3D v2 (BSD-2), told by what is round it, a frame at a time."""
import sys, torch, cv2, numpy as np
sys.path.insert(0, "metric3d")
_net = None
SIDE = (616, 1064)
MEAN = torch.tensor([123.675, 116.28, 103.53]).view(1, 3, 1, 1).cuda(); STD = torch.tensor([58.395, 57.12, 57.375]).view(1, 3, 1, 1).cuda()

def net():
    global _net
    if _net is None:
        from hubconf import metric3d_vit_large
        m = metric3d_vit_large(pretrain=False)
        m.load_state_dict(torch.load("weights/metric3d_l.pth", weights_only=True, map_location="cpu")["model_state_dict"], strict=False)
        _net = m.cuda().eval()
        import gc; gc.collect()
    return _net

@torch.inference_mode()
def normals(images):
    """BGR uint8 pictures of one size in; for each three floats a pixel out: right, down, toward the eye."""
    out = []
    for im in images:
        x = torch.from_numpy(im[..., ::-1].copy()).cuda().permute(2, 0, 1)[None].float()
        h, w = x.shape[-2:]; k = min(SIDE[0] / h, SIDE[1] / w); hh, ww = round(h * k), round(w * k)
        x = (torch.nn.functional.interpolate(x, (hh, ww), mode="bilinear", antialias=True) - MEAN) / STD
        t, l = (SIDE[0] - hh) // 2, (SIDE[1] - ww) // 2
        x = torch.nn.functional.pad(x, (l, SIDE[1] - ww - l, t, SIDE[0] - hh - t))
        with torch.autocast("cuda", dtype=torch.bfloat16):
            _, _, d = net().inference({"input": x})
        n = d["prediction_normal"][:, :3, t:t + hh, l:l + ww].float()
        n = torch.nn.functional.normalize(torch.nn.functional.interpolate(n, (h, w), mode="bilinear"), dim=1)[0].permute(1, 2, 0).cpu().numpy()
        out.append(n * np.array([1, 1, -1], np.float32))
    return out
