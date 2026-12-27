"""Sets the App Store's panels: a headline in the sky, a framed screen on the water, one thing lifted out of it.

    python3 scripts/store/compose.py --shots DIR --lakes DIR --out DIR [--lang en-US]… [DEVICE[/PANEL]…]

`marketing/store/panels.json` says what stands on each panel, `marketing/store/captions/LANG.json` what it says. SHOTS
holds the screens as `LANG/DEVICE/NAME.png`, LAKES what `lake.py` drew. Bezels come from the `frames` command. Every
picture is scaled once, before the browser sees it, and set down pixel for pixel. The panels go to OUT/DEVICE/LANG/ID.png
without an alpha channel, at the size the store asks for.
"""

import argparse
import contextlib
import functools
import hashlib
import http.server
import json
import pathlib
import shutil
import subprocess
import tempfile
import threading
import typing

import numpy as np
from layout import STORE, Panel, merged, panels
from PIL import Image, ImageDraw, ImageFilter
from playwright.sync_api import sync_playwright
from scipy import ndimage

ENGLISH = "en-US"
HUSH = 26
POINTS = {"iphone": 3, "duo": 3, "ipad": 2, "mac": 2}
SCRIPTS = {"ja": "ja", "ko": "ko", "zh-Hans": "zh-Hans", "zh-Hant": "zh-Hant"}


class Files(http.server.SimpleHTTPRequestHandler):
    """Hands the page its pictures and its typeface."""

    def log_message(self, *_):
        pass


class Bench:
    """Frames, scales and cuts pictures, each of them once."""

    def __init__(self, folder: pathlib.Path):
        self.folder = folder
        self.framed: dict[str, pathlib.Path] = {}
        self.bezels: dict[tuple, tuple[int, int]] = {}

    def healed(self, shot: pathlib.Path, wall: pathlib.Path, rect: list[int]) -> pathlib.Path:
        """The screen with what stood in one part of it gone, and the wallpaper that was behind it there."""
        made = self.folder / f"healed-{hashlib.sha256(shot.read_bytes() + str(rect).encode()).hexdigest()[:16]}.png"
        if not made.exists():
            x, y, width, height = rect
            whole = Image.open(shot).convert("RGB")
            behind = Image.open(wall).convert("RGB").resize(whole.size, Image.LANCZOS)
            whole.paste(behind.crop((x, y, x + width, y + height)), (x, y))
            whole.save(made, compress_level=1)
        return made

    def hushed(self, shot: pathlib.Path, rects: list[list[int]]) -> pathlib.Path:
        """The screen out of focus where something was lifted from it, so that nothing is read twice, or where half a line
        would look out between two cards."""
        if not rects:
            return shot
        made = self.folder / f"hushed-{hashlib.sha256(shot.read_bytes() + str(rects).encode()).hexdigest()[:16]}.png"
        if not made.exists():
            whole = Image.open(shot).convert("RGB")
            for x, y, width, height in rects:
                box = (max(0, x - HUSH), max(0, y - HUSH), min(whole.width, x + width + HUSH), min(whole.height, y + height + HUSH))
                part = whole.crop(box)
                veil = Image.new("L", part.size, 0)
                ImageDraw.Draw(veil).rectangle([x - box[0], y - box[1], x + width - box[0], y + height - box[1]], fill=255)
                whole.paste(part.filter(ImageFilter.GaussianBlur(HUSH)), box[:2], veil.filter(ImageFilter.GaussianBlur(3)))
            whole.save(made, compress_level=1)
        return made

    def wiped(self, shot: pathlib.Path, lines: list[list[int]]) -> pathlib.Path:
        """The screen without these lines of text: where one stood, the ground above it runs into the ground below."""
        if not lines:
            return shot
        made = self.folder / f"wiped-{hashlib.sha256(shot.read_bytes() + str(lines).encode()).hexdigest()[:16]}.png"
        if not made.exists():
            whole = np.asarray(Image.open(shot).convert("RGB"), np.float32).copy()
            for x, y, width, height in lines:
                x, y, right, below = max(0, x), max(1, y), min(whole.shape[1], x + width), min(len(whole) - 1, y + height)
                ends = [ndimage.median_filter(whole[row, x:right], (61, 1), mode="nearest") for row in (y - 1, below)]
                part = np.linspace(0, 1, below - y + 2)[1:-1, None, None]
                whole[y:below, x:right] = ends[0] * (1 - part) + ends[1] * part
            Image.fromarray(whole.round().astype(np.uint8)).save(made, compress_level=1)
        return made

    def frame(self, shot: pathlib.Path, colour: str, device: str | None) -> pathlib.Path:
        """The screen in its bezel, as large as it was taken."""
        key = hashlib.sha256(shot.read_bytes() + f"{colour}{device}".encode()).hexdigest()[:20]
        if key not in self.framed:
            made = self.folder / f"framed-{key}"
            told = subprocess.run(
                ["frames", "--json", *(["-c", colour] if colour else []), *(["-d", device] if device else []),
                 "-o", str(made), str(shot)], check=True, capture_output=True, text=True)
            self.framed[key] = pathlib.Path(json.loads(told.stdout)["output"])
        return self.framed[key]

    def bezel(self, shot: pathlib.Path, colour: str, device: str | None) -> tuple[int, int]:
        """How large a screen of this size is with its bezel around it."""
        key = (Image.open(shot).size, colour, device)
        if key not in self.bezels:
            self.bezels[key] = Image.open(self.frame(shot, colour, device)).size
        return self.bezels[key]

    def scaled(self, picture: pathlib.Path, width: int) -> tuple[str, int]:
        """The picture at this width, and how tall that makes it."""
        made = self.folder / f"{picture.stem}-{hashlib.sha256(str(picture).encode()).hexdigest()[:8]}-{width}.png"
        if not made.exists():
            whole = Image.open(picture).convert("RGBA")
            size = (width, round(whole.height * width / whole.width))
            whole.convert("RGBa").resize(size, Image.LANCZOS, reducing_gap=3).convert("RGBA").save(made, compress_level=1)
        return made.name, Image.open(made).height

    def cut(self, picture: pathlib.Path, rect: list[float], scale: float, pad: list[int]) -> tuple[str, int, int]:
        """One part of the screen at this scale, with this much of its own ground added above and below, left and right."""
        x, y, width, height = rect
        size = (round(width * scale), round(height * scale))
        key = hashlib.sha256(f"{picture}{rect}{scale}{pad}".encode()).hexdigest()[:16]
        made = self.folder / f"cut-{key}.png"
        if not made.exists():
            whole = Image.open(picture).convert("RGB")
            part = whole.resize(size, Image.LANCZOS, box=(x, y, x + width, y + height))
            if any(pad):
                card = Image.new("RGB", (part.width + 2 * pad[1], part.height + 2 * pad[0]), whole.getpixel((x + 1, y + 1)))
                card.paste(part, (pad[1], pad[0]))
                part = card
            part.save(made, compress_level=1)
        return made.name, *Image.open(made).size


class Card:
    """A card on a screen: its four edges, and how each of them is found again on the same screen in another language."""

    NEAR = 16
    BESIDE = 6
    ALIKE = 6
    LINE = 24
    GAP = 11

    def __init__(self, picture: pathlib.Path):
        self.light = np.asarray(Image.open(picture).convert("RGB"), np.float32)

    def measured(self, rect: list[int]) -> list[int]:
        """The edges to the pixel, where they are known to within a few: an edge is a step that nearly the whole side
        takes at once, which no line of text does."""
        return self.bounds(rect, self.step)

    def like(self, other: "Card", rect: list[int], reach: int) -> list[int]:
        """The edges that look as they do in the other picture, each the nearest to where it is there: a stronger line
        close by is some other card's, or lies inside this one."""
        sides: list[np.ndarray] = []
        other.bounds(rect, lambda at, lanes, outward: sides.append(self.beside(at, lanes)) or at)
        known = iter(sides)
        return self.bounds(rect, lambda at, lanes, outward: self.same(at, lanes, reach, next(known)))

    def bounds(self, rect: list[int], edge) -> list[int]:
        """The four edges, the upright ones looked for between the level ones."""
        x, y, width, height = rect
        across = self.light[:, x + width // 5:x + width * 4 // 5]
        top, bottom = edge(y, across, -1), edge(y + height, across, 1)
        down = self.light[top + (bottom - top) // 4:top + (bottom - top) * 3 // 4].transpose(1, 0, 2)
        left, right = edge(x, down, -1), edge(x + width, down, 1)
        return [left, top, right - left, bottom - top]

    def crossed(self, y: int, left: float, right: float, point: int) -> list[tuple[int, int, int, int]]:
        """The lines of text that a level edge from `left` to `right` at `y` runs through, as left, top, right and bottom.
        `point` is how many pixels the screen has to a point."""
        low, high = max(0, y - self.LINE * point * 3), min(len(self.light), y + self.LINE * point * 3)
        if not low < y < high:
            return []
        ink = np.abs(np.diff(self.light[low:high], axis=1)).sum(-1) > 45
        return [(begins, low + top, ends, low + bottom) for begins, top, ends, bottom in self.lines(ink, point)
                if low + top < y < low + bottom and min(ends, right) - max(begins, left) > bottom - top]

    def clear(self, y: int, left: float, right: float, inward: int, point: int) -> int:
        """The first level from `y` inward (1 down, -1 up) that runs through no line of text."""
        met = self.crossed(y, left, right, point)
        if not met:
            return y
        return max(bottom for *_, bottom in met) + point if inward > 0 else min(top for _, top, *_ in met) - point

    def sliced(self, y: int, left: float, right: float, hidden: int, point: int) -> list[list[int]]:
        """The lines of text that the level edge of another card, from `left` to `right` at `y`, would cut in two when the
        card covers what is on its `hidden` side (1 below the edge, -1 above it): each as far as it runs along the edge,
        or whole when hardly a word of it stands beside the card. What is as short as an icon, or only grazed, goes with a
        line that is cut in the same row."""
        met = self.crossed(y, left, right, point)
        long = [(top, bottom) for begins, top, ends, bottom in met
                if ends - begins > 2.4 * (bottom - top) and (bottom - y if hidden > 0 else y - top) > 4]
        found = []
        for begins, top, ends, bottom in met:
            tall = bottom - top
            if any(above - tall / 3 < top and bottom < below + tall / 3 for above, below in long):
                first = begins if left - begins < 2 * tall else max(begins, left)
                last = ends if ends - right < 2 * tall else min(ends, right)
                found.append([int(first) - point, top - 2, int(last - first) + 2 * point, tall + 4])
        return found

    def lines(self, ink: np.ndarray, point: int) -> list[tuple[int, int, int, int]]:
        """The lines of text among these pixels, as left, top, right and bottom. What is taller than a line is a picture
        or the side of a card, what is no wider than it is tall an icon, and what is as much gap as ink a row of icons:
        all of them may well stand half behind a card."""
        tall = self.LINE * point
        ink = ink & ~ndimage.binary_dilation(ndimage.binary_opening(ink, np.ones((tall, 1))), np.ones((1, 3)))
        near = ndimage.binary_dilation(ink, np.ones((point * 2 + 1, point * 2 + 1)))
        letters, _ = ndimage.label(near)
        for index, (rows, _) in enumerate(ndimage.find_objects(letters), 1):
            if rows.stop - rows.start > tall + 2 * point:
                ink, near = ink & (letters != index), near & (letters != index)
        words, _ = ndimage.label(ndimage.binary_dilation(ink, np.ones((point * 2 + 1, self.GAP * point))))
        found = []
        for index, (rows, columns) in enumerate(ndimage.find_objects(words), 1):
            own = words[rows, columns] == index
            across, down = (np.flatnonzero((own & ink[rows, columns]).any(axis)) for axis in (0, 1))
            wide, high = int(across[-1] - across[0]) + 2, int(down[-1] - down[0]) + 1
            if 1.3 * high < wide and high <= tall and (own & near[rows, columns]).any(0).sum() > 0.72 * wide:
                left, top = columns.start + int(across[0]), rows.start + int(down[0])
                found.append((left, top, left + wide, top + high))
        return found

    def beside(self, at: int, lanes: np.ndarray) -> np.ndarray:
        """The colours met on the way across an edge, a few pixels before it and after."""
        rows = np.clip(np.arange(at - self.BESIDE, at + self.BESIDE), 0, len(lanes) - 1)
        return np.median(lanes[rows], axis=1)

    def same(self, at: int, lanes: np.ndarray, reach: int, sought: np.ndarray) -> int:
        """The nearest place where these colours are met in this order, looked for farther off when nothing is like them
        within `reach`."""
        best = at
        for far in (reach, reach * 3):
            places = np.arange(max(self.BESIDE, at - far), min(len(lanes) - self.BESIDE, at + far) + 1)
            if not len(places):
                break
            apart = [np.abs(self.beside(k, lanes) - sought).sum(-1).mean() + 0.02 * abs(k - at) for k in places]
            best = int(places[int(np.argmin(apart))])
            if min(apart) < self.ALIKE:
                break
        return best

    def step(self, at: int, lanes: np.ndarray, outward: int) -> int:
        """The strongest step across `lanes` near `at`, or the outermost one of a double line."""
        low, high = max(1, at - self.NEAR), min(len(lanes) - 1, at + self.NEAR)
        steps = np.array([np.median(np.abs(lanes[k] - lanes[k - 1]).sum(-1)) for k in range(low, high)])
        if not len(steps) or steps.max() < 6:
            return at
        strong = np.flatnonzero(steps > steps.max() * 0.55)
        near = strong[np.abs(strong - int(steps.argmax())) < 8]
        return low + int(near.min() if outward < 0 else near.max())


def tongue(lang: str) -> str:
    """What the page's `lang` is for a store's language."""
    return SCRIPTS.get(lang, lang)


def flat(lang: str, text: str) -> str:
    """The same words in one row, where a tall panel would set them in two."""
    return text.replace("\n", "" if SCRIPTS.get(lang, "ko") != "ko" else " ")


def said(lang: str) -> dict:
    """What the panels say in a language."""
    return json.loads((STORE / f"captions/{lang}.json").read_text())


class Setter:
    """Puts one panel after another together in a page."""

    def __init__(self, page, bench: Bench, shots: pathlib.Path, lakes: pathlib.Path, out: pathlib.Path):
        self.page, self.bench, self.shots, self.lakes, self.out = page, bench, shots, lakes, out
        self.sizes: dict[tuple, int] = {}

    def shot(self, lang: str, device: str, name: str) -> pathlib.Path:
        """The screen in this language, or in English where it is the same in all of them. `iphone/ask` is a screen of a
        device other than the panel's own."""
        told = name if "/" in name else f"{device}/{name}"
        for one in (lang, ENGLISH):
            if (found := self.shots / one / f"{told}.png").exists():
                return found
        raise FileNotFoundError(f"{lang}/{told}.png")

    def size(self, lang: str, panel: Panel, told: dict) -> int:
        """The one size every headline fits in, on this device's panels of the same shape."""
        shape, words = panel.told.get("shape"), panel.told["words"]
        key = (lang, panel.device, shape)
        if key not in self.sizes:
            headlines = [told[one.told["says"]]["headline"] for one in panels() if one.device == panel.device and one.told.get("shape") == shape]
            self.sizes[key] = self.page.evaluate("(told) => window.fit(told)", {
                "lang": tongue(lang), "headlines": [flat(lang, one) for one in headlines] if words.get("flat") else headlines,
                "width": words["width"], "most": words.get("most", 2), "max": words["max"], "min": words.get("min", 60)})
        return self.sizes[key]

    def lifted(self, lang: str, panel: Panel, stood: dict, lift: dict) -> tuple[pathlib.Path, list[int], dict]:
        """What is lifted out of a screen: the picture it is in, where it is there, and how it is set down."""
        lift = merged(panel.told.get("lift"), lift, (lift.get("in") or {}).get(lang))
        name = lift.get("shot", stood["shot"])
        source = STORE / "props" / lift["file"].format(lang=lang) if "file" in lift else self.shot(lang, panel.device, name)
        rect = self.found(lang, panel.device, name, lift["rect"], lift["snap"]) if "snap" in lift else lift["rect"]
        if "with" in lift:
            upper, lower = self.down(lang, panel.device, name, lift["with"])
            upper = self.down(lang, panel.device, name, lift["below"])[1] if "below" in lift else upper
            rect = [rect[0], rect[1] + upper, rect[2], rect[3] + lower - upper]
        return source, rect, lift

    @staticmethod
    def around(rect: list[int], lift: dict, under: Card, point: int) -> list[int]:
        """The part of the screen a card was lifted from, and as much above and below it as the card's edges would run
        through, to where no line of text is cut."""
        above, below = lift.get("around", (0, 0))
        left, right = rect[0], rect[0] + rect[2]
        top = under.clear(rect[1] - above, left, right, 1, point) if above else rect[1]
        bottom = under.clear(rect[1] + rect[3] + below, left, right, -1, point) if below else rect[1] + rect[3]
        return [left, top, rect[2], bottom - top]

    def down(self, lang: str, device: str, name: str, card: list[int]) -> tuple[int, int]:
        """How much lower a card begins and ends in this language than in English, where longer words take more rows."""
        here, there = self.found(lang, device, name, card, 300), self.found(ENGLISH, device, name, card, 0)
        return here[1] - there[1], here[1] + here[3] - there[1] - there[3]

    def emptied(self, lang: str, device: str, stood: dict) -> list[list[int]]:
        """The parts of a screen that hold nothing (`wipe`). Those that begin below a card (`under`) begin as much lower as
        the card ends in this language."""
        lower = self.down(lang, device, stood["shot"], stood["under"])[1] if "under" in stood else 0
        return [[x, y + lower, width, height - lower] for x, y, width, height in stood.get("wipe", [])]

    def whole(self, lang: str, device: str, name: str, top: int, lift: dict) -> float:
        """The scale of a card that begins at `top` on its screen and shows one of its parts whole, above a level on the
        panel: longer words push that part lower, and then the card gets smaller."""
        _, y, _, height = self.found(lang, device, name, lift["keeps"]["rect"], 300)
        return min(lift.get("scale", 1), (lift["keeps"]["above"] - lift["top"]) / (y + height - top))

    def found(self, lang: str, device: str, name: str, rect: list[int], reach: int) -> list[int]:
        """Where a card stands in this language. `rect` is where it is in English, give or take a few pixels."""
        there = self.shot(ENGLISH, device, name)
        first = Card(there)
        known = first.measured(rect)
        here = self.shot(lang, device, name)
        return known if here == there else Card(here).like(first, known, reach)

    def stand(self, lang: str, panel: Panel, stood: dict) -> tuple[dict, list[dict], list[list[int]], list[list[int]]]:
        """How a device stands on a panel: what its numbers are, the cards lifted out of it, each cut and with its place,
        the parts of its screen that are out of focus behind them, and the lines of text that go."""
        stood = merged(panel.told.get("device"), stood)
        shot, colour, frame = self.shot(lang, panel.device, stood["shot"]), stood.setdefault("colour", "Black"), stood.get("frame")
        bezel, screen = self.bench.bezel(shot, colour, frame), Image.open(shot).size
        scale = stood["width"] / bezel[0]
        inset = stood.get("inset") or [(bezel[0] - screen[0]) / 2, (bezel[1] - screen[1]) / 2]
        cards, quiet, gone, under = [], list(stood.get("hush", [])), self.emptied(lang, panel.device, stood), Card(shot)
        point = POINTS[shot.parent.name]
        for source, rect, lift in (self.lifted(lang, panel, stood, lift) for lift in stood.get("lifts", [])):
            x, y, w, h = rect
            moved = self.down(lang, panel.device, stood["shot"], lift["follow"])[0] * scale if "follow" in lift else 0
            full = lift.get("scale", 1)
            grown = self.whole(lang, panel.device, stood["shot"], y, lift) if "keeps" in lift else full - (max(0, moved) / h if lift.get("gives") else 0)
            cut, wide, high = self.bench.cut(source, rect, grown, lift.get("pad", [0, 0]))
            middle = (stood["left"] + (inset[0] + x + w / 2) * scale, stood["top"] + (inset[1] + y + h / 2) * scale)
            aside = (full - grown) * w / 2 if "keeps" in lift else 0
            left, top = round(lift["left"] + aside if "left" in lift else middle[0] - wide / 2), round(lift.get("top", middle[1] - high / 2 + lift.get("down", 0)) + moved)
            if lift.get("covers"):
                left = max(left, round(middle[0] + w * scale / 2 + lift["covers"] - wide))
            cards.append({
                "src": f"/bench/{cut}", "width": wide, "height": high, "left": left, "top": top,
                "round": round(lift.get("round", 40) * grown), "rim": lift.get("rim"), "shadow": lift.get("shadow")})
            if source == shot and lift.get("hush", True):
                quiet.append(self.around(rect, lift, under, point))
            if not frame:
                sides = [(one - stood["left"]) / scale - inset[0] for one in (left, left + wide)]
                for one, hidden in ((top, 1), (top + high, -1)):
                    gone += under.sliced(int((one - stood["top"]) / scale - inset[1]), *sides, hidden, point)
        return stood, cards, quiet, gone

    def laid(self, lang: str, panel: Panel, told: dict) -> dict:
        """Everything the page needs to set one panel, with every picture of it made."""
        words = panel.told.get("words", {})
        devices, lifts = [], []
        for one in panel.told.get("devices", []):
            stood, cards, quiet, gone = self.stand(lang, panel, one)
            shot, heal = self.shot(lang, panel.device, stood["shot"]), stood.get("heal")
            clear = self.bench.healed(shot, STORE / "props" / heal["wall"], heal["rect"]) if heal else shot
            framed = self.bench.frame(self.bench.hushed(self.bench.wiped(clear, gone), quiet), stood["colour"], stood.get("frame"))
            name, _ = self.bench.scaled(framed, stood["width"])
            devices.append({"src": f"/bench/{name}", "left": stood["left"], "top": stood["top"], "width": stood["width"], "shadow": stood.get("shadow")})
            lifts += cards
        caption = told.get(panel.told.get("says"), {})
        caption = caption if panel.told.get("line", True) else {"headline": caption["headline"]}
        caption = {part: flat(lang, text) for part, text in caption.items()} if words.get("flat") else caption
        return {
            "lang": tongue(lang), "size": panel.told["size"], "day": panel.told.get("day", False),
            "back": f"/lakes/{panel.name}.png", "headline": caption.get("headline"), "line": caption.get("line"),
            "words": {**words, "size": self.size(lang, panel, told) if caption else 0},
            "haze": panel.told.get("haze"), "glows": panel.told.get("glows", []), "devices": devices, "lifts": lifts,
            "signs": [{**sign, "text": told.get("signs", {}).get(sign["text"], sign["text"])} for sign in panel.told.get("signs", [])]}

    def panel(self, lang: str, panel: Panel, told: dict):
        """Sets one panel and keeps it."""
        laid = self.laid(lang, panel, told)
        width, height = laid["size"]
        self.page.set_viewport_size({"width": width, "height": height})
        found = self.page.evaluate("(told) => window.compose(told)", laid)
        out = self.out / panel.device / lang / f"{panel.id}.png"
        out.parent.mkdir(parents=True, exist_ok=True)
        with tempfile.NamedTemporaryFile(suffix=".png") as raw:
            self.page.screenshot(path=raw.name)
            Image.open(raw.name).convert("RGB").save(out, optimize=False, compress_level=6)
        first = min((stood["top"] for stood in laid["devices"] if stood["left"] < found.get("right", 0)), default=height)
        note = "  WORDS TOUCH THE DEVICE" if found.get("bottom", 0) > first else ""
        note += f"  THE LINE UNDER THEM TAKES {found['under']} ROWS" if found.get("under", 0) > 2 else ""
        print(f"{out}  {found.get('rows', 0)} rows at {self.sizes.get((lang, panel.device, panel.told.get('shape')))} px{note}", flush=True)


@contextlib.contextmanager
def setting(shots: pathlib.Path, lakes: pathlib.Path, out: pathlib.Path) -> typing.Iterator[Setter]:
    """Somebody who sets panels, with the page they are set in and the folder their pictures are served from."""
    with tempfile.TemporaryDirectory(dir=out.parent if out.parent.exists() else None) as folder, sync_playwright() as play:
        root = pathlib.Path(folder)
        (root / "bench").mkdir()
        (root / "lakes").symlink_to(lakes.resolve())
        (root / "fonts").symlink_to(STORE / "fonts")
        shutil.copy(pathlib.Path(__file__).with_name("panel.html"), root / "index.html")
        server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), functools.partial(Files, directory=folder))
        threading.Thread(target=server.serve_forever, daemon=True).start()
        chrome = play.chromium.launch(channel="chromium", headless=True)
        page = chrome.new_page()
        page.goto(f"http://127.0.0.1:{server.server_address[1]}/")
        yield Setter(page, Bench(root / "bench"), shots, lakes, out)
        chrome.close()


def main():
    """Reads what was asked for and sets it, one language after another."""
    ask = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ask.add_argument("--shots", type=pathlib.Path, required=True)
    ask.add_argument("--lakes", type=pathlib.Path, required=True)
    ask.add_argument("--out", type=pathlib.Path, required=True)
    ask.add_argument("--lang", action="append")
    ask.add_argument("names", nargs="*")
    told = ask.parse_args()
    langs = told.lang or sorted(p.stem for p in (STORE / "captions").glob("*.json"))
    with setting(told.shots, told.lakes, told.out) as setter:
        for lang in langs:
            words = said(lang)
            for panel in panels():
                if panel.among(told.names):
                    setter.panel(lang, panel, words)


if __name__ == "__main__":
    main()
