"""What each character is made of. `dressed(name)` answers the function that takes a character's flat parts
and gives its volumes, the ones behind first, and how its eyes look."""
import numpy as np

from clay import FINE, Mat, grid, mix, noise, rgb, smooth


def bead(vol, eye, look):
    """A dark glass bead: a pupil, an iris lit from below, and the window it stands before."""
    x, y = grid(FINE)
    ex, ey, rx = eye[:3]
    ry = eye[3] if len(eye) > 3 else rx
    u, v = (x - ex) / (rx * look["big"]), (y - ey) / (ry * look["big"])
    r = np.hypot(u, v)
    iris = rgb(look["iris"])
    ray = noise(FINE, 0.25, 5, octaves=2) * 0.012
    ring = smooth(r + ray, look["pupil"], look["pupil"] + 0.10) * (1 - smooth(r, 0.78, 0.98))
    lit = 0.10 + 1.1 * smooth(v, -0.75, 0.9)
    out = mix(np.broadcast_to(rgb("#08060c"), (FINE, FINE, 3)), iris * lit[..., None] * 1.05, ring)
    glow = ring * smooth(v, -0.4, 0.9) * 0.5
    for at, size, light in (((-0.34, -0.38), 0.235, 1.0), ((0.34, 0.40), 0.115, 0.55)):
        w = 1 - smooth(np.hypot(u - at[0], v - at[1]), size * 0.72, size)
        out = mix(out, rgb("#ffffff"), w * light)
        glow = np.maximum(glow, w * 1.5 * light)
    return np.clip(out, 0, 1).astype(np.float32), glow


def coal(vol, eye, look):
    """An eye that is a light of its own, white at its heart."""
    x, y = grid(FINE)
    ex, ey, rx = eye[:3]
    ry = eye[3] if len(eye) > 3 else rx
    r = np.hypot((x - ex) / (rx * look["big"]), (y - ey) / (ry * look["big"]))
    c = rgb(look["iris"])
    out = mix(np.broadcast_to(c, (FINE, FINE, 3)), rgb("#ffffff"), 0.75 * (1 - smooth(r, 0.0, 0.75)))
    return out.astype(np.float32), (1.6 - 0.7 * smooth(r, 0.5, 1.0))


_glass = Mat("eye", "#08060c", rough=0.32)

EYE = dict(hang=0.12, iris="#6b4bff", pupil=0.5, big=1.14, round=0.95, sunk=0.45, mat=_glass, mood=Mat("mood", "#120d18", rough=0.2, coat=1.0), paint=bead)


def lit(col, **kw):
    """Eyes that shine by themselves."""
    return dict(dict(iris=col, paint=coal, mat=Mat("eye", col, rough=0.3, emit=1.0), mood=Mat("mood", col, rough=0.3, emit=1.4), sunk=0.7, round=0.6, big=1.05), **kw)


def chalk(col):
    """What a shut eye is drawn with on a face too dark to show a dark line."""
    return Mat("mood", col, rough=0.35, coat=0.6, emit=0.35)


DRESS = {}


def dress(name):
    def keep(f):
        DRESS[name] = f
        return f
    return keep


def dressed(name):
    import dress_chess  # noqa: F401
    import dress_creatures  # noqa: F401
    import dress_places  # noqa: F401
    import dress_workers  # noqa: F401
    return DRESS[name]
