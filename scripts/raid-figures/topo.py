import json, struct, sys, numpy as np


def glb(path):
    f = open(path, "rb").read()
    n = struct.unpack("<I", f[12:16])[0]
    j = json.loads(f[20 : 20 + n])
    b = f[20 + n + 8 :]

    def acc(i):
        a = j["accessors"][i]
        v = j["bufferViews"][a["bufferView"]]
        t = {5126: np.float32, 5125: np.uint32, 5123: np.uint16}[a["componentType"]]
        c = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4}[a["type"]]
        return np.frombuffer(b, t, a["count"] * c, v.get("byteOffset", 0) + a.get("byteOffset", 0)).reshape(-1, c)

    p = j["meshes"][0]["primitives"][0]
    return acc(p["attributes"]["POSITION"]), acc(p["indices"]).reshape(-1, 3).astype(np.int64)


def main():
    for path in sys.argv[1:]:
        V, T = glb(path)
        for eps in (0, 1e-6, 1e-5, 1e-4):
            if eps == 0:
                u, inv = np.unique(V, axis=0, return_inverse=True)
            else:
                u, inv = np.unique(np.round(V / eps).astype(np.int64), axis=0, return_inverse=True)
            inv = inv.reshape(-1)
            t = inv[T]
            t = t[(t[:, 0] != t[:, 1]) & (t[:, 1] != t[:, 2]) & (t[:, 0] != t[:, 2])]
            e = np.concatenate([t[:, [0, 1]], t[:, [1, 2]], t[:, [2, 0]]])
            d = e[:, 0] * 10**7 + e[:, 1]
            s = np.sort(e, 1)
            k = s[:, 0] * 10**7 + s[:, 1]
            _, c = np.unique(k, return_counts=True)
            _, dc = np.unique(d, return_counts=True)
            print(
                path.split("/")[-1],
                "eps",
                eps,
                "V",
                len(u),
                "F",
                len(t),
                "edges by faces",
                dict(zip(*np.unique(c, return_counts=True))),
                "directed dup",
                int((dc > 1).sum()),
            )


if __name__ == "__main__":
    main()
