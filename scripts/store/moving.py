"""Films what the App Store plays in place of a still picture: the lake from one night to the next, with the phone on it.

    python3 scripts/store/moving.py SITE --shots DIR --scratch DIR --out DIR [--lang en-US]… [--at SECONDS]… [NAME…]

`marketing/store/moving.json` says for every film which panel it begins and ends as, when each hour of the day comes, when
a light crosses the lake, when the day reaches the words, and how each part of the picture moves over it. The store plays
it round and round without a sound, so the last seconds run into the first ones and nothing jumps. The lake is drawn once,
by the landing page's own lake with a clock that is wound on by hand (SITE is `web/midgarcorp` in the Midgar monorepo),
and kept in SCRATCH as NAME.rgb until it is deleted. Each language is then set over it: OUT/LANG/NAME.mp4, or with --at
only the picture at that moment, OUT/LANG/NAME@SECONDS.jpg.
"""

import argparse
import functools
import http.server
import json
import math
import pathlib
import subprocess
import tempfile
import threading
import typing

import numpy as np
from compose import Setter, said, setting
from lake import GRAPHICS, bundle
from languages import LANGUAGES
from layout import STORE, Panel, merged, panels
from PIL import Image, ImageDraw, ImageFilter
from playwright.sync_api import sync_playwright

BLANK = {"back": None, "headline": None, "line": None, "haze": None, "glows": [], "signs": [], "devices": [], "lifts": []}

PAGE = """<!doctype html><style>html,body{margin:0;background:#000}canvas{display:block;width:WIDTHpx;height:HEIGHTpx}</style>
<canvas></canvas>
<script>
/// The page's clock, its frames and its chances, all of them wound on by hand, so that every film of the lake is the same.
let now = 0, due = [], last = 0, seed = 47;
performance.now = () => now;
window.requestAnimationFrame = (draw) => (due.push([++last, draw]), last);
window.cancelAnimationFrame = (gone) => { due = due.filter(([number]) => number !== gone); };
Math.random = () => (seed = seed * 48271 % 2147483647) / 2147483647;
const pass = (ms) => { now += ms; const waiting = due; due = []; for (const [, draw] of waiting) draw(now); };
</script>
<script type="module">
import { openLake } from '/lake.js';

/// How far along the way between two hours is. The lake eases what it is told by itself, which is undone where the day
/// goes on without a stop.
const ways = { leave: (k) => k * k, even: (k) => k, arrive: (k) => 1 - (1 - k) ** 2 };
const plain = (k) => 0.5 - Math.sin(Math.asin(1 - 2 * k) / 3);

/// Hangs the pictures of these hours. A lake at rest takes them at once, and one that runs waits for a frame to do it in.
const ready = async (lake, hours) => {
  lake.rest(true);
  await Promise.all(hours.map(({ view }) => lake.ready(view)));
  lake.rest(false);
};

/// Draws the lake from `from` to `until`, twice for each frame of the film, for the lake takes a slow clock for a slow
/// computer, and sends every second drawing home. What was sent is let go of by hand, for the browser counts it as nothing.
const film = async ({ rate, from, until, hours, lights, phone }) => {
  const canvas = document.querySelector('canvas');
  const lake = await openLake(canvas, {
    window: { width: WIDTH, height: HEIGHT, tall: HEIGHT, ratio: 1 }, first: hours[0].view, files: { base: '/stage', revisions: {} }, anyway: true, clock: CLOCK,
  });
  const gl = canvas.getContext('webgl2');
  const pane = { ...phone, shine: 0 };
  const waiting = [...lights];
  let bytes, hour = -1;
  for (let n = 1; n <= (until - from) * rate * 2; n += 1) {
    const at = from + n / rate / 2;
    const next = Math.max(0, hours.findLastIndex((one) => one.at <= at));
    const a = hours[next], b = hours[next + 1] ?? a;
    if (next !== hour) await ready(lake, [a, b]);
    hour = next;
    const part = b === a ? 0 : Math.min(1, Math.max(0, (at - a.at) / (b.at - a.at)));
    lake.look({ from: a.view, to: b.view, part: a.way ? plain(ways[a.way](part)) : part, pane });
    while (waiting.length && waiting[0][0] <= at) lake.send(waiting.shift()[1] === 'back');
    pass(500 / rate);
    if (n % 2) continue;
    bytes ??= new Uint8Array(canvas.width * canvas.height * 4);
    gl.readPixels(0, 0, canvas.width, canvas.height, gl.RGBA, gl.UNSIGNED_BYTE, bytes);
    await fetch('/frame', { method: 'POST', body: bytes });
    if (n % 16 === 0) window.gc();
  }
};
let wrong = '';
try { await film(await (await fetch('/film.json')).json()); } catch (error) { wrong = String(error.stack ?? error); }
await fetch('/over', { method: 'POST', body: wrong });
</script>"""


class Lake(http.server.SimpleHTTPRequestHandler):
    """Hands out the lake and takes its frames, which come upside down and with a fourth channel."""

    extensions_map = {**http.server.SimpleHTTPRequestHandler.extensions_map, ".avif": "image/avif"}
    keeps: typing.ClassVar[typing.BinaryIO]
    size: typing.ClassVar[tuple[int, int]]
    over: typing.ClassVar[threading.Event]
    wrong: typing.ClassVar[str]

    def do_POST(self):
        """Keeps one frame, or hears that there are no more and whether something went wrong."""
        told = self.rfile.read(int(self.headers["Content-Length"] or 0))
        if self.path == "/over":
            Lake.wrong = told.decode()
            self.over.set()
        else:
            width, height = self.size
            self.keeps.write(np.frombuffer(told, np.uint8).reshape(height, width, 4)[::-1, :, :3].tobytes())
        self.send_response(204)
        self.end_headers()

    def log_message(self, *_):
        pass


class Layer(typing.NamedTuple):
    """One part of the picture: its colours times how much of them there is, that much, and where it stands."""

    colours: np.ndarray
    cover: np.ndarray
    left: int
    top: int


def level(keys: list | None, at: float, otherwise: float) -> float:
    """What a number is at a moment, easing from one of its keys to the next."""
    if not keys:
        return otherwise
    before = [key for key in keys if key[0] <= at]
    after = [key for key in keys if key[0] > at]
    if not before or not after:
        return (before[-1:] or after[:1])[0][1]
    (began, a), (ends, b) = before[-1], after[0]
    part = (at - began) / (ends - began)
    return a + (b - a) * part * part * (3 - 2 * part)


def lake(site: pathlib.Path, film: dict, panel: Panel, out: pathlib.Path):
    """Draws the lake for every frame of a film, and for as long before the first as the end takes to run into it. The
    browser draws by itself, for whatever drives one keeps a copy of all it sends, and a film sends ten gigabytes."""
    width, height = film["size"]
    shrunk = width / panel.told["size"][0]
    x, y, wide, high = (side * shrunk for side in film["phone"])
    hours = [{"at": one["at"], "way": one.get("way"), "view": merged(panel.told["lake"], {k: v for k, v in one.items() if k not in ("at", "way")})} for one in film["hours"]]
    with sync_playwright() as play:
        browser = play.chromium.executable_path
    with tempfile.TemporaryDirectory() as folder, out.with_suffix(".part").open("wb") as keeps:
        root = pathlib.Path(folder)
        bundle(site, root / "lake.js")
        (root / "index.html").write_text(PAGE.replace("CLOCK", str(film["clock"])).replace("WIDTH", str(width)).replace("HEIGHT", str(height)))
        (root / "film.json").write_text(json.dumps({
            "rate": film["rate"], "from": -film["melts"], "until": film["length"], "hours": hours, "lights": film["lights"],
            "phone": {"x": x, "y": y, "width": wide, "height": high}}))
        (root / "stage").symlink_to(site / "public/screenshots/tailscode/stage")
        Lake.keeps, Lake.size, Lake.over = keeps, (width, height), threading.Event()
        server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), functools.partial(Lake, directory=folder))
        threading.Thread(target=server.serve_forever, daemon=True).start()
        chrome = subprocess.Popen(
            [browser, "--headless=new", *GRAPHICS, "--no-first-run", "--hide-scrollbars", "--force-device-scale-factor=1", "--js-flags=--expose-gc",
             f"--window-size={width},{height}", f"--user-data-dir={root / 'profile'}", f"http://127.0.0.1:{server.server_address[1]}/"],
            stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        while not Lake.over.wait(5) and chrome.poll() is None:
            pass
        drawn = Lake.over.is_set()
        chrome.terminate()
        chrome.wait()
        server.shutdown()
        if not drawn or Lake.wrong:
            raise RuntimeError(Lake.wrong if drawn else "the browser went away before the lake was drawn")
    out.with_suffix(".part").rename(out)


class Painter:
    """Makes the parts of a film's picture in one language."""

    def __init__(self, setter: Setter, film: dict, panel: Panel, lang: str):
        self.setter, self.film, self.panel, self.lang = setter, film, panel, lang
        self.shrunk = film["size"][0] / panel.told["size"][0]
        first = panel.told["devices"][0]
        self.screens = {
            name: setter.laid(lang, Panel(panel.device, panel.id, merged(panel.told, {"devices": [merged(first, told)]})), said(lang))
            for name, told in film["screens"].items()}
        self.first = next(iter(self.screens.values()))

    def drawn(self, laid: dict) -> Layer:
        """One part set in the page by itself, at the film's size, cut to what there is of it."""
        width, height = laid["size"]
        self.setter.page.set_viewport_size({"width": width, "height": height})
        self.setter.page.evaluate("(told) => window.compose(told)", laid)
        with tempfile.NamedTemporaryFile(suffix=".png") as raw:
            self.setter.page.screenshot(path=raw.name, omit_background=True)
            whole = Image.open(raw.name).convert("RGBA").convert("RGBa").resize(self.film["size"], Image.LANCZOS)
        return self.kept(whole)

    @staticmethod
    def kept(whole: Image.Image) -> Layer:
        """The part of a picture that holds something."""
        box = whole.getchannel("a").getbbox()
        pixels = np.asarray(whole.crop(box), np.float32)
        return Layer(pixels[..., :3], pixels[..., 3:] / 255, box[0], box[1])

    def asleep(self) -> dict:
        """The phone with its screen dark."""
        laid = self.first
        shot = self.setter.shot(self.lang, "creative", self.panel.told["devices"][0]["shot"])
        dark = self.setter.bench.folder / "asleep.png"
        Image.new("RGB", Image.open(shot).size).save(dark)
        framed = self.setter.bench.frame(dark, "Black", None)
        device = laid["devices"][0]
        name, _ = self.setter.bench.scaled(framed, device["width"])
        return {**laid, **BLANK, "devices": [{**device, "src": f"/bench/{name}"}]}

    def mark(self, laid: dict, card: dict, part: str) -> Layer:
        """What a finger leaves on the upper row of a menu: the row lit up, or the finger itself."""
        left, top, wide, high = (card[side] * self.shrunk for side in ("left", "top", "width", "height"))
        whole = Image.new("RGBA", self.film["size"], (255, 255, 255, 0))
        fine = 4
        row = [left + wide * 0.035, top + high * 0.075, left + wide * 0.965, top + high * 0.5]
        if part == "press":
            box, round_, fill, edge = row, high * 0.2, 40, None
        else:
            x, y, r = left + wide * 0.62, top + high * 0.3, high * 0.17
            box, round_, fill, edge = [x - r, y - r, x + r, y + r], r, 96, 230
        size = (math.ceil(box[2] - box[0]) + 24, math.ceil(box[3] - box[1]) + 24)
        big = Image.new("L", (size[0] * fine, size[1] * fine), 0)
        ImageDraw.Draw(big).rounded_rectangle(
            [12 * fine, 12 * fine, 12 * fine + (box[2] - box[0]) * fine, 12 * fine + (box[3] - box[1]) * fine], round_ * fine, fill=fill, outline=edge, width=3 * fine)
        spot = Image.new("RGBA", size, (255, 255, 255, 0))
        spot.putalpha(big.resize(size, Image.LANCZOS))
        if edge:
            shade = Image.new("RGBA", size, (4, 6, 24, 0))
            shade.putalpha(big.resize(size, Image.LANCZOS).filter(ImageFilter.GaussianBlur(5)).point(lambda k: k // 2))
            spot = Image.alpha_composite(shade, spot)
        whole.paste(spot, (round(box[0]) - 12, round(box[1]) - 12))
        return self.kept(whole.convert("RGBa"))

    def layer(self, told: dict) -> Layer:
        """The part a line of the plan names."""
        laid = self.screens.get(told.get("screen"), self.first)
        match told["part"]:
            case "words":
                return self.drawn({**laid, **BLANK, "headline": laid["headline"], "line": laid["line"], "day": told["day"]})
            case "haze":
                return self.drawn({**laid, **BLANK, "haze": laid["haze"]})
            case "signs":
                return self.drawn({**laid, **BLANK, "signs": laid["signs"]})
            case "phone" if told["screen"] == "asleep":
                return self.drawn(self.asleep())
            case "phone":
                return self.drawn({**laid, **BLANK, "devices": [{**one, "shadow": None} for one in laid["devices"]]})
            case "card":
                return self.drawn({**laid, **BLANK, "lifts": [laid["lifts"][told["card"]]]})
            case part:
                return self.mark(laid, laid["lifts"][told["card"]], part)


def moved(layer: Layer, scale: float, down: float) -> Layer:
    """A part grown or shrunk about its own middle, and pushed down."""
    if scale == 1 and down == 0:
        return layer
    high, wide = layer.cover.shape[:2]
    room = math.ceil(max(wide, high) * max(scale - 1, 0) / 2) + 2
    below = math.floor(down)
    packed = np.concatenate([layer.colours, layer.cover * 255], axis=2).round().astype(np.uint8)
    x, y = wide / 2, high / 2
    out = Image.fromarray(packed, "RGBA").transform(
        (wide + 2 * room, high + 2 * room), Image.AFFINE,
        (1 / scale, 0, x - (x + room) / scale, 0, 1 / scale, y - (y + room + down - below) / scale), Image.BICUBIC)
    pixels = np.asarray(out, np.float32)
    return Layer(pixels[..., :3], pixels[..., 3:] / 255, layer.left - room, layer.top - room + below)


def put(frame: np.ndarray, layer: Layer, opacity: float):
    """Lays a part over the picture."""
    high, wide = layer.cover.shape[:2]
    top, left = max(0, layer.top), max(0, layer.left)
    bottom, right = min(len(frame), layer.top + high), min(frame.shape[1], layer.left + wide)
    if opacity <= 0 or bottom <= top or right <= left:
        return
    own = (slice(top - layer.top, bottom - layer.top), slice(left - layer.left, right - layer.left))
    under = frame[top:bottom, left:right]
    under *= 1 - layer.cover[own] * opacity
    under += layer.colours[own] * opacity


def swept(size: int, reach: float, edge: float) -> np.ndarray:
    """How much of each row or column there is when something has come this far over them, with a soft edge."""
    across = (np.arange(size, dtype=np.float32) + 0.5) / size
    part = np.clip((reach * (1 + edge) - across) / edge, 0, 1)
    return part * part * (3 - 2 * part)


def daylit(layer: Layer, day: bool, reach: float) -> Layer:
    """The words in one of their two inks. The day comes to them from the left and goes back to the left, and there is ink
    on both sides of its edge, so they can be read all the while."""
    part = swept(layer.cover.shape[1], reach, 0.12)
    return masked(layer, (part if day else 1 - part)[None, :, None])


def masked(layer: Layer, share: np.ndarray) -> Layer:
    """Only this share of a part."""
    return Layer(layer.colours * share, layer.cover * share, layer.left, layer.top)


def picture(film: dict, water: np.ndarray, layers: list[tuple[dict, Layer]], n: int) -> np.ndarray:
    """One frame of a film: the lake, with the parts over it."""
    rate = film["rate"]
    before = round(film["melts"] * rate)
    whole = len(water) - before
    frame = water[before + n].astype(np.float32)
    if (left := whole - n) <= before:
        part = 1 - left / (before + 1)
        frame += (water[before - left].astype(np.float32) - frame) * part
    for told, layer in layers:
        opacity = level(told.get("opacity"), n / rate, 1)
        if opacity <= 0:
            continue
        if told["part"] == "words":
            layer = daylit(layer, told["day"], level(film.get("daylight"), n / rate, 0))
        if "unrolls" in told:
            layer = masked(layer, swept(layer.cover.shape[0], level(told["unrolls"], n / rate, 1), 0.05)[:, None, None])
        put(frame, moved(layer, level(told.get("scale"), n / rate, 1), level(told.get("down"), n / rate, 0)), opacity)
    return frame.round().clip(0, 255).astype(np.uint8)


def cut(film: dict, water: np.ndarray, layers: list[tuple[dict, Layer]], out: pathlib.Path):
    """Makes a film's frames one after another, and packs them. They are marked as the sRGB they are, for a player that has
    to guess shows them paler than the picture they begin as."""
    (width, height), rate = film["size"], film["rate"]
    packs = subprocess.Popen(
        ["ffmpeg", "-v", "error", "-y", "-f", "rawvideo", "-pix_fmt", "rgb24", "-s", f"{width}x{height}", "-r", str(rate), "-i", "-",
         "-vf", "scale=in_range=pc:out_range=tv:out_color_matrix=bt709:flags=lanczos+accurate_rnd+full_chroma_int,format=yuv420p,"
         "setparams=range=tv:colorspace=bt709:color_primaries=bt709:color_trc=iec61966-2-1",
         "-c:v", "libx264", "-preset", "slow", "-crf", str(film["crf"]), "-profile:v", "high", "-x264-params", "aq-mode=3:keyint=60",
         "-movflags", "+faststart", str(out)],
        stdin=subprocess.PIPE)
    for n in range(len(water) - round(film["melts"] * rate)):
        packs.stdin.write(picture(film, water, layers, n).tobytes())
    packs.stdin.close()
    if packs.wait():
        raise RuntimeError(f"ffmpeg would not pack {out}")


def main():
    """Draws the lakes that are not there yet, and makes every film asked for in every language asked for."""
    ask = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ask.add_argument("site", type=pathlib.Path)
    for name in ("shots", "scratch", "out"):
        ask.add_argument(f"--{name}", type=pathlib.Path, required=True)
    ask.add_argument("--lang", action="append")
    ask.add_argument("--at", action="append", type=float, help="only the picture at this second")
    ask.add_argument("names", nargs="*")
    told = ask.parse_args()
    told.scratch.mkdir(parents=True, exist_ok=True)
    films = {name: film for name, film in json.loads((STORE / "moving.json").read_text()).items() if not told.names or name in told.names}
    for name, film in films.items():
        panel = next(one for one in panels() if one.name == film["panel"])
        kept = told.scratch / f"{name}.rgb"
        if not kept.exists():
            lake(told.site.resolve(), film, panel, kept)
            print(kept, flush=True)
        water = np.memmap(kept, np.uint8, "r").reshape(-1, film["size"][1], film["size"][0], 3)
        with setting(told.shots, told.scratch, told.out) as setter:
            for lang in told.lang or LANGUAGES:
                painter = Painter(setter, film, panel, lang)
                layers = [(one, painter.layer(one)) for one in film["layers"]]
                made = told.out / lang / f"{name}.mp4"
                made.parent.mkdir(parents=True, exist_ok=True)
                for at in told.at or []:
                    Image.fromarray(picture(film, water, layers, round(at * film["rate"]))).save(made.with_name(f"{name}@{at:04.1f}.jpg"), quality=95)
                if not told.at:
                    cut(film, water, layers, made)
                    print(made, f"{made.stat().st_size / 1e6:.1f} MB", flush=True)


if __name__ == "__main__":
    main()
