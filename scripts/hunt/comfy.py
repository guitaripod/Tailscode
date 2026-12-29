"""Talks to the machine's one ComfyUI: queues a graph, waits for it and answers with the files it wrote."""
import json, os, time, urllib.request, urllib.error, uuid, pathlib, subprocess

SERVER = os.environ.get("COMFY", "http://127.0.0.1:8188")
OUT = pathlib.Path(os.environ["COMFY_OUT"])


def call(path, payload=None, timeout=600):
    data = json.dumps(payload).encode() if payload is not None else None
    req = urllib.request.Request(SERVER + path, data, {"Content-Type": "application/json"})
    try:
        with urllib.request.urlopen(req, timeout=timeout) as r:
            return json.load(r)
    except urllib.error.HTTPError as e:
        raise SystemExit(e.read().decode()[:3000])


def upload(path):
    subprocess.run(["curl", "-sf", "-X", "POST", SERVER + "/upload/image", "-F", f"image=@{path}", "-F", "overwrite=true"], check=True, stdout=subprocess.DEVNULL)
    return pathlib.Path(path).name


def queue(graph):
    return call("/prompt", {"prompt": graph, "client_id": uuid.uuid4().hex})["prompt_id"]


def wait(pid):
    while True:
        h = call(f"/history/{pid}")
        if pid in h:
            run = h[pid]
            if run["status"]["status_str"] == "error":
                raise SystemExit(json.dumps([m for m in run["status"]["messages"] if m[0] == "execution_error"], indent=1)[:3000])
            files = []
            for node in run["outputs"].values():
                for key in ("images", "video", "videos", "gifs"):
                    for f in node.get(key, []):
                        if isinstance(f, dict) and f.get("type") == "output":
                            files.append(OUT / f["subfolder"] / f["filename"])
            return files
        time.sleep(1)


def klein(prompt, seed, width=1024, height=1024, refs=(), steps=4, name="cub"):
    """FLUX.2 klein 4B: a picture out of words, or out of words and pictures it is to stay true to."""
    g = {
        "70": {"class_type": "UNETLoader", "inputs": {"unet_name": "flux-2-klein-4b.safetensors", "weight_dtype": "default"}},
        "71": {"class_type": "CLIPLoader", "inputs": {"clip_name": "qwen_3_4b.safetensors", "type": "flux2", "device": "default"}},
        "72": {"class_type": "VAELoader", "inputs": {"vae_name": "flux2-vae.safetensors"}},
        "74": {"class_type": "CLIPTextEncode", "inputs": {"clip": ["71", 0], "text": prompt}},
        "82": {"class_type": "ConditioningZeroOut", "inputs": {"conditioning": ["74", 0]}},
        "66": {"class_type": "EmptyFlux2LatentImage", "inputs": {"width": width, "height": height, "batch_size": 1}},
        "62": {"class_type": "Flux2Scheduler", "inputs": {"width": width, "height": height, "steps": steps}},
        "73": {"class_type": "RandomNoise", "inputs": {"noise_seed": seed}},
        "61": {"class_type": "KSamplerSelect", "inputs": {"sampler_name": "euler"}},
        "65": {"class_type": "VAEDecode", "inputs": {"samples": ["64", 0], "vae": ["72", 0]}},
        "9": {"class_type": "SaveImage", "inputs": {"images": ["65", 0], "filename_prefix": f"hunt/{name}_{seed}"}},
    }
    good, bad = ["74", 0], ["82", 0]
    for n, ref in enumerate(refs):
        a, b = str(200 + n * 10), 200 + n * 10
        g[a] = {"class_type": "LoadImage", "inputs": {"image": upload(ref)}}
        g[str(b + 1)] = {"class_type": "ImageScaleToTotalPixels", "inputs": {"image": [a, 0], "upscale_method": "lanczos", "megapixels": 1.0, "resolution_steps": 16}}
        g[str(b + 2)] = {"class_type": "VAEEncode", "inputs": {"pixels": [str(b + 1), 0], "vae": ["72", 0]}}
        g[str(b + 3)] = {"class_type": "ReferenceLatent", "inputs": {"conditioning": good, "latent": [str(b + 2), 0]}}
        g[str(b + 4)] = {"class_type": "ReferenceLatent", "inputs": {"conditioning": bad, "latent": [str(b + 2), 0]}}
        good, bad = [str(b + 3), 0], [str(b + 4), 0]
    g["63"] = {"class_type": "CFGGuider", "inputs": {"model": ["70", 0], "positive": good, "negative": bad, "cfg": 1.0}}
    g["64"] = {"class_type": "SamplerCustomAdvanced", "inputs": {"noise": ["73", 0], "guider": ["63", 0], "sampler": ["61", 0], "sigmas": ["62", 0], "latent_image": ["66", 0]}}
    return queue(g)


def rest():
    """Has ComfyUI let go of its models, unless somebody else is waiting for it."""
    q = call("/queue")
    if not q["queue_running"] and not q["queue_pending"]:
        req = urllib.request.Request(SERVER + "/free", json.dumps({"unload_models": True, "free_memory": True}).encode(), {"Content-Type": "application/json"})
        urllib.request.urlopen(req, timeout=60).read()
        time.sleep(3)
