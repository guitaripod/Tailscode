"""Puts a boss together out of parts that were carved one by one: `join.py <name,…>`. Every part is laid into the first one's own
coordinates and given a piece of one sheet of its own, a mirrored part another piece, since a skin's way of facing is mirrored too."""

import sys, os

sys.path.append(os.path.join(os.path.dirname(os.path.abspath(__file__)), "py"))
import numpy as np, cv2
from frame import turn, own, frame

back = lambda a: np.stack([a[..., 0], -a[..., 2], a[..., 1]], -1)


def rot(x, y, z):
    x, y, z = np.radians([x, y, z])
    X = np.array([[1, 0, 0], [0, np.cos(x), -np.sin(x)], [0, np.sin(x), np.cos(x)]])
    Y = np.array([[np.cos(y), 0, np.sin(y)], [0, 1, 0], [-np.sin(y), 0, np.cos(y)]])
    Z = np.array([[np.cos(z), -np.sin(z), 0], [np.sin(z), np.cos(z), 0], [0, 0, 1]])
    return Y @ X @ Z


"""For each part after the first: its name, where in its own coordinates it is held, where that is put, how large, how it is turned,
and whether it is mirrored first. Then the piece of the sheet it gets: left, bottom, wide, high."""
THIN = ("feather", "leather", "leatherup", "haloup")
JOINS = {
    "null": [
        ("nullbody", ((0.035, 0, 0), (0, 0, 0), 1, (0, 0, 0), False), (0, 0, 0.67, 0.67)),
        ("feather", ((0.06, 0.40, 0), (0.05, 0.775, -0.005), 0.62, (0, 8, -6), False), (0, 0.67, 0.66, 0.33)),
        ("haloup", ((0.5, 0.5, 0), (0, 0.925, -0.02), 0.36, (-6, 0, 0), False), (0.67, 0, 0.33, 0.66)),
    ],
    "deadline": [
        ("deadlinebody", ((0, 0, 0.28), (0, 0, 0), 1, (0, 0, 0), False), (0, 0, 0.67, 0.67)),
        ("leather", ((0.06, 0.45, 0), (0.075, 0.645, -0.115), 0.66, (0, 22, 0), False), (0, 0.67, 0.66, 0.33)),
        ("leatherup", ((0.06, 0.45, 0), (0.075, 0.645, -0.115), 0.66, (0, 22, 0), True), (0.67, 0, 0.33, 0.66)),
    ],
}


def part(name):
    if name in THIN:
        own_ = lambda n, P: P
        s, k = 0, 1
    else:
        own_ = own
        s, k = frame(name)
    M = np.load(f"bake/{name}_mesh.npz")
    K = np.load(f"bake/{name}_skin.npz")
    B = np.load(f"bake/{name}.npz")
    P = np.load(f"bake/{name}_paint.npz")
    return dict(
        V=own_(name, turn(M["V"])),
        T=M["T"],
        L=M["L"],
        U=M["U"].copy(),
        SV=turn(K["V"].astype(np.float32)) if name in THIN else (K["V"].astype(np.float32) - s) * k,
        ST=K["T"],
        pos=own_(name, turn(B["pos"])),
        nm=turn(B["normal"]),
        mr=B["mr"],
        ao=B["ao"],
        cover=B["cover"],
        color=P["color"],
        basis=np.eye(3),
    )


def lay(p, hold, at, size, turned, mirror):
    R = rot(*turned) * size
    m = np.diag([-1.0, 1, 1]) if mirror else np.eye(3)

    def go(a):
        return (((a - np.array(hold)) @ R.T + np.array(at, np.float64)) @ m.T).astype(np.float32)

    q = dict(p)
    q["V"], q["SV"], q["pos"] = go(p["V"]), go(p["SV"]), go(p["pos"])
    q["nm"] = (p["nm"] @ (R / size).T @ m.T).astype(np.float32)
    if mirror:
        q["T"], q["ST"] = p["T"][:, ::-1].copy(), p["ST"][:, ::-1].copy()
    return q


def run(name, size=2048):
    parts = JOINS[name]
    done = []
    sheet = None
    for n, (src, put, piece) in enumerate(parts):
        p = part(src)
        p = lay(p, *put) if put else p
        x, y, w, h = [int(round(v * size)) for v in piece]
        if sheet is None:
            sheet = {k: np.zeros((size, size, *(p[k].shape[2:])), np.float32) for k in ("pos", "nm", "mr", "ao", "color")}
            sheet["cover"] = np.zeros((size, size), bool)
        c = p["cover"]
        cw = cv2.resize(c.astype(np.float32), (w, h), interpolation=cv2.INTER_AREA)
        for k in ("pos", "nm", "mr", "ao", "color"):
            a = p[k] * (c[..., None] if p[k].ndim == 3 else c)
            r = cv2.resize(a.astype(np.float32), (w, h), interpolation=cv2.INTER_AREA)
            d = np.maximum(cw, 1e-4)
            sheet[k][y : y + h, x : x + w] = r / (d[..., None] if r.ndim == 3 else d)
        sheet["cover"][y : y + h, x : x + w] = cw > 0.5
        p["U"] = (p["U"] * np.array([w, h]) + np.array([x, y])) / size
        done.append(p)
    nm = sheet["nm"]
    nm /= np.maximum(np.linalg.norm(nm, axis=-1, keepdims=True), 1e-6)
    cat = lambda k, o=None: np.concatenate([p[k] + (0 if o is None else o[i]) for i, p in enumerate(done)])
    vo = np.cumsum([0] + [len(p["V"]) for p in done])
    so = np.cumsum([0] + [len(p["SV"]) for p in done])
    lo = np.cumsum([0] + [len(p["L"]) for p in done])
    np.savez(
        f"bake/{name}_mesh.npz",
        V=back(cat("V")),
        N=np.zeros((1, 3)),
        T=np.concatenate([p["T"] + lo[i] for i, p in enumerate(done)]).astype(np.int32),
        L=np.concatenate([p["L"] + vo[i] for i, p in enumerate(done)]).astype(np.int32),
        U=cat("U").astype(np.float32),
    )
    np.savez(
        f"bake/{name}_skin.npz", V=cat("SV").astype(np.float32), T=np.concatenate([p["ST"] + so[i] for i, p in enumerate(done)]).astype(np.int32)
    )
    np.savez(f"bake/{name}.npz", pos=back(sheet["pos"]), cover=sheet["cover"], color=sheet["color"], mr=sheet["mr"], normal=back(nm), ao=sheet["ao"])
    np.savez(f"bake/{name}_paint.npz", color=sheet["color"])
    V = cat("V")
    print("JOIN", name, "corners", len(V), "from", V.min(0).round(3), "to", V.max(0).round(3), "parts", [len(p["T"]) for p in done])


if __name__ == "__main__":
    for n in sys.argv[1].split(","):
        run(n)
