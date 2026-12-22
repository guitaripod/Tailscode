import json, sys, time, os, urllib.request, urllib.parse, uuid

SERVER = "http://127.0.0.1:8188"
HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "mesh2")


def post(path, data):
    r = urllib.request.Request(SERVER + path, data=json.dumps(data).encode(), headers={"Content-Type": "application/json"})
    try:
        return json.load(urllib.request.urlopen(r, timeout=120))
    except urllib.error.HTTPError as e:
        print(e.read().decode()[:3000])
        raise


def get(path):
    return urllib.request.urlopen(SERVER + path, timeout=300).read()


def upload(path, name):
    b = uuid.uuid4().hex
    data = open(path, "rb").read()
    body = (
        (f'--{b}\r\nContent-Disposition: form-data; name="image"; filename="{name}"\r\nContent-Type: image/png\r\n\r\n').encode()
        + data
        + (f'\r\n--{b}\r\nContent-Disposition: form-data; name="overwrite"\r\n\r\ntrue\r\n--{b}--\r\n').encode()
    )
    r = urllib.request.Request(SERVER + "/upload/image", data=body, headers={"Content-Type": "multipart/form-data; boundary=" + b})
    return json.load(urllib.request.urlopen(r, timeout=60))["name"]


def graph(image, prefix, faces=24000, seed=42, tex=4096, remesh=768, pad=1.0):
    n = lambda t, **k: {"class_type": t, "inputs": k}
    return {
        "img": n("LoadImage", image=image),
        "bgm": n("LoadBackgroundRemovalModel", bg_removal_name="birefnet.safetensors"),
        "bg": n("RemoveBackground", bg_removal_model=["bgm", 0], image=["img", 0]),
        "crop": n("ImageCropToMask", images=["img", 0], masks=["bg", 0], width=1024, height=1024, pad_factor=pad, grow_mask=0, background="#000000"),
        "cut": n("SaveImage", images=["crop", 0], filename_prefix=prefix + "_cut"),
        "cv": n("CLIPVisionLoader", clip_name="dino_v3_vit_l.safetensors"),
        "cond": n("Trellis2Conditioning", clip_vision_model=["cv", 0], image=["crop", 0]),
        "unet": n("UNETLoader", unet_name="trellis_2_bf16.safetensors", weight_dtype="default"),
        "vs": n("VAELoader", vae_name="trellis_2_shape_vae_bf16.safetensors"),
        "vt": n("VAELoader", vae_name="trellis_2_texture_vae_bf16.safetensors"),
        "e": n("EmptyTrellis2LatentStructure", batch_size=1),
        "m1a": n("CFGOverride", model=["unet", 0], cfg=1, start_percent=0.667, end_percent=1),
        "m1b": n("RescaleCFG", model=["m1a", 0], multiplier=0.7),
        "m1": n("ModelSamplingSD3", model=["m1b", 0], shift=5),
        "k1": n(
            "KSampler",
            model=["m1", 0],
            positive=["cond", 0],
            negative=["cond", 1],
            latent_image=["e", 0],
            seed=seed,
            steps=16,
            cfg=7.5,
            sampler_name="euler",
            scheduler="normal",
            denoise=1,
        ),
        "d1": n("VaeDecodeStructureTrellis2", samples=["k1", 0], vae=["vs", 0], resolution="32"),
        "s1": n("Trellis2ShapeStage", positive=["cond", 0], negative=["cond", 1], voxel=["d1", 0]),
        "m2a": n("CFGOverride", model=["unet", 0], cfg=1, start_percent=0.769, end_percent=1),
        "m2": n("RescaleCFG", model=["m2a", 0], multiplier=0.5),
        "k2": n(
            "KSampler",
            model=["m2", 0],
            positive=["s1", 0],
            negative=["s1", 1],
            latent_image=["s1", 2],
            seed=seed,
            steps=20,
            cfg=7.5,
            sampler_name="euler",
            scheduler="normal",
            denoise=1,
        ),
        "up": n("Trellis2UpsampleStage", positive=["s1", 0], negative=["s1", 1], shape_latent=["k2", 0], vae=["vs", 0], target_resolution=1536),
        "k3": n(
            "KSampler",
            model=["m2", 0],
            positive=["up", 0],
            negative=["up", 1],
            latent_image=["up", 2],
            seed=seed,
            steps=16,
            cfg=7.5,
            sampler_name="euler",
            scheduler="simple",
            denoise=1,
        ),
        "d3": n("VaeDecodeShapeTrellis", samples=["k3", 0], vae=["vs", 0]),
        "t": n("Trellis2TextureStage", positive=["up", 0], negative=["up", 1], shape_latent=["k3", 0]),
        "k4": n(
            "KSampler",
            model=["unet", 0],
            positive=["t", 0],
            negative=["t", 1],
            latent_image=["t", 2],
            seed=seed + 1,
            steps=16,
            cfg=1,
            sampler_name="euler",
            scheduler="normal",
            denoise=1,
        ),
        "d4": n("VaeDecodeTextureTrellis", samples=["k4", 0], vae=["vt", 0], shape_subdivides=["d3", 1]),
        "re": n(
            "RemeshMesh",
            mesh=["d3", 0],
            resolution=remesh,
            sign_mode="udf",
            **{"sign_mode.qef": True, "sign_mode.drop_inverted_components": True, "sign_mode.drop_enclosed_components": True},
            band=1,
            project_back=0,
            fix_poles=False,
            **{},
        ),
        "de": n(
            "DecimateMesh",
            mesh=["re", 0],
            target_face_count=faces,
            placement_mode="qem",
            **{
                "placement_mode.line_quadric_weight": 0.0,
                "placement_mode.feature_edge_quadric_weight": 0.0,
                "placement_mode.feature_edge_min_dihedral_deg": 30.0,
                "placement_mode.clamp_v_to_edge": True,
            },
        ),
        "ns": n("MeshSmoothNormals", mesh=["de", 0], crease_angle=180.0),
        "uv": n("UnwrapMesh", mesh=["ns", 0], segmenter="pec", resolution=tex, padding=2, weld_distance=0.0002),
        "bc": n("BakeTextureFromVoxel", mesh=["uv", 0], voxel_colors=["d4", 0], texture_size=tex, reference_mesh=["d3", 0]),
        "ap": n("ApplyTextureToMesh", mesh=["uv", 0], base_color=["bc", 0], metallic=["bc", 1], roughness=["bc", 2]),
        "sn": n("MeshSmoothNormals", mesh=["ap", 0], crease_angle=180.0),
        "out": n("SaveGLB", mesh=["sn", 0], filename_prefix=prefix),
        "deh": n(
            "DecimateMesh",
            mesh=["re", 0],
            target_face_count=600000,
            placement_mode="qem",
            **{
                "placement_mode.line_quadric_weight": 0.0,
                "placement_mode.feature_edge_quadric_weight": 0.0,
                "placement_mode.feature_edge_min_dihedral_deg": 30.0,
                "placement_mode.clamp_v_to_edge": True,
            },
        ),
        "snh": n("MeshSmoothNormals", mesh=["deh", 0], crease_angle=180.0),
        "hi": n("SaveGLB", mesh=["snh", 0], filename_prefix=prefix + "_hi"),
    }


def fix(g, oi):
    """Drops inputs a node does not know and fills in the ones it was not given."""
    for k, v in g.items():
        spec = oi[v["class_type"]]["input"]
        known = {}
        for sec in ("required", "optional"):
            known.update(spec.get(sec) or {})
        subs = set()
        for name, d in known.items():
            if isinstance(d[0], str) and d[0].startswith("COMFY_DYNAMICCOMBO"):
                for o in d[1]["options"]:
                    if o["key"] == v["inputs"].get(name):
                        for sec in ("required", "optional"):
                            for a, b in (o["inputs"].get(sec) or {}).items():
                                subs.add(name + "." + a)
                                v["inputs"].setdefault(name + "." + a, (b[1] if len(b) > 1 else {}).get("default"))
            elif name not in v["inputs"] and len(d) > 1 and isinstance(d[1], dict) and "default" in d[1] and name in (spec.get("required") or {}):
                v["inputs"][name] = d[1]["default"]
        for name in list(v["inputs"]):
            if name not in known and name not in subs:
                print("drop", v["class_type"], name)
                del v["inputs"][name]
    return g


def run(jobs, noise={}, **kw):
    os.makedirs(OUT, exist_ok=True)
    oi = json.loads(get("/object_info"))
    q = []
    for name, seed in jobs:
        im = upload(os.path.join(HERE, "concepts", f"{name}_{seed}.png"), f"raid_{name}_{seed}.png")
        q.append(
            (name, seed, post("/prompt", {"prompt": fix(graph(im, f"raid3d/{name}", seed=noise.get(name, 42), **kw), oi)})["prompt_id"], time.time())
        )
    for name, seed, pid, t0 in q:
        while True:
            h = json.loads(get("/history/" + pid))
            if pid in h and h[pid].get("status", {}).get("completed") is not None:
                st = h[pid]["status"]
                ms = [m for m in st.get("messages", [])]
                if st.get("status_str") != "success":
                    print(name, "FAILED", json.dumps(ms)[-1800:])
                    break
                a = [m[1]["timestamp"] for m in ms if m[0] == "execution_start"]
                b = [m[1]["timestamp"] for m in ms if m[0] == "execution_success"]
                for node, o in h[pid]["outputs"].items():
                    for key, files in o.items():
                        for f in files if isinstance(files, list) else []:
                            if isinstance(f, dict) and "filename" in f:
                                u = urllib.parse.urlencode(
                                    {"filename": f["filename"], "subfolder": f.get("subfolder", ""), "type": f.get("type", "output")}
                                )
                                ext = f["filename"].rsplit(".", 1)[1]
                                tag = "" if node == "out" else "_" + node
                                open(os.path.join(OUT, f"{name}{tag}.{ext}"), "wb").write(get("/view?" + u))
                print(name, "ok", (b[0] - a[0]) / 1000 if a and b else "?", "s", flush=True)
                break
            time.sleep(1)


if __name__ == "__main__":
    A = [a.split(":") for a in sys.argv[1].split(",")]
    run([(a[0], int(a[1])) for a in A], {a[0]: int(a[2]) for a in A if len(a) > 2})
