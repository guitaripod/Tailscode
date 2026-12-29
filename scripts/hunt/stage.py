"""Stands a cut out cub anywhere on a plain studio floor, so a film can begin and end where it is told to."""
import cv2, numpy as np
from pymatting import estimate_foreground_ml

def cutout(name):
    img = cv2.imread(f"pics/{name}.png").astype(np.float64) / 255
    a = cv2.imread(f"mattes/{name}.png", 0).astype(np.float64) / 255
    return estimate_foreground_ml(img, a), a

def floor(w, h, line):
    y = np.arange(h)[:, None] / h
    v = np.where(y < line / h - 0.12, 0.60 - 0.02 * y, 0.60 - 0.02 * y + 0.10 * np.clip((y - line / h + 0.12) / 0.2, 0, 1))
    base = np.repeat(v, w, 1)[..., None] * np.array([1.045, 1.0, 0.975])
    return base

def stand(name, w, h, x, line, scale, flip=False, foot=838):
    """`x` is where the middle of the picture goes, `line` where its paws stand."""
    f, a = cutout(name)
    if flip: f, a = f[:, ::-1], a[:, ::-1]
    m = np.array([[scale, 0, x - a.shape[1] / 2 * scale], [0, scale, line - foot * scale]])
    A = cv2.warpAffine(a, m, (w, h), flags=cv2.INTER_AREA)[..., None]
    F = cv2.warpAffine(f * a[..., None], m, (w, h), flags=cv2.INTER_AREA)
    bg = floor(w, h, line)
    cast = cv2.warpAffine(a, np.array([[scale, 0, x - a.shape[1] / 2 * scale], [0, scale * 0.10, line - foot * scale * 0.10 - 6]]), (w, h))
    bg = bg * (1 - 0.30 * cv2.GaussianBlur(cast, (0, 0), 14))[..., None]
    return np.clip((F + bg * (1 - A)) * 255, 0, 255).astype(np.uint8)

