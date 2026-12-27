"""Draws the error window that one panel sends to an agent, in every language the store is told in.

    python3 scripts/store/dialog.py [LANG…]

The words are `marketing/store/props/dialog.json`, the window is `dialog.html` beside it. The pictures are 2560 by 1600,
twice the size the page is laid out in, and go to `marketing/store/props/dialog/LANG.jpg`.
"""

import json
import pathlib
import sys

from playwright.sync_api import sync_playwright

PROPS = pathlib.Path(__file__).resolve().parents[2] / "marketing/store/props"
SAY = """([title, says, lang]) => {
  document.documentElement.lang = lang
  document.querySelector('.title span').textContent = title
  document.querySelector('.says').textContent = says
}"""


def main(langs: list[str]):
    """One picture to a language."""
    words = json.loads((PROPS / "dialog.json").read_text())
    with sync_playwright() as play:
        chrome = play.chromium.launch(channel="chromium", headless=True)
        page = chrome.new_page(viewport={"width": 1280, "height": 800}, device_scale_factor=2)
        page.goto((PROPS / "dialog.html").as_uri())
        for lang in langs or words:
            title, says = words[lang]
            page.evaluate(SAY, [f"GameLauncher.exe - {title}", says, lang])
            page.screenshot(path=PROPS / f"dialog/{lang}.jpg", type="jpeg", quality=92)
        chrome.close()


if __name__ == "__main__":
    main(sys.argv[1:])
