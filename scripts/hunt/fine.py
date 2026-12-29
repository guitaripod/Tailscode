"""A painting made half as large again, with what a finer brush would have put there."""
import comfy, shutil, sys, cv2
W = "A breathtaking photoreal fantasy landscape at dusk, {m} a vast green grass steppe with wind in the long blades, glowing turquoise crystal spires, dark table mountains with thin waterfalls, low mist and a coral band of light on the horizon under a deep teal starry sky. Razor sharp fine detail, every blade of grass crisp, natural light, untouched wilderness."
def fine(src, to, keep, seed, wide, tall):
    im = cv2.resize(cv2.imread(src), (wide, tall), interpolation=cv2.INTER_LANCZOS4); cv2.imwrite("pics/_big.png", im); graph, orig = {}, comfy.queue; comfy.queue = lambda g: graph.update(g) or "x"
    comfy.klein(W.format(m="a huge shattered white moon with drifting shards over"), seed, wide, tall, steps=20, name="fine"); comfy.queue = orig
    graph["300"] = {"class_type": "LoadImage", "inputs": {"image": comfy.upload("pics/_big.png")}}
    graph["301"] = {"class_type": "VAEEncodeTiled", "inputs": {"pixels": ["300", 0], "vae": ["72", 0], "tile_size": 1024, "overlap": 128, "temporal_size": 64, "temporal_overlap": 8}}
    graph["302"] = {"class_type": "SplitSigmasDenoise", "inputs": {"sigmas": ["62", 0], "denoise": keep}}
    graph["64"]["inputs"].update(sigmas=["302", 1], latent_image=["301", 0]); del graph["66"]
    graph["65"] = {"class_type": "VAEDecodeTiled", "inputs": {"samples": ["64", 0], "vae": ["72", 0], "tile_size": 1024, "overlap": 128, "temporal_size": 64, "temporal_overlap": 8}}
    shutil.move(comfy.wait(comfy.queue(graph))[0], to)
if __name__ == "__main__": fine(sys.argv[1], sys.argv[2], 0.10, 4, int(sys.argv[3]), int(sys.argv[4]))
