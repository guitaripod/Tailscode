"""The films of the tiger, each from pose to pose. `python shoot.py leap:1 swat:1` writes clips/<name>_<seed>."""
import film, time, sys

CUB = "One single continuous uncut shot of a real baby tiger cub with orange fur and bold black stripes, one tail, sharp fur, no motion blur, in a studio against a seamless plain grey background, even soft light. "
STILL = "Locked-off tripod shot, the camera never moves. "
G, B, R, Z, LE, M, RI = (f"pics/s_{n}.png" for n in ("guard", "back", "run", "sleep", "left", "mid", "right"))
FAST = "High speed wildlife footage, crisp frozen motion. "
s = lambda n: f"pics/{n}.png"
FILMS = {
 "gallop": (CUB + FAST + STILL + "The cub gallops at full speed from the left side of the picture to the right side, a bounding feline gallop: the front legs reach far forward and fold back, the back legs swing under its belly and push off, the spine bends and stretches with every bound, the tail streams behind it.", [(s("w_run_l"), 0, 1.0), (s("w_run_r"), -1, .8)], 57, 1920, 704),
 "walk": (CUB + STILL + "The cub stalks its prey from the left side of the picture to the right side with its head low and its shoulders rolling, one paw after another, its eyes fixed ahead.", [(s("w_walk_l"), 0, 1.0), (s("w_walk_r"), -1, .8)], 121, 1920, 704),
 "swat": (CUB + FAST + STILL + "The cub rears up on its hind legs and strikes hard at something in front of it with its right front paw, claws spread, snarling with an open mouth, comes down on its front paws and stands ready again in the same place.", [(G, 0, 1.0), (s("s_swipe"), 32, .9), (G, -1, 1.0)], 81, 1280, 832),
 "hurt": (CUB + FAST + STILL + "Something hits the cub hard in the face. Its head snaps back and away, its eyes squeeze shut, its ears go flat, it is thrown back onto its haunches, shakes its head and gets up onto all four legs again.", [(G, 0, 1.0), (s("s_duck"), 24, .85), (G, -1, 1.0)], 89, 1280, 832),
 "roar": (CUB + STILL + "The cub plants its front legs, opens its mouth wide and roars showing its small white fangs, its nose wrinkles, its ears go back. Then it closes its mouth and stands ready again.", [(G, 0, 1.0), (s("s_roar"), 32, .9), (s("s_roar"), 56, .8), (G, -1, 1.0)], 97, 1280, 832),
 "leap": (CUB + FAST + STILL + "The cub crouches down, springs off its back legs and leaps through the air to the right with both front paws stretched out and its mouth open in a fierce snarl, lands on its front paws and stands ready again.", [(LE, 0, 1.0), (M, 48, .9), (RI, -1, 1.0)], 97, 1280, 832),
 "turn": (CUB + STILL + "The cub quickly turns around on the spot, swinging its body and front legs round toward the camera, and stands ready facing the other way, to the left.", [(G, 0, 1.0), (B, -1, 1.0)], 65, 1280, 832),
 "guard": (CUB + STILL + "The cub stands ready and stares at something ahead. It breathes, its shoulders shift, its ears turn, the tip of its tail lashes from side to side. Its paws never move.", [(G, 0, 1.0), (G, -1, 1.0)], 121, 1280, 832),
 "down": (CUB + STILL + "The tired standing cub yawns, lowers itself down onto the floor, curls up, lays its chin on its front paws, wraps its tail along its side, closes its eyes and falls asleep.", [(G, 0, 1.0), (Z, -1, 1.0)], 121, 1280, 832),
 "doze": (CUB + STILL + "The curled up cub is fast asleep with closed eyes. Its flank rises and falls slowly and gently with deep breaths, one ear twitches once.", [(Z, 0, 1.0), (Z, -1, 1.0)], 121, 1280, 832),
 "wake": (CUB + STILL + "The sleeping cub opens its eyes, lifts its head, gets up onto all four legs, shakes itself and stands ready, staring at something ahead.", [(Z, 0, 1.0), (G, -1, 1.0)], 105, 1280, 832),
}
if __name__ == "__main__":
    for a in sys.argv[1:]:
        t = time.time(); n, k = a.split(":"); w, g, c, wide, tall = FILMS[n]
        d = film.fetch(film.film(w, g, c, 50, int(k), wide, tall, name=n), n, int(k)); film.sheet(d, f"out/{n}_{k}.jpg", 18, "6x", 420); print(n, k, round(time.time() - t), flush=True)
