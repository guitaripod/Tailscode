#!/usr/bin/env python3
"""A stand-in ComfyUI for screenshots and headless runs, for every client's image and video studio.

Serves a curated output folder as the machine's shelf (listing, thumbnails, ranged heads with
Last-Modified), answers the health and model probes, and paints on demand by replaying a
scripted render over a hand-rolled websocket, then hands back a prepared picture as the result.
A render sends what a real ComfyUI sends: status, execution_start, an executing frame per
loader and node, a progress frame per sampler step, and after each step a binary PREVIEW_IMAGE
frame (8-byte header, big-endian uint32 event 1 then uint32 format 1 = JPEG, then the JPEG
bytes) so the studios can draw a live sketch. The sketch is the result blurred and sharpened
toward itself as the steps advance, 256 px wide at the result's aspect. Every response is
HTTP/1.1 with a Content-Length, because URLSession refuses the websocket handshake of anything
older. A video studio's render is answered with the same picture; there is no encoder here.

It queues the way the real one does. Jobs run one at a time in the order they were posted, under
the prompt_id the client chose (a lowercase UUID, anything else is refused), and the same id posted
twice runs twice. /queue names what runs and what waits, POST /queue {"delete": [...]} takes a
waiting job out and leaves no trace of it, /interrupt stops the running one (or only the one it
names), and /api/jobs/<id>/cancel does whichever applies. History carries the timestamps a real run
has. The file is written under the graph's own filename_prefix, numbered from _00001_. Frames go to
the socket whose clientId queued the job and to no other, one socket for each id. /upload/image puts
a file in the input folder, /view?type=input reads it back, and a graph that names a file nobody put
there is refused at the door.

    MOCK_OUTPUT=~/shots/output MOCK_PORT=8190 MOCK_RENDER_SECONDS=6 \\
    MOCK_PAUSE_AT_STEP=14 MOCK_PAUSE_FROM_JOB=2 \\
    MOCK_RESULTS="studio/a.png,b.png" scripts/mock-comfyui.py

Environment:
    MOCK_OUTPUT            the output folder to serve (default: ./output beside this script).
    MOCK_PORT              port to listen on (default 8190; 0 takes a free one, named in the first line).
    MOCK_RENDER_SECONDS    how long the sampler's steps take in all (default 30).
    MOCK_PAUSE_AT_STEP     hold a job at this sampler step until it is interrupted (default off).
    MOCK_PAUSE_FROM_JOB    the first job number MOCK_PAUSE_AT_STEP applies to (default 1).
    MOCK_RESULTS_FROM      a folder outside MOCK_OUTPUT that MOCK_RESULTS entries are also looked
                           for in, so a picture can be handed back by a render without sitting on
                           the machine's shelf beforehand (default off).
    MOCK_RESULTS           comma-separated pictures the successive jobs hand back, wrapping
                           around after the last. Each entry is a bare filename or a path
                           relative to MOCK_OUTPUT (studio/a.png); a bare name is looked for in
                           MOCK_OUTPUT and then in MOCK_OUTPUT/studio. Unset, the pictures
                           under MOCK_OUTPUT/studio (or MOCK_OUTPUT) are used in name order.

The startup banner names every file that will be served and every entry that was not found.
Each finished job copies its picture to where its filename_prefix says, which is how it appears on
the shelf; a job that names none goes to MOCK_OUTPUT/studio as tailscode-demo-new-<id>. Point the
harness at it with TAILSCODE_IMAGE_ENDPOINT=http://<host>:8190 (debug builds only); a hostname
rather than 127.0.0.1 is what makes the shelf read "On <machine>". Needs Pillow.

For tests:
    MOCK_PAINT=1           paint a picture for each job instead of handing back a prepared one: the
                           size the graph asks for (or its first reference's), coloured by its
                           seed, with the graph stamped into it the way ComfyUI does
    MOCK_STAMP=1           stamp the graph into prepared pictures too, so a tile reads its own words
    MOCK_PACE=0.05         multiply every fixed wait (loading, reading, decoding, saving)
    MOCK_INPUT             the input folder (default: MOCK_OUTPUT with -input after it)
    MOCK_OLD=1             a ComfyUI without /api/jobs, whose /interrupt stops whatever is running
    GET /mock/log          what has been asked for: posts by id, uploads, cancels
    POST /mock/forget      forget every job, waiting, running or done, like a restart
    POST /mock/silence     {"seconds": 3} answer nothing but 503 for that long, sockets closed
    POST /mock/lose        {"seconds": 3} take the next job and drop the line before saying so, then
                           silence for that long: a phone in a tunnel, or a proxy still loading
    POST /mock/fail        {"message": "..."} the next job to run ends in that error
    POST /mock/files       {"status": 200} answer every full-size file with that status and no bytes,
                           until it is posted again with none

The readiness doctor (MediaDoctor) asks this server what a real ComfyUI answers: /system_stats
with a device, /object_info with every node class, /models/<folder> with the files in each. All of
it is on by default, so a machine with everything installed is what the studios see unless told
otherwise, and each of these makes it a different machine:

    MOCK_BIND=127.0.0.1    listen on loopback only (ComfyUI without --listen)
    MOCK_START_DELAY=45    accept connections at once but answer 503 for this many seconds, the
                           way a socket-activated proxy does while the process behind it loads
    MOCK_START_STYLE=hold  hold requests until the delay is over instead of answering 503
    MOCK_NO_VIDEO=1        none of the video files are installed
    MOCK_MISSING=a.safetensors,b.safetensors    files to leave out of every listing
    MOCK_SUBFOLDER=name.safetensors             list this file inside a subfolder instead
    MOCK_NODES_MISSING=QwenImage21Cache,...     node classes this ComfyUI does not have
    MOCK_VRAM_GB=24        the card's memory (default 96)
    MOCK_DEVICE=cpu        report no accelerator
    MOCK_VERSION=0.41.2    the version /system_stats names (default 0.41.2)
    MOCK_COMFY_DIR=/path   where main.py lives, as /system_stats argv says (default /opt/ComfyUI)
    MOCK_LEGACY=1          answer 404 for /models/<folder>, like a ComfyUI that predates it
    MOCK_NOT_COMFY=1       answer /system_stats with a page that is not ComfyUI
    MOCK_DOCTOR_ONLY=1     start without any pictures to hand back (renders will fail)
"""
import base64, colorsys, hashlib, io, json, mimetypes, os, re, shutil, socket, struct, sys, threading, time, uuid
from email.utils import formatdate
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import urlparse, parse_qs
from PIL import Image, ImageDraw, ImageFilter
from PIL.PngImagePlugin import PngInfo

HERE = os.path.dirname(os.path.abspath(__file__))
OUTPUT = os.path.abspath(os.path.expanduser(os.environ.get("MOCK_OUTPUT", os.path.join(HERE, "output"))))
INPUT = os.path.abspath(os.path.expanduser(os.environ.get("MOCK_INPUT", OUTPUT + "-input")))
PORT = int(os.environ.get("MOCK_PORT", "8190"))
PACE = float(os.environ.get("MOCK_PACE", "1"))
PAINT = os.environ.get("MOCK_PAINT") == "1"
STAMP = os.environ.get("MOCK_STAMP") == "1"
OLD = os.environ.get("MOCK_OLD") == "1"
RENDER_SECONDS = float(os.environ.get("MOCK_RENDER_SECONDS", "30"))
PAUSE_AT = int(os.environ.get("MOCK_PAUSE_AT_STEP", "0"))
PAUSE_FROM_JOB = int(os.environ.get("MOCK_PAUSE_FROM_JOB", "1"))
RESULTS_FROM = os.path.abspath(os.path.expanduser(os.environ["MOCK_RESULTS_FROM"])) if os.environ.get("MOCK_RESULTS_FROM") else None
RESULT_NAMES = [r.strip() for r in os.environ.get("MOCK_RESULTS", "").split(",") if r.strip()]
IMAGE_EXTENSIONS = (".png", ".jpg", ".jpeg", ".webp")
GENERATED_PREFIX = "tailscode-demo-new-"
GENERATED = re.compile(r"^(tailscode-demo-new-|tailscode_\d{8}-\d{6}-)")
CANONICAL_ID = re.compile(r"^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$")
SKETCH_WIDTH = 256
PREVIEW_IMAGE = 1
FORMAT_JPEG = 1
WEBSOCKET_GUID = "258EAFA5-E914-47DA-95CA-C5AB0DC85B11"

BIND = os.environ.get("MOCK_BIND", "0.0.0.0")
START_DELAY = float(os.environ.get("MOCK_START_DELAY", "0"))
START_STYLE = os.environ.get("MOCK_START_STYLE", "503")
STARTED = time.time()
VRAM_GB = float(os.environ.get("MOCK_VRAM_GB", "96"))
DEVICE = os.environ.get("MOCK_DEVICE", "cuda")
VERSION = os.environ.get("MOCK_VERSION", "0.41.2")
COMFY_DIR = os.environ.get("MOCK_COMFY_DIR", "/opt/ComfyUI")
LEGACY = os.environ.get("MOCK_LEGACY") == "1"
NOT_COMFY = os.environ.get("MOCK_NOT_COMFY") == "1"
MISSING = {n.strip() for n in os.environ.get("MOCK_MISSING", "").split(",") if n.strip()}
SUBFOLDER = os.environ.get("MOCK_SUBFOLDER", "").strip()
NODES_MISSING = {n.strip() for n in os.environ.get("MOCK_NODES_MISSING", "").split(",") if n.strip()}

VIDEO_FILES = {
    "diffusion_models": ["ltx-2.5-22b-distilled-transformer-bf16.safetensors"],
    "text_encoders": ["gemma4-12b-with-proj-ltx-2.5-bf16.safetensors"],
    "vae": ["ltx-2.5-video-vae-bf16.safetensors", "ltx-2.5-audio-vae-bf16.safetensors"],
    "latent_upscale_models": ["ltx-2.5-latent-spatial-upscaler-x2-bf16-1.0.safetensors"],
}
FILES = {
    "diffusion_models": ["flux3_image_klein_sd_bf16.safetensors", "qwen_image_2.1_int8_convrot.safetensors", "qwen_image_2.1_turbo_bf16.safetensors"],
    "text_encoders": ["qwen3vl_4b_bf16.safetensors", "qwen3vl_8b_int8_convrot.safetensors"],
    "vae": ["qwen_image_2.1_vae_bf16.safetensors", "flux2-vae.safetensors"],
    "latent_upscale_models": [],
}
if os.environ.get("MOCK_NO_VIDEO") != "1":
    for folder, names in VIDEO_FILES.items(): FILES[folder] = FILES[folder] + names

LOADERS = {
    "UNETLoader": ("unet_name", "diffusion_models"),
    "CLIPLoader": ("clip_name", "text_encoders"),
    "VAELoader": ("vae_name", "vae"),
    "LatentUpscaleModelLoader": ("model_name", "latent_upscale_models"),
}

NODE_CLASSES = [
    "UNETLoader", "CLIPLoader", "VAELoader", "LatentUpscaleModelLoader", "CLIPTextEncode",
    "LTXVConditioning", "EmptyLTXVLatentVideo", "LTXVEmptyLatentAudio", "LTXVConcatAVLatent",
    "RandomNoise", "KSamplerSelect", "ManualSigmas", "LTXVDualCFGGuider", "SamplerCustomAdvanced",
    "LTXVSeparateAVLatent", "LTXVLatentUpsampler", "VAEDecodeTiled", "LTXVAudioVAEDecode",
    "CreateVideo", "SaveVideo", "LoadImage", "LoadVideo", "GetVideoComponents", "ImageFromBatch",
    "LTXVPreprocess", "LTXVImgToVideoInplace", "VAEDecode", "SaveImage", "TextEncodeQwenImage21",
    "QwenImage21Cache", "EmptyLatentImage", "KSampler", "SamplerCustom", "ConditioningZeroOut",
    "EmptyFlux2LatentImage", "ReferenceMultiLatent",
]

def listed(folder):
    """The files a /models/<folder> answer lists: everything installed that is not left out."""
    names = [n for n in FILES.get(folder, []) if n not in MISSING]
    return [("sub/" + n) if n == SUBFOLDER else n for n in names]

def object_info():
    """/object_info: every node class this ComfyUI has, loaders with their file choices."""
    out = {}
    for cls in NODE_CLASSES:
        if cls in NODES_MISSING: continue
        out[cls] = {"input": {"required": {}}}
    for cls, (field, folder) in LOADERS.items():
        if cls in out: out[cls] = {"input": {"required": {field: [listed(folder)]}}}
    return out

def ready():
    return time.time() - STARTED >= START_DELAY and time.time() >= silent_until[0]

class Job:
    """One render on its way through: what was asked, by whom, and whether it was told to stop."""
    def __init__(self, pid, number, graph, client):
        self.pid, self.number, self.graph, self.client = pid, number, graph, client
        self.stop = threading.Event()
        self.node = None

    def entry(self):
        return [self.number, self.pid, self.graph, {"client_id": self.client}, []]

jobs = [0]
pending = []
running = []
history = {}
sockets = {}
silent_until = [0]
next_failure = []
next_loss = []
files_status = [0]
log = {"posts": [], "uploads": [], "cancels": [], "deletes": [], "interrupts": 0}
lock = threading.RLock()
work = threading.Condition(lock)
results = []

def is_picture(name):
    return name.lower().endswith(IMAGE_EXTENSIONS)

def pictures_in(folder):
    if not os.path.isdir(folder): return []
    return sorted(os.path.join(folder, n) for n in os.listdir(folder)
                  if is_picture(n) and not GENERATED.match(n) and os.path.isfile(os.path.join(folder, n)))

def resolve(entry):
    """The file a MOCK_RESULTS entry names: relative to MOCK_OUTPUT, or a bare name under studio/."""
    for candidate in (os.path.join(OUTPUT, entry), os.path.join(OUTPUT, "studio", entry)):
        candidate = os.path.normpath(candidate)
        if candidate.startswith(OUTPUT + os.sep) and os.path.isfile(candidate): return candidate
    if RESULTS_FROM:
        candidate = os.path.normpath(os.path.join(RESULTS_FROM, entry))
        if candidate.startswith(RESULTS_FROM + os.sep) and os.path.isfile(candidate): return candidate
    return None

def choose_results():
    """Resolves MOCK_RESULTS, or falls back to the folder's own pictures; returns (files, missing)."""
    if RESULT_NAMES:
        found = [(n, resolve(n)) for n in RESULT_NAMES]
        return [p for _, p in found if p], [n for n, p in found if not p]
    return (pictures_in(os.path.join(OUTPUT, "studio")) or pictures_in(OUTPUT)), []

def banner(missing):
    print(f"mock-comfyui: http://{BIND}:{PORT}  output={OUTPUT}", flush=True)
    print(f"mock-comfyui: render {RENDER_SECONDS:g}s per job"
          + (f", paused at step {PAUSE_AT} from job {PAUSE_FROM_JOB}" if PAUSE_AT else ""), flush=True)
    origin = "MOCK_RESULTS" if RESULT_NAMES else "the output folder"
    print(f"mock-comfyui: jobs hand back, in turn and wrapping around ({origin}):", flush=True)
    for i, p in enumerate(results, 1): print(f"  {i}. {p if RESULTS_FROM and p.startswith(RESULTS_FROM) else os.path.relpath(p, OUTPUT)}", flush=True)
    for n in missing:
        print(f"  !  MOCK_RESULTS entry not found, skipped: {n} (looked in {OUTPUT} and {os.path.join(OUTPUT, 'studio')})",
              file=sys.stderr, flush=True)

def listing():
    files = []
    for root, _, names in os.walk(OUTPUT):
        for n in names:
            if is_picture(n):
                p = os.path.join(root, n)
                files.append((os.path.getmtime(p), os.path.relpath(p, OUTPUT)))
    files.sort(reverse=True)
    return [f"{rel} [output]" for _, rel in files]

def ws_frame(opcode, payload):
    n = len(payload)
    if n < 126: head = bytes([0x80 | opcode, n])
    elif n < 65536: head = bytes([0x80 | opcode, 126]) + struct.pack(">H", n)
    else: head = bytes([0x80 | opcode, 127]) + struct.pack(">Q", n)
    return head + payload

def send_to(client, frame):
    """One frame to one client's socket, or to every socket when no client is named."""
    with lock:
        for sid in list(sockets) if client is None else [client]:
            s = sockets.get(sid)
            if s is None: continue
            try: s.sendall(frame)
            except OSError: sockets.pop(sid, None)

def tell(client, kind, data):
    send_to(client, ws_frame(0x1, json.dumps({"type": kind, "data": data}).encode()))

def tell_status():
    with lock: left = len(running) + len(pending)
    tell(None, "status", {"status": {"exec_info": {"queue_remaining": left}}})

def tell_preview(client, jpeg):
    send_to(client, ws_frame(0x2, struct.pack(">II", PREVIEW_IMAGE, FORMAT_JPEG) + jpeg))

def sketch_stages(final):
    """The result at SKETCH_WIDTH and a heavily blurred copy of it, for blending between."""
    final = final.convert("RGB")
    height = max(1, round(final.height * SKETCH_WIDTH / final.width))
    final = final.resize((SKETCH_WIDTH, height), Image.LANCZOS)
    return final.filter(ImageFilter.GaussianBlur(SKETCH_WIDTH / 14)), final

def sketch_jpeg(stages, step, steps):
    """The sketch after `step` of `steps`: the blurred picture eased toward the final one."""
    blurred, final = stages
    t = step / steps
    eased = t * t * (3 - 2 * t)
    buf = io.BytesIO()
    Image.blend(blurred, final, eased).save(buf, "JPEG", quality=72)
    return buf.getvalue()

def node_named(graph, *classes):
    return next((k for k, v in graph.items() if v.get("class_type") in classes), None)

def step_count(node):
    """How many steps a sampling-ish node runs: its steps input, or the length of its sigma list."""
    inputs = node.get("inputs", {})
    if isinstance(inputs.get("steps"), int): return inputs["steps"]
    sigmas = inputs.get("sigmas")
    if isinstance(sigmas, str):
        values = [v for v in sigmas.replace(",", " ").split() if v]
        if len(values) > 1: return len(values) - 1
    return None

def find_sampler(graph):
    """The node the steps are reported against and how many there are; a graph naming neither gets 25."""
    for k, v in graph.items():
        if v.get("class_type", "").startswith(("KSampler", "SamplerCustom")) and isinstance(v.get("inputs", {}).get("steps"), int):
            return k, v["inputs"]["steps"]
    for k, v in graph.items():
        n = step_count(v)
        if n: return k, n
    return next((k for k, v in graph.items() if "Sampler" in v.get("class_type", "")), "65"), 25

def seed_of(graph):
    for node in graph.values():
        for key in ("seed", "noise_seed"):
            value = node.get("inputs", {}).get(key)
            if isinstance(value, int): return value
    return 0

def input_path(name):
    """The file a LoadImage names: `x.png [output]` in the output folder, a bare name in the input one."""
    base = INPUT
    match = re.match(r"^(.*) \[(output|input|temp)\]$", name)
    if match: name, base = match.group(1), OUTPUT if match.group(2) == "output" else INPUT
    path = os.path.normpath(os.path.join(base, name))
    return path if path.startswith(base + os.sep) and os.path.isfile(path) else None

def references(graph):
    return [(k, v["inputs"].get("image", "")) for k, v in sorted(graph.items()) if v.get("class_type") == "LoadImage"]

def frame_size(graph):
    """What a render comes out as: its first reference's own shape, else the empty latent's."""
    for _, name in references(graph):
        path = input_path(name)
        if path:
            with Image.open(path) as im: return im.size
    for v in graph.values():
        if v.get("class_type", "").startswith("Empty"):
            inputs = v.get("inputs", {})
            if isinstance(inputs.get("width"), int): return inputs["width"], inputs["height"]
    return 1024, 1024

def painted(graph):
    """A picture of the asked size, its colours and its circles decided by the seed alone."""
    width, height = frame_size(graph)
    seed = seed_of(graph)
    hue = (seed * 0.61803398875) % 1
    def ink(shift, light): return tuple(int(255 * c) for c in colorsys.hls_to_rgb((hue + shift) % 1, light, 0.55))
    ramp = Image.linear_gradient("L").resize((width, height))
    picture = Image.composite(Image.new("RGB", (width, height), ink(0.08, 0.3)), Image.new("RGB", (width, height), ink(0, 0.72)), ramp)
    draw = ImageDraw.Draw(picture)
    for i in range(3):
        r = min(width, height) * (0.12 + ((seed >> (i * 5)) % 17) / 90)
        x, y = width * (0.2 + ((seed >> (i * 7)) % 13) / 20), height * (0.2 + ((seed >> (i * 3)) % 11) / 18)
        draw.ellipse((x - r, y - r, x + r, y + r), fill=ink(0.33 * (i + 1), 0.6))
    return picture

def destination(graph, source):
    """Where a finished picture goes and what it is called there, numbered the way ComfyUI numbers."""
    save = node_named(graph, "SaveImage", "SaveVideo", "SaveAnimatedWEBP")
    prefix = graph[save].get("inputs", {}).get("filename_prefix", "") if save else ""
    if prefix in ("", "tailscode"): return None
    folder, stem = os.path.split(os.path.normpath(prefix))
    ext = os.path.splitext(source)[1].lower() if source else ".png"
    os.makedirs(os.path.join(OUTPUT, folder), exist_ok=True)
    taken = re.compile("^" + re.escape(stem) + r"_(\d+)_")
    numbers = [int(m.group(1)) for m in map(taken.match, os.listdir(os.path.join(OUTPUT, folder))) if m]
    return folder, f"{stem}_{max(numbers, default=0) + 1:05d}_{ext}"

def write_result(job, picture, source):
    place = destination(job.graph, source)
    if place is None:
        folder, name = "studio", f"{GENERATED_PREFIX}{job.pid[:6]}_00001_{os.path.splitext(source)[1].lower() if source else '.png'}"
        os.makedirs(os.path.join(OUTPUT, folder), exist_ok=True)
    else: folder, name = place
    path = os.path.join(OUTPUT, folder, name)
    if source is None or (STAMP and name.endswith(".png")):
        info = PngInfo(); info.add_text("prompt", json.dumps(job.graph))
        picture.save(path, pnginfo=info, compress_level=1)
    else:
        shutil.copy(source, path); os.utime(path, None)
    return {"filename": name, "subfolder": folder, "type": "output"}

def run_job(job):
    pid, graph, client = job.pid, job.graph, job.client
    source = None if PAINT or not results else results[(job.number - 1) % len(results)]
    sampler, steps = find_sampler(graph)
    steps = max(1, steps)
    save = node_named(graph, "SaveImage", "SaveVideo", "SaveAnimatedWEBP") or "9"
    loaders = [k for k, v in graph.items() if v.get("class_type") in ("UNETLoader", "CLIPLoader", "VAELoader")]
    messages = []

    def note(kind, **more):
        data = {"prompt_id": pid, "timestamp": int(time.time() * 1000), **more}
        messages.append([kind, data])
        tell(client, kind, data)

    def enter(node, seconds):
        job.node = node
        tell(client, "executing", {"prompt_id": pid, "node": node})
        return not job.stop.wait(seconds * PACE)

    note("execution_start")
    failure = next_failure.pop(0) if next_failure else None
    if failure is not None:
        note("execution_error", node_id=sampler, node_type="KSampler", exception_message=failure, exception_type="RuntimeError", executed=[])
        history[pid] = {"prompt": job.entry(), "status": {"status_str": "error", "completed": False, "messages": messages}, "outputs": {}}
        return
    picture = painted(graph) if source is None else Image.open(source)
    stages = sketch_stages(picture)
    going = all(enter(node, 0.6) for node in loaders)
    enc = next((k for k, v in graph.items() if "TextEncode" in v.get("class_type", "")), None)
    if going and enc: going = enter(enc, 0.8)
    if going: going = enter(sampler, 0)
    per = RENDER_SECONDS / steps
    for step in range(1, steps + 1) if going else ():
        tell(client, "progress", {"prompt_id": pid, "node": sampler, "value": step, "max": steps})
        tell_preview(client, sketch_jpeg(stages, step, steps))
        if PAUSE_AT and job.number >= PAUSE_FROM_JOB and step >= PAUSE_AT: job.stop.wait()
        if job.stop.wait(per):
            going = False
            break
    for cls in ("VAEDecode", "SaveImage"):
        node = node_named(graph, cls)
        if going and node: going = enter(node, 0.5)
    job.node = None
    if not going:
        note("execution_interrupted", node_id=sampler, node_type="KSampler", executed=[])
        history[pid] = {"prompt": job.entry(), "status": {"status_str": "error", "completed": False, "messages": messages}, "outputs": {}}
        return
    image = write_result(job, picture, source)
    tell(client, "executed", {"prompt_id": pid, "node": save, "output": {"images": [image]}})
    note("execution_success")
    history[pid] = {"prompt": job.entry(), "status": {"status_str": "success", "completed": True, "messages": messages},
                    "outputs": {save: {"images": [image]}}}

def work_through():
    """The one worker: the oldest waiting job, start to finish, then the next."""
    while True:
        with work:
            while not pending: work.wait()
            job = min(pending, key=lambda j: j.number)
            pending.remove(job); running.append(job)
        tell_status()
        try: run_job(job)
        except Exception as error:
            print(f"mock-comfyui: job {job.pid} broke: {error!r}", file=sys.stderr, flush=True)
            history[job.pid] = {"prompt": job.entry(), "outputs": {}, "status": {"status_str": "error", "completed": False, "messages": [
                ["execution_error", {"prompt_id": job.pid, "node_type": "Mock", "exception_message": repr(error)}]]}}
        with lock:
            if job in running: running.remove(job)
            if forgotten.pop(job.pid, None): history.pop(job.pid, None)
        tell(job.client, "executing", {"prompt_id": job.pid, "node": None})
        tell_status()

forgotten = {}

def take_back(pid):
    """Takes one job off the machine: out of the line if it waits, interrupted if it runs."""
    with lock:
        for job in pending:
            if job.pid == pid:
                pending.remove(job)
                return True
        for job in running:
            if job.pid == pid:
                job.stop.set()
                return True
    return False

def refusal(graph):
    """What the real server says about a graph that opens a picture nobody put there, or None."""
    wrong = {k: {"errors": [{"type": "custom_validation_failed", "message": "Custom validation failed for node",
                             "details": f"image - Invalid image file: {name}", "extra_info": {}}],
                 "dependent_outputs": ["9"], "class_type": "LoadImage"}
             for k, name in references(graph) if input_path(name) is None}
    if not wrong: return None
    return {"error": {"type": "prompt_outputs_failed_validation", "message": "Prompt outputs failed validation",
                      "details": "", "extra_info": {}}, "node_errors": wrong}

class H(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def log_message(self, *a): pass

    def _send(self, code, body=b"", ctype=None, headers=()):
        self.send_response(code)
        if ctype: self.send_header("Content-Type", ctype)
        for k, v in headers: self.send_header(k, v)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        if body and self.command != "HEAD": self.wfile.write(body)

    def _json(self, obj, code=200):
        self._send(code, json.dumps(obj).encode(), "application/json")

    def do_GET(self):
        u = urlparse(self.path); q = parse_qs(u.query)
        if u.path == "/mock/log": return self._json(log)
        if not ready() and silent_until[0] > time.time(): return self._send(503, b"silent", "text/plain")
        if u.path == "/ws": return self.websocket(q)
        if not ready():
            if START_STYLE == "hold":
                time.sleep(max(0, START_DELAY - (time.time() - STARTED)))
            else:
                return self._send(503, b"starting", "text/plain")
        if u.path == "/system_stats":
            if NOT_COMFY: return self._send(200, b"<html>not comfy</html>", "text/html")
            total = int(VRAM_GB * 1024 ** 3)
            devices = [{
                "name": "cpu" if DEVICE == "cpu" else "cuda:0 Mock GPU : cudaMallocAsync",
                "type": DEVICE, "index": 0 if DEVICE != "cpu" else None,
                "vram_total": total, "vram_free": total - 1024 ** 3,
                "torch_vram_total": total, "torch_vram_free": total - 1024 ** 3}]
            return self._json({"system": {"os": "linux", "comfyui_version": VERSION,
                                          "argv": [COMFY_DIR + "/main.py", "--listen", "--port", str(PORT)]},
                               "devices": devices})
        if u.path == "/models": return self._json(sorted(FILES))
        if u.path.startswith("/models/"):
            folder = u.path.rsplit("/", 1)[1]
            if LEGACY or folder not in FILES: return self._send(404)
            return self._json(listed(folder))
        if u.path == "/object_info": return self._json(object_info())
        if u.path.startswith("/object_info/"):
            node = u.path.rsplit("/", 1)[1]
            return self._json({node: object_info()[node]} if node in object_info() else {})
        if u.path == "/queue":
            with lock: return self._json({"queue_running": [j.entry() for j in running], "queue_pending": [j.entry() for j in reversed(pending)]})
        if u.path.startswith("/api/jobs/") and not OLD:
            pid = u.path.rsplit("/", 1)[1]
            with lock:
                state = "in_progress" if any(j.pid == pid for j in running) else "pending" if any(j.pid == pid for j in pending) else None
            if state is None and pid not in history: return self._json({"error": "Job not found"}, 404)
            return self._json({"id": pid, "status": state or ("completed" if history[pid]["status"]["completed"] else "failed")})
        if u.path == "/internal/files/output": return self._json(listing())
        if u.path == "/history": return self._json(history)
        if u.path.startswith("/history/"):
            pid = u.path.rsplit("/", 1)[1]
            return self._json({pid: history[pid]} if pid in history else {})
        if u.path == "/view": return self.view(q)
        self._send(404)

    do_HEAD = do_GET

    def view(self, q):
        if files_status[0] and not q.get("preview"): return self._send(files_status[0])
        name = q.get("filename", [""])[0]; sub = q.get("subfolder", [""])[0]
        base = INPUT if q.get("type", ["output"])[0] == "input" else OUTPUT
        path = os.path.normpath(os.path.join(base, sub, name))
        if not path.startswith(base + os.sep) or not os.path.isfile(path): return self._send(404)
        mtime = os.path.getmtime(path)
        if q.get("preview"):
            im = Image.open(path).convert("RGB"); im.thumbnail((256, 256))
            buf = io.BytesIO(); im.save(buf, "JPEG", quality=85)
            return self._send(200, buf.getvalue(), "image/jpeg")
        with open(path, "rb") as f: data = f.read()
        ctype = mimetypes.guess_type(path)[0] or "application/octet-stream"
        modified = ("Last-Modified", formatdate(mtime, usegmt=True))
        rng = self.headers.get("Range")
        if rng and rng.startswith("bytes="):
            a, b = rng[6:].split("-"); a = int(a); b = int(b) if b else len(data) - 1
            chunk = data[a:b + 1]
            return self._send(206, chunk, ctype, [("Content-Range", f"bytes {a}-{a + len(chunk) - 1}/{len(data)}"), modified])
        self._send(200, data, ctype, [modified])

    def do_POST(self):
        u = urlparse(self.path)
        length = int(self.headers.get("Content-Length", "0")); body = self.rfile.read(length) if length else b""
        if u.path == "/upload/image" and ready(): return self.upload(body)
        try: asked = json.loads(body) if body else {}
        except ValueError: return self._json({"error": "bad json"}, 400)
        if u.path == "/mock/silence":
            silent_until[0] = time.time() + float(asked.get("seconds", 1))
            with lock:
                for s in sockets.values():
                    try: s.shutdown(socket.SHUT_RDWR)
                    except OSError: pass
                sockets.clear()
            return self._send(200)
        if u.path == "/mock/forget":
            with lock:
                pending.clear(); history.clear(); jobs[0] = 0
                for job in running: forgotten[job.pid] = True; job.stop.set()
            return self._send(200)
        if u.path == "/mock/lose":
            next_loss.append(float(asked.get("seconds", 1)))
            return self._send(200)
        if u.path == "/mock/files":
            files_status[0] = int(asked.get("status", 0))
            return self._send(200)
        if u.path == "/mock/fail":
            next_failure.append(asked.get("message", "it broke"))
            return self._send(200)
        if not ready(): return self._send(503, b"starting", "text/plain")
        if u.path == "/prompt": return self.take(asked)
        if u.path == "/interrupt":
            with lock:
                log["interrupts"] += 1
                for job in running:
                    if OLD or asked.get("prompt_id") in (None, job.pid): job.stop.set()
            return self._send(200)
        if u.path == "/queue":
            with lock:
                gone = set(asked.get("delete", [])) or ({j.pid for j in pending} if asked.get("clear") else set())
                log["deletes"] += sorted(gone)
                pending[:] = [j for j in pending if j.pid not in gone]
            tell_status()
            return self._send(200)
        match = re.match(r"^/api/jobs/([^/]+)/cancel$", u.path)
        if match and not OLD:
            log["cancels"].append(match.group(1))
            done = take_back(match.group(1))
            tell_status()
            return self._json({"cancelled": done})
        self._send(405 if match else 404)

    def take(self, asked):
        """A job, filed under the client's own id for it or one of this server's."""
        graph = asked.get("prompt", {})
        pid = asked.get("prompt_id") or str(uuid.uuid4())
        if not CANONICAL_ID.match(str(pid)):
            return self._json({"error": {"type": "invalid_prompt_id", "message": "prompt_id must be a valid UUID", "details": "", "extra_info": {}}, "node_errors": {}}, 400)
        wrong = refusal(graph)
        if wrong: return self._json(wrong, 400)
        with work:
            jobs[0] += 1; number = jobs[0]
            log["posts"].append(pid)
            pending.append(Job(pid, number, graph, asked.get("client_id")))
            work.notify()
        if next_loss:
            silent_until[0] = time.time() + next_loss.pop(0)
            self.close_connection = True
            return self.connection.shutdown(socket.SHUT_RDWR)
        tell_status()
        return self._json({"prompt_id": pid, "number": number, "node_errors": {}})

    def upload(self, body):
        """A multipart picture into the input folder, under the name it came with."""
        kind = self.headers.get("Content-Type", "")
        mark = re.search(r"boundary=(\S+)", kind)
        parts = body.split(b"--" + mark.group(1).encode()) if mark else []
        for part in parts:
            head, _, data = part.partition(b"\r\n\r\n")
            named = re.search(rb'name="image"; filename="([^"]+)"', head)
            if not named: continue
            name = os.path.basename(named.group(1).decode("utf-8", "replace"))
            os.makedirs(INPUT, exist_ok=True)
            with open(os.path.join(INPUT, name), "wb") as f: f.write(data[:-2] if data.endswith(b"\r\n") else data)
            with lock: log["uploads"].append(name)
            return self._json({"name": name, "subfolder": "", "type": "input"})
        self._send(400)

    def do_DELETE(self):
        self._send(200)

    def read_frame(self):
        """One client frame as (opcode, unmasked payload), or None when the peer is gone."""
        head = self.rfile.read(2)
        if len(head) < 2: return None
        op = head[0] & 0x0F; ln = head[1] & 0x7F; masked = head[1] & 0x80
        if ln == 126: ln = struct.unpack(">H", self.rfile.read(2))[0]
        elif ln == 127: ln = struct.unpack(">Q", self.rfile.read(8))[0]
        mask = self.rfile.read(4) if masked else b""
        payload = self.rfile.read(ln)
        if len(payload) < ln: return None
        if masked: payload = bytes(b ^ mask[i % 4] for i, b in enumerate(payload))
        return op, payload

    def websocket(self, q):
        key = self.headers.get("Sec-WebSocket-Key", "")
        accept = base64.b64encode(hashlib.sha1((key + WEBSOCKET_GUID).encode()).digest()).decode()
        self.send_response(101); self.send_header("Upgrade", "websocket"); self.send_header("Connection", "Upgrade")
        self.send_header("Sec-WebSocket-Accept", accept); self.end_headers()
        s = self.connection
        sid = q.get("clientId", ["mock"])[0]
        with lock:
            sockets[sid] = s
            left = len(running) + len(pending)
            try:
                s.sendall(ws_frame(0x1, json.dumps({"type": "status", "data": {"status": {"exec_info": {"queue_remaining": left}}, "sid": sid}}).encode()))
                for job in running:
                    if job.client == sid and job.node:
                        s.sendall(ws_frame(0x1, json.dumps({"type": "executing", "data": {"prompt_id": job.pid, "node": job.node}}).encode()))
            except OSError: pass
        try:
            while True:
                frame = self.read_frame()
                if frame is None: break
                op, payload = frame
                if op == 8: break
                if op == 9:
                    with lock: s.sendall(ws_frame(0xA, payload))
        except OSError: pass
        with lock:
            if sockets.get(sid) is s: sockets.pop(sid)
        self.close_connection = True

if __name__ == "__main__":
    results, missing = choose_results()
    if not results and not PAINT and os.environ.get("MOCK_DOCTOR_ONLY") != "1":
        banner(missing)
        sys.exit("mock-comfyui: no pictures to serve; put a .png in MOCK_OUTPUT/studio or fix MOCK_RESULTS")
    ThreadingHTTPServer.daemon_threads = True
    threading.Thread(target=work_through, daemon=True).start()
    server = ThreadingHTTPServer((BIND, PORT), H)
    PORT = server.server_address[1]
    banner(missing)
    server.serve_forever()
