"""Puts the wallpaper under the Lock Screens that `shoot.py` photographed on black.

    python3 scripts/store/lockstill.py SHOTS WALL.png [LANG…]

In each SHOTS/LANG/iphone, `night-raw.png` becomes `night.png`, the cards on the wallpaper, and `lock-raw.png` with
`look-raw.png` becomes `ask.png`: the notice pulled open, over the same Lock Screen gone soft and dark. In `ask-high.png`
it stands further up, for a picture that shows the upper half of the phone alone. A picture taken on black holds light
only, so the wallpaper goes under it as light goes over light, and glass takes the wallpaper as frosted glass shows it.
"""

import pathlib
import sys

import numpy as np
from PIL import Image, ImageFilter

WIDTH, HEIGHT = 1320, 2868
MIDDLE, HIGH = 1420, 700


def light(picture: Image.Image) -> np.ndarray:
    """A picture as light between 0 and 1."""
    return np.asarray(picture.convert("RGB"), np.float32) / 255


def picture(light_: np.ndarray) -> Image.Image:
    """Light as a picture."""
    return Image.fromarray((np.clip(light_, 0, 1) * 255 + 0.5).astype(np.uint8))


def cards(shot: Image.Image) -> np.ndarray:
    """Where a card lies: everything lit that is broader than writing, below the status bar."""
    small = Image.fromarray(np.asarray(shot).max(2)).resize((WIDTH // 4, HEIGHT // 4), Image.BOX).point(lambda v: 255 * (v > 4))
    small.paste(0, (0, 0, WIDTH // 4, 250))
    solid = small.filter(ImageFilter.MaxFilter(5)).filter(ImageFilter.MinFilter(17)).filter(ImageFilter.MaxFilter(13))
    return np.asarray(solid.filter(ImageFilter.GaussianBlur(0.7)).resize((WIDTH, HEIGHT), Image.BICUBIC), np.float32)[..., None] / 255


def dressed(shot: Image.Image, wall: Image.Image) -> np.ndarray:
    """The Lock Screen on its wallpaper."""
    sky = light(wall)
    frost = light(wall.resize((WIDTH // 8, HEIGHT // 8), Image.BOX).filter(ImageFilter.GaussianBlur(9)).resize((WIDTH, HEIGHT), Image.BICUBIC)) * 0.62
    solid, lit = cards(shot), light(shot)
    written = np.clip(lit.max(2, keepdims=True) / 0.78, 0, 1)
    return (sky * (1 - written) + lit) * (1 - solid) + (1 - (1 - frost) * (1 - lit)) * solid


def notice(look: Image.Image) -> Image.Image:
    """The notice and its buttons, cut out from its own top edge down, below the names of the apps behind it."""
    middle = np.asarray(look.convert("L").crop((640, 440, 700, 900))).min(1)
    top = 440 + int(np.argmax(middle > 20))
    return look.crop((40, top - 1, 1280, top + 863))


def opened(behind: np.ndarray, look: Image.Image, middle: int) -> np.ndarray:
    """The notice pulled open over a Lock Screen, this far down."""
    small = picture(behind).resize((WIDTH // 4, HEIGHT // 4), Image.BOX).filter(ImageFilter.GaussianBlur(13.5))
    soft = light(small.resize((WIDTH, HEIGHT), Image.BICUBIC)) * 0.5
    card = light(notice(look))
    solid = Image.fromarray(((card.max(2) > 0.052) * 255).astype(np.uint8)).filter(ImageFilter.MaxFilter(9)).filter(ImageFilter.MinFilter(9))
    cover = np.asarray(solid.filter(ImageFilter.GaussianBlur(0.8)), np.float32)[..., None] / 255
    top = middle - card.shape[0] // 2
    left = WIDTH // 2 - card.shape[1] // 2
    part = np.s_[top:top + card.shape[0], left:left + card.shape[1]]
    soft[part] = soft[part] * (1 - cover) + card * cover
    return soft


def main(shots: pathlib.Path, wall: pathlib.Path, langs: list[str]):
    """Every language's two Lock Screens."""
    sky = Image.open(wall).convert("RGB").resize((WIDTH, HEIGHT), Image.LANCZOS)
    for lang in langs or sorted(p.name for p in shots.iterdir() if (p / "iphone").is_dir()):
        folder = shots / lang / "iphone"
        if (folder / "night-raw.png").exists():
            picture(dressed(Image.open(folder / "night-raw.png").convert("RGB"), sky)).save(folder / "night.png")
        if (folder / "look-raw.png").exists() and (folder / "lock-raw.png").exists():
            behind = dressed(Image.open(folder / "lock-raw.png").convert("RGB"), sky)
            for name, middle in (("ask", MIDDLE), ("ask-high", HIGH)):
                picture(opened(behind, Image.open(folder / "look-raw.png"), middle)).save(folder / f"{name}.png")
        print(folder, flush=True)


if __name__ == "__main__":
    main(pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2]), sys.argv[3:])
