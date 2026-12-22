"""A boss's own coordinates: y up from its feet, one tall, x across and z toward whoever fights it, with its middle over its feet."""

import numpy as np

"""What is put together out of parts, which is laid out in its own coordinates already."""
JOINED = ("null", "deadline")
turn = lambda a: np.stack([a[..., 0], a[..., 2], -a[..., 1]], -1)


def frame(name):
    """What takes the baked mesh's points to the boss's own: shift and scale."""
    if name in JOINED:
        return np.zeros(3, np.float32), 1.0
    V = turn(np.load(f"bake/{name}_mesh.npz")["V"].astype(np.float32))
    lo, hi = V.min(0), V.max(0)
    H = float(hi[1] - lo[1])
    low = V[V[:, 1] < lo[1] + 0.22 * H]
    c = (low.min(0) + low.max(0)) / 2
    return np.array([c[0], lo[1], c[2]], np.float32), 1 / H


def own(name, P):
    s, k = frame(name)
    return (P - s) * k
