"""The tiger's first and last pictures: the chosen poses, each on the same plain floor at one size."""
import cv2, numpy as np, pathlib
import stage, matte
W, H, L, S = 1280, 832, 742, 0.70
P = {"guard": "guard_12", "run": "run_13", "leap": "leap_12", "sleep": "sleep_12"}
pathlib.Path("mattes").mkdir(exist_ok=True)
for n in P.values():
    if not pathlib.Path(f"mattes/{n}.png").exists(): cv2.imwrite(f"mattes/{n}.png", matte.alphas([cv2.imread(f"pics/{n}.png")])[0])
def foot(n): return int(np.nonzero((cv2.imread(f"mattes/{n}.png", 0) > 128).sum(1) > 6)[0].max()) + 1
def put(out, pose, x, lift=0, flip=False, scale=S):
    n = P[pose]; cv2.imwrite(f"pics/{out}.png", stage.stand(n, W, H, x, L - lift, scale, flip=flip, foot=foot(n)))
print({k: foot(v) for k, v in P.items()})
put("s_guard", "guard", 640); put("s_back", "guard", 640, flip=True); put("s_run", "run", 640, lift=26); put("s_sleep", "sleep", 640)
put("s_left", "guard", 330); put("s_mid", "leap", 660, lift=120); put("s_right", "guard", 950)
P.update(swipe="swipe_22", roar="roar2_23", duck="duck_24", stalk="stalk_23")
for n in P.values():
    if not pathlib.Path(f"mattes/{n}.png").exists(): cv2.imwrite(f"mattes/{n}.png", matte.alphas([cv2.imread(f"pics/{n}.png")])[0])
put("s_swipe", "swipe", 650, scale=S * 1.12); put("s_roar", "roar", 640); put("s_duck", "duck", 600)
W, H, L = 1920, 704, 628
put("w_run_l", "run", 300, lift=14, scale=.56); put("w_run_r", "run", 1620, lift=14, scale=.56); put("w_walk_l", "stalk", 420, scale=.56); put("w_walk_r", "stalk", 1500, scale=.56)
