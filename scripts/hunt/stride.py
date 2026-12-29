"""The gallop's key poses: taken out of the fast film at an even pace, then each painted anew as the cub it is."""
import cv2, numpy as np, comfy, shutil, sys
from shoot import CUB
KEYS = (18, 21, 24, 27, 30, 34)
def box(i):
    g = cv2.imread(f"clips/gallop_1/{i:04d}.png").astype(int); m = np.abs(g[..., 2] - g[..., 0]) > 22; m = cv2.morphologyEx(m.astype(np.uint8), cv2.MORPH_OPEN, np.ones((5, 5)))
    x = np.nonzero(m.sum(0) > 6)[0]; return x.min(), x.max()
xs = np.array([np.mean(box(i)) for i in range(16, 44)]); fit = np.polyfit(np.arange(16, 44), xs, 1); print("goes", fit[0], "px a frame, off by", np.abs(np.polyval(fit, np.arange(16, 44)) - xs).max())
S = 1.25
for i in KEYS:
    im = cv2.imread(f"clips/gallop_1/{i:04d}.png"); x = np.polyval(fit, i)
    m = np.float32([[S, 0, 640 - x * S], [0, S, 742 - 628 * S]]); cv2.imwrite(f"pics/k_{i}.png", cv2.warpAffine(im, m, (1280, 832), flags=cv2.INTER_CUBIC, borderMode=cv2.BORDER_REPLICATE))
W = "A photo of the baby tiger cub from the second picture, running. Its body, its head and each of its four legs are held in exactly the pose, the place and the size of the tiger in the first picture. Clean sharp fur with clear black stripes, a clean detailed cub face in profile, four legs, one striped tail. Side view facing right, plain seamless grey studio background and floor, soft even light, sharp wildlife photograph, high detail."
if len(sys.argv) > 1:
    for i in KEYS:
        for s in map(int, sys.argv[1:]):
            f = comfy.wait(comfy.klein(W, s, 1280, 832, refs=(f"pics/k_{i}.png", "pics/s_guard.png"), name=f"key{i}"))[0]; shutil.move(f, f"pics/key{i}_{s}.png"); print(i, s, flush=True)
