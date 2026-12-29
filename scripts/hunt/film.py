"""LTX-2.5 films the cub: what happens between pictures it is held to, as numbered PNGs."""
import comfy, shutil, pathlib, sys, time

DISTILLED = "1.0, 0.99375, 0.9875, 0.98125, 0.975, 0.909375, 0.725, 0.421875, 0.0"
BAD = "blurry, out of focus, low contrast, washed out colors, noise, grain, flickering, deformed, extra legs, extra tail, extra paws, missing legs, morphing, cartoon, illustration, 3d render, camera movement, zoom, pan, cut, text, watermark"


def film(words, guides, frames, fps, seed, width=1152, height=896, name="clip", sampler="euler_ancestral", dev=False):
    """`guides` are (picture, frame, strength); a picture may also be a folder's run of frames already loaded."""
    g = {
        "u": {"class_type": "UNETLoader", "inputs": {"unet_name": f"ltx-2.5-22b-{'dev' if dev else 'distilled'}-transformer-bf16.safetensors", "weight_dtype": "default"}},
        "v": {"class_type": "VAELoader", "inputs": {"vae_name": "ltx-2.5-video-vae-bf16.safetensors"}},
        "av": {"class_type": "VAELoader", "inputs": {"vae_name": "ltx-2.5-audio-vae-bf16.safetensors"}},
        "c": {"class_type": "CLIPLoader", "inputs": {"clip_name": "gemma4-12b-with-proj-ltx-2.5-bf16.safetensors", "type": "ltxv", "device": "default"}},
        "p": {"class_type": "CLIPTextEncode", "inputs": {"clip": ["c", 0], "text": words}},
        "n": {"class_type": "CLIPTextEncode", "inputs": {"clip": ["c", 0], "text": BAD}},
        "k": {"class_type": "LTXVConditioning", "inputs": {"positive": ["p", 0], "negative": ["n", 0], "frame_rate": float(fps)}},
        "e": {"class_type": "EmptyLTXVLatentVideo", "inputs": {"width": width, "height": height, "length": frames, "batch_size": 1}},
        "ea": {"class_type": "LTXVEmptyLatentAudio", "inputs": {"frames_number": frames, "frame_rate": int(fps), "batch_size": 1, "audio_vae": ["av", 0]}},
    }
    cond, latent = "k", ["e", 0]
    for i, (picture, at, strength) in enumerate(guides):
        g[f"i{i}"] = {"class_type": "LoadImage", "inputs": {"image": comfy.upload(picture)}}
        g[f"r{i}"] = {"class_type": "ImageScale", "inputs": {"image": [f"i{i}", 0], "upscale_method": "lanczos", "width": width, "height": height, "crop": "center"}}
        g[f"q{i}"] = {"class_type": "LTXVPreprocess", "inputs": {"image": [f"r{i}", 0], "img_compression": 10}}
        g[f"g{i}"] = {"class_type": "LTXVAddGuide", "inputs": {"positive": [cond, 0], "negative": [cond, 1], "vae": ["v", 0], "latent": latent, "image": [f"q{i}", 0], "frame_idx": at, "strength": strength}}
        cond, latent = f"g{i}", [f"g{i}", 2]
    g["m"] = {"class_type": "LTXVConcatAVLatent", "inputs": {"video_latent": latent, "audio_latent": ["ea", 0]}}
    if dev:
        g["s"] = {"class_type": "LTXVScheduler", "inputs": {"steps": 24, "max_shift": 2.05, "base_shift": 0.95, "stretch": True, "terminal": 0.1, "latent": ["m", 0]}}
        g["cfg"] = {"class_type": "LTXVDualCFGGuider", "inputs": {"video_cfg": 3.0, "audio_cfg": 3.0, "model": ["u", 0], "positive": [cond, 0], "negative": [cond, 1]}}
    else:
        g["s"] = {"class_type": "ManualSigmas", "inputs": {"sigmas": DISTILLED}}
        g["cfg"] = {"class_type": "LTXVDualCFGGuider", "inputs": {"video_cfg": 1.0, "audio_cfg": 1.0, "model": ["u", 0], "positive": [cond, 0], "negative": [cond, 1]}}
    g["ks"] = {"class_type": "KSamplerSelect", "inputs": {"sampler_name": sampler}}
    g["no"] = {"class_type": "RandomNoise", "inputs": {"noise_seed": seed}}
    g["x"] = {"class_type": "SamplerCustomAdvanced", "inputs": {"noise": ["no", 0], "guider": ["cfg", 0], "sampler": ["ks", 0], "sigmas": ["s", 0], "latent_image": ["m", 0]}}
    g["sep"] = {"class_type": "LTXVSeparateAVLatent", "inputs": {"av_latent": ["x", 1]}}
    g["cr"] = {"class_type": "LTXVCropGuides", "inputs": {"positive": [cond, 0], "negative": [cond, 1], "latent": ["sep", 0]}}
    g["d"] = {"class_type": "VAEDecodeTiled", "inputs": {"samples": ["cr", 2], "vae": ["v", 0], "tile_size": 768, "overlap": 96, "temporal_size": 64, "temporal_overlap": 16}}
    g["o"] = {"class_type": "SaveImage", "inputs": {"images": ["d", 0], "filename_prefix": f"hunt/film_{name}_{seed}"}}
    return comfy.queue(g)


def fetch(pid, name, seed):
    files = sorted(comfy.wait(pid))
    to = pathlib.Path(f"clips/{name}_{seed}")
    shutil.rmtree(to, ignore_errors=True)
    to.mkdir(parents=True)
    for n, f in enumerate(files):
        shutil.move(f, to / f"{n:04d}.png")
    return to


def sheet(folder, out, count=16, tile="8x", size=320):
    import subprocess
    files = sorted(pathlib.Path(folder).glob("*.png"))
    pick = [files[round(i * (len(files) - 1) / (count - 1))] for i in range(count)]
    subprocess.run(["montage", *map(str, pick), "-tile", tile, "-geometry", f"{size}x+3+3", out], check=True)
