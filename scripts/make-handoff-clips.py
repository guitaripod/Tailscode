import argparse
import math
import subprocess

from PIL import Image, ImageDraw

parser = argparse.ArgumentParser()
parser.add_argument("--icon", choices=["wifi", "shield"], required=True)
parser.add_argument("--out", required=True)
parser.add_argument("--seconds", type=float, default=4.0)
parser.add_argument("--fps", type=int, default=30)
args = parser.parse_args()

W, H = 540, 1170
S = 2
CW, CH = W * S, H * S
BLACK = (0, 0, 0)
CARD = (28, 28, 30)
OFF = (58, 58, 62)
ON = (48, 209, 88)
BLUE = (10, 132, 255)
WHITE = (255, 255, 255)

CENTER_X = 270
TRACK = (150, 568, 390, 712)
KNOB_R = 62
KNOB_Y = 640
KNOB_X_OFF = 222
KNOB_X_ON = 318
FINGER_X = 270
FINGER_Y_START = 840
FINGER_Y_PRESS = 662


def ease(x):
    x = min(max(x, 0.0), 1.0)
    return 0.5 - 0.5 * math.cos(math.pi * x)


def seg(t, a, b):
    return (t - a) / (b - a)


def mix(c1, c2, k):
    return tuple(round(c1[i] + (c2[i] - c1[i]) * k) for i in range(3))


def knob_pos(t):
    if t < 0.25:
        return 0.0
    if t < 0.36:
        return ease(seg(t, 0.25, 0.36))
    if t < 0.85:
        return 1.0
    return 1.0 - ease(seg(t, 0.85, 0.95))


def finger_alpha(t):
    return ease(seg(t, 0.10, 0.20)) * (1.0 - ease(seg(t, 0.38, 0.46)))


def finger_y(t):
    return FINGER_Y_START + (FINGER_Y_PRESS - FINGER_Y_START) * ease(seg(t, 0.10, 0.22))


def pressed(t):
    return ease(seg(t, 0.22, 0.28)) * (1.0 - ease(seg(t, 0.36, 0.42)))


def scaled(box):
    return [v * S for v in box]


def draw_icon(d, kind):
    d.rounded_rectangle(scaled((195, 345, 345, 495)), radius=34 * S, fill=BLUE + (255,))
    if kind == "wifi":
        cx, cy = 270, 478
        for radius in (22, 44, 66):
            d.arc(
                scaled((cx - radius, cy - radius, cx + radius, cy + radius)),
                start=225, end=315, fill=WHITE + (255,), width=12 * S,
            )
        d.ellipse(scaled((cx - 11, cy - 11, cx + 11, cy + 11)), fill=WHITE + (255,))
    else:
        shield = [(270, 380), (318, 396), (318, 440), (300, 476), (270, 500), (240, 476), (222, 440), (222, 396)]
        d.polygon([(x * S, y * S) for x, y in shield], fill=WHITE + (255,))
        check = [(248, 440), (264, 456), (292, 420)]
        d.line([(x * S, y * S) for x, y in check], fill=BLUE + (255,), width=12 * S, joint="curve")


def render(t, kind):
    image = Image.new("RGBA", (CW, CH), BLACK + (255,))
    d = ImageDraw.Draw(image, "RGBA")
    d.rounded_rectangle(scaled((24, 300, 516, 870)), radius=40 * S, fill=CARD + (255,))
    draw_icon(d, kind)

    pos = knob_pos(t)
    d.rounded_rectangle(scaled(TRACK), radius=72 * S, fill=mix(OFF, ON, pos) + (255,))

    knob_x = KNOB_X_OFF + pos * (KNOB_X_ON - KNOB_X_OFF)
    d.ellipse(scaled((knob_x - KNOB_R, KNOB_Y - KNOB_R + 6, knob_x + KNOB_R, KNOB_Y + KNOB_R + 6)), fill=(0, 0, 0, 110))
    d.ellipse(scaled((knob_x - KNOB_R, KNOB_Y - KNOB_R, knob_x + KNOB_R, KNOB_Y + KNOB_R)), fill=WHITE + (255,))

    left, top, right, bottom = TRACK
    pulse = 0.5 + 0.5 * math.sin(2 * math.pi * 2 * t)
    e = 16 + 12 * pulse
    d.rounded_rectangle(
        scaled((left - e, top - e, right + e, bottom + e)),
        radius=(72 + e) * S, outline=BLUE + (int(90 + 165 * pulse),), width=10 * S,
    )

    a = finger_alpha(t)
    if a > 0:
        r = 58 - 12 * pressed(t)
        fy = finger_y(t)
        d.ellipse(
            scaled((FINGER_X - r, fy - r, FINGER_X + r, fy + r)),
            outline=(255, 255, 255, int(200 * a)), width=8 * S,
        )
        dot = 16 - 4 * pressed(t)
        d.ellipse(
            scaled((FINGER_X - dot, fy - dot, FINGER_X + dot, fy + dot)),
            fill=(255, 255, 255, int(150 * a)),
        )
    return image.convert("RGB").resize((W, H), Image.LANCZOS)


frames = round(args.seconds * args.fps)
command = [
    "ffmpeg", "-loglevel", "error", "-y",
    "-f", "rawvideo", "-pix_fmt", "rgb24", "-s", f"{W}x{H}", "-r", str(args.fps), "-i", "-",
    "-c:v", "libx264", "-preset", "slow", "-crf", "22", "-pix_fmt", "yuv420p",
    "-movflags", "+faststart", "-an", args.out,
]
process = subprocess.Popen(command, stdin=subprocess.PIPE)
for index in range(frames):
    process.stdin.write(render(index / frames, args.icon).tobytes())
process.stdin.close()
process.wait()
raise SystemExit(process.returncode)
