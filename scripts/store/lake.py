"""Draws the lake behind the store's panels, with the very stage Tailscode's landing page draws it with.

    python3 scripts/store/lake.py SITE OUT [DEVICE[/PANEL]…]

SITE is the landing page's project (`web/midgarcorp` in the Midgar monorepo): its `src/lib/tailscode-stage.ts` draws
the water, the stars and the rain, and its `public/screenshots/tailscode/stage` holds the hours of the day. What each
panel looks at is in `marketing/store/panels.json`. One picture a panel goes to OUT/DEVICE/PANEL.png, and every language
is set on the same one. Needs a graphics card, and Playwright with its Chromium.
"""

import functools
import http.server
import pathlib
import subprocess
import sys
import tempfile
import threading

from layout import panels
from PIL import Image
from playwright.sync_api import sync_playwright

GRAPHICS = ["--use-angle=vulkan", "--enable-features=Vulkan", "--ignore-gpu-blocklist", "--enable-gpu"]

PAGE = """<!doctype html><style>html,body{margin:0;background:#000}canvas{display:block;width:100vw;height:100vh}</style>
<canvas data-anyway="1" data-clock="47"></canvas><script type="module">
import { startStage } from '/stage.js';
window.shoot = async (view) => {
  const stage = await startStage(document.querySelector('canvas'), (file) => '/stage/' + file, view);
  await stage.ready(view);
  stage.show(view, view, 0);
  await new Promise((done) => setTimeout(done, 500));
  stage.rest(true);
  await new Promise((done) => requestAnimationFrame(() => requestAnimationFrame(done)));
};
window.here = true;
</script>"""


class Files(http.server.SimpleHTTPRequestHandler):
    """Hands out the stage and its pictures."""

    extensions_map = {**http.server.SimpleHTTPRequestHandler.extensions_map, ".avif": "image/avif"}

    def log_message(self, *_):
        pass


def bundle(site: pathlib.Path, out: pathlib.Path):
    """The landing page's stage as one plain script."""
    subprocess.run(
        [site / "node_modules/.bin/esbuild", site / "src/lib/tailscode-stage.ts", "--bundle", "--format=esm",
         "--alias:@data=./src/data", f"--outfile={out}", "--log-level=error"], check=True, cwd=site)


def main(site: pathlib.Path, out: pathlib.Path, names: list[str]):
    """Draws one picture after another, each in a page of its own."""
    with tempfile.TemporaryDirectory() as folder, sync_playwright() as play:
        scratch = pathlib.Path(folder)
        bundle(site, scratch / "stage.js")
        (scratch / "index.html").write_text(PAGE)
        (scratch / "stage").symlink_to(site / "public/screenshots/tailscode/stage")
        server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), functools.partial(Files, directory=folder))
        threading.Thread(target=server.serve_forever, daemon=True).start()
        chrome = play.chromium.launch(channel="chromium", headless=True, args=GRAPHICS)
        for panel in (one for one in panels() if one.among(names)):
            width, height = panel.told["size"]
            page = chrome.new_page(viewport={"width": width, "height": height})
            page.goto(f"http://127.0.0.1:{server.server_address[1]}/")
            page.wait_for_function("window.here")
            page.evaluate("(view) => window.shoot(view)", panel.told["lake"])
            made = out / f"{panel.name}.png"
            made.parent.mkdir(parents=True, exist_ok=True)
            page.screenshot(path=scratch / "shot.png")
            page.close()
            Image.open(scratch / "shot.png").convert("RGB").save(made)
            print(made, flush=True)
        chrome.close()


if __name__ == "__main__":
    main(pathlib.Path(sys.argv[1]).resolve(), pathlib.Path(sys.argv[2]).resolve(), sys.argv[3:])
