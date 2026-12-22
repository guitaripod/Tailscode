import json, sys, time, urllib.request, urllib.parse, os, random

SERVER = "http://127.0.0.1:8188"
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "concepts")
STYLE = (
    "Full body character concept of a video game raid boss, single character, whole body visible from head to feet with margin around it, "
    "front view turned very slightly to the side, standing upright in a relaxed A-pose with the arms held away from the body and the legs apart, "
    "strong readable silhouette, big simple sculpted shapes, stylised dark fantasy collectible statue, hand-painted physically based materials, "
    "rich saturated accent colours, crisp detail, plain flat light grey studio background, soft even frontal light, no cast shadow, no floor, no text, no logo, no frame. "
)
FREE = (
    "Full body character concept of a video game raid boss, single creature, the whole body visible with margin around it, "
    "front view turned very slightly to the side, strong readable silhouette, big simple sculpted shapes, stylised dark fantasy collectible statue, "
    "hand-painted physically based materials, rich saturated accent colours, crisp detail, plain flat light grey studio background, soft even frontal light, "
    "no cast shadow, no floor, no text, no logo, no frame. "
)
OWN = {
    "regression": (
        STYLE,
        "A hulking hunched stone troll golem made of cracked granite blocks and moss, shoulders wider than it is tall, two heavy curved ram horns, a short boar snout with stone tusks, small glowing amber eyes, forearms and fists like boulders, glowing amber cracks across the chest where it was once shattered and grew back together, short thick stone legs, grass and small mushrooms on the shoulders.",
    ),
    "leak": (
        FREE,
        "A towering hunched slime creature with no legs, its body is one tall mound of glossy translucent violet and teal jelly that flows out into a thick puddle skirt at the bottom, two long heavy melting arms with blunt mitten hands resting low at the sides, no mouth, one huge round glowing magenta core like an eye in the middle of the upper body, green computer memory chips and gold gears half sunk in the jelly, thick drips along the arms and the brow.",
    ),
    "creep": (
        FREE,
        "A gigantic lanky scarecrow jester monster standing upright, FOUR long spindly arms spread out wide, two arms on the left and two arms on the right, twig claws, body stitched from burlap and patched dark purple and mustard cloth, a hunched back, a ragged jester hat with three long drooping points ending in brass bells, a stitched sack head with two glowing orange button eyes and a wide crooked sewn grin, straw bursting from the seams, a long patched coat tail with many bulging pockets, striped trousers, big pointed shoes.",
    ),
    "zeroday": (
        FREE,
        "A hulking hunched war machine robot standing upright, a wide mirror-chrome torso with no neck and no head, only one horizontal glowing red visor slit sunk between two huge rounded shoulder plates, a big round glowing red bomb core with a metal grille in the middle of the chest, one giant hydraulic claw hand on the left arm, a heavy three barrelled cannon as the right arm, hazard yellow stripes on the shoulders, thick black cables, short piston legs with wide steel feet.",
    ),
    "sudo": (
        STYLE,
        "A tall imposing armoured dark sorcerer lord, layered matte black obsidian armour plates over long heavy black and dark crimson robes, a smooth faceless black mask with one vertical glowing red slit, a tall five pointed crown fused to a deep hood, both armoured hands empty and open, very wide spiked shoulders, a long split cape behind, robes reaching the ground, glowing thin red lines along the armour edges.",
    ),
    "loop": (
        FREE,
        "A colossal sea serpent with no arms and no legs at all, a giant snake, the thick body lies in one wide round coil on the ground and the neck rises out of the middle in a tall S curve to a big dragon like head with long fangs and swept back webbed fins, deep teal and midnight blue scales, a pale ribbed belly, glowing cyan runes carved along the whole body, bright cyan eyes, a tall spiked fin along the back, the pointed tail tip curling up at the side.",
    ),
    "panic": (
        STYLE,
        "A gigantic muscular stone giant berserker, pale ash grey skin like cracked marble, a wild mane of hair standing upwards like emerald green flames, blank glowing white eyes, clenched teeth, jagged emerald crystals growing out of the shoulders and the back of the forearms, glowing green energy cracks over the bare chest and arms, a wide dark red waist sash, loose dark trousers, heavy bronze greaves, enormous arms and shoulders.",
    ),
}
B = {
    "regression": "A hulking hunched pit beast made of cracked granite and moss, broad shoulders wider than it is tall, two heavy curved ram horns, small glowing amber eyes, underbite with stone tusks, massive forearms and fists like boulders, a broken iron shackle on one wrist, glowing amber cracks across the chest where it was once broken and grew back together, short thick legs.",
    "leak": "A towering living ooze creature of glossy black violet tar shaped like a muscular humanoid, a huge grin of jagged translucent teeth, two pale slanted eyes, dripping tendrils from the shoulders and forearms, magenta light glowing from inside the chest through thin skin, long clawed hands, thick melting legs.",
    "creep": "A tall lanky scarecrow jester stitched from burlap and patched dark purple and mustard cloth, a ragged jester hat with three drooping points ending in small brass bells, a stitched sack face with two glowing orange button eyes and a crooked sewn grin, straw bursting from the seams, four long thin arms with twig fingers, one hand holds a small iron lantern with orange light, striped trousers, pointed shoes.",
    "conflict": "A giant two headed ogre, the body divided exactly down the middle, the left half cobalt blue skin with silver armour plates and a calm bearded head, the right half burnt orange skin with bronze spiked armour and a furious tusked head, a glowing white jagged seam runs down the middle of the chest, a huge fist on each side, thick belt, bare feet.",
    "zeroday": "A massive full chrome combat cyborg, heavy hydraulic arms, a small armoured skull-like steel face with a single horizontal red visor, exposed red cables along the neck and waist, mirror-polished chrome torso with a round cylindrical red glowing core in the middle of the chest behind a grille, hazard yellow stripes on the shoulder plates, piston legs with wide steel feet.",
    "daemon": "A huge horned demon of black volcanic rock and molten fire, two enormous curved black horns, a furnace mouth full of orange fire, a glowing furnace grate in the chest, cooling lava cracks over the arms and the thighs, broad ragged wings of dark smoke-like leather half spread behind the back, clawed hands, digitigrade hoofed legs.",
    "sudo": "A tall imposing armoured dark sorcerer lord, layered matte black obsidian armour plates over long heavy black and dark crimson robes, a smooth faceless mask with one vertical glowing red slit, a tall five pointed crown fused to the hood, one armoured hand open with small red lightning, wide shoulders, a long split cape behind, robes reaching the ground.",
    "loop": "A colossal sea serpent rising from its own coils, thick muscular body in one coil at the bottom and the neck rising in an S curve, deep teal and midnight blue scales, a pale ribbed belly, glowing cyan runes carved along the side of the body, a dragon like head with swept back fins and long fangs, bright cyan eyes, a spiked fin along the back.",
    "legacy": "A giant ancient knight king in charred and rusted plate armour, tall and stooped, a melted golden crown fused to a closed helmet, glowing ember light behind the visor and between the armour plates, a long tattered dark red cape in strips, broad pauldrons shaped like old towers, armoured hands empty and open, long armoured legs, ash grey and ember orange.",
    "panic": "A gigantic muscular berserker titan, dark bronze skin with stone-like texture, wild spiky mane of hair standing upwards like green white flames, blank white glowing eyes, clenched teeth, a broken heavy golden collar and broken golden wrist bands with chain links, bare chest with glowing green energy veins, torn white baggy trousers with a dark red sash, huge arms and shoulders.",
    "deadline": "A mighty black western dragon standing upright on its hind legs, wings half spread, obsidian black jagged scales with glowing violet and orange cracks at the throat and the chest, long spiked neck, horned head with a heavy jaw, large bat like wings with torn edges, long tail, strong clawed arms.",
    "null": "A tall elegant porcelain angel automaton, smooth white glazed porcelain body with fine gold kintsugi cracks, a blank faceless oval mask with one thin gold line, a single enormous wing of layered black sword blades on the right shoulder only, a broken golden halo of floating shards behind the head, long flowing white and black ceramic coat tails, slender arms open, gold joints.",
    "duck": "A gigantic evil bright yellow rubber bath duck standing on two muscular orange bird legs, glossy vinyl toy surface with a mould seam, tiny furious angry eyebrows, orange beak with a slight smirk, small stubby wings held like fists, a battle scar across one eye, a tiny golden crown.",
}


def graph(prompt, seed, w, h, steps, prefix):
    return {
        "70": {"class_type": "UNETLoader", "inputs": {"unet_name": "flux-2-klein-4b.safetensors", "weight_dtype": "default"}},
        "71": {"class_type": "CLIPLoader", "inputs": {"clip_name": "qwen_3_4b.safetensors", "type": "flux2", "device": "default"}},
        "72": {"class_type": "VAELoader", "inputs": {"vae_name": "flux2-vae.safetensors"}},
        "74": {"class_type": "CLIPTextEncode", "inputs": {"clip": ["71", 0], "text": prompt}},
        "76": {"class_type": "ConditioningZeroOut", "inputs": {"conditioning": ["74", 0]}},
        "63": {"class_type": "CFGGuider", "inputs": {"model": ["70", 0], "positive": ["74", 0], "negative": ["76", 0], "cfg": 1}},
        "61": {"class_type": "KSamplerSelect", "inputs": {"sampler_name": "euler"}},
        "62": {"class_type": "Flux2Scheduler", "inputs": {"steps": steps, "width": w, "height": h}},
        "66": {"class_type": "EmptyFlux2LatentImage", "inputs": {"width": w, "height": h, "batch_size": 1}},
        "73": {"class_type": "RandomNoise", "inputs": {"noise_seed": seed}},
        "64": {
            "class_type": "SamplerCustomAdvanced",
            "inputs": {"noise": ["73", 0], "guider": ["63", 0], "sampler": ["61", 0], "sigmas": ["62", 0], "latent_image": ["66", 0]},
        },
        "65": {"class_type": "VAEDecode", "inputs": {"samples": ["64", 0], "vae": ["72", 0]}},
        "9": {"class_type": "SaveImage", "inputs": {"images": ["65", 0], "filename_prefix": prefix}},
    }


def post(path, data):
    r = urllib.request.Request(SERVER + path, data=json.dumps(data).encode(), headers={"Content-Type": "application/json"})
    return json.load(urllib.request.urlopen(r, timeout=120))


def get(path):
    return urllib.request.urlopen(SERVER + path, timeout=120).read()


def run(names, seeds, steps=6, w=1024, h=1024):
    os.makedirs(OUT, exist_ok=True)
    jobs = []
    for n in names:
        for s in seeds:
            pid = post("/prompt", {"prompt": graph((OWN[n][0] + OWN[n][1]) if n in OWN else STYLE + B[n], s, w, h, steps, "raid/%s_%d" % (n, s))})[
                "prompt_id"
            ]
            jobs.append((n, s, pid))
    for n, s, pid in jobs:
        while True:
            hist = json.loads(get("/history/" + pid))
            if pid in hist and hist[pid].get("status", {}).get("completed") is not None:
                st = hist[pid]["status"]
                if st.get("status_str") != "success":
                    print(n, s, "FAILED", str(st)[:600])
                    break
                for o in hist[pid]["outputs"].values():
                    for im in o.get("images", []):
                        q = urllib.parse.urlencode({"filename": im["filename"], "subfolder": im["subfolder"], "type": im["type"]})
                        open(os.path.join(OUT, "%s_%d.png" % (n, s)), "wb").write(get("/view?" + q))
                break
            time.sleep(0.5)
    print("done", len(jobs))


if __name__ == "__main__":
    names = sys.argv[1].split(",") if len(sys.argv) > 1 and sys.argv[1] != "all" else list(B)
    seeds = [int(x) for x in sys.argv[2].split(",")] if len(sys.argv) > 2 else [11, 22, 33, 44]
    steps = int(sys.argv[3]) if len(sys.argv) > 3 else 6
    run(names, seeds, steps)
