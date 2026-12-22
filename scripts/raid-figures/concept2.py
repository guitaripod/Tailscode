"""Second round of pictures for the bosses whose first mesh was weak, asked for in parts so each part gets the whole grid."""

import sys, concept as c

BODY = (
    "Full body character concept of a video game raid boss, single character, whole body visible from head to feet, front view turned slightly to the side, camera at chest height, "
    "standing upright in a wide A-pose with both arms held far away from the body, both hands open and fully visible, the legs apart, empty space between the arms and the body, "
    "strong readable silhouette, big simple sculpted shapes, stylised dark fantasy collectible statue, hand-painted physically based materials, rich saturated accent colours, crisp detail, "
    "plain flat light grey studio background, soft even frontal light, no cast shadow, no floor, no text, no logo, no frame. "
)
PART = (
    "Single isolated sculpted prop for a video game, one object only, the whole object visible with margin around it, straight front view, big simple sculpted shapes, stylised dark fantasy collectible statue, "
    "hand-painted physically based materials, crisp detail, plain flat light grey studio background, soft even frontal light, no cast shadow, no floor, no character, no body, no text, no logo, no frame. "
)
MORE = {
    "nullbody": (
        BODY,
        "A tall elegant porcelain automaton, slender athletic genderless figure, smooth white glazed porcelain body with fine gold kintsugi cracks, a blank featureless smooth oval face mask with one thin vertical gold line, gold rings at every joint, a long open white and black ceramic coat with stiff tails that reach the ankles, a high ceramic collar, no wings, no halo, no hair.",
    ),
    "nullwing": (
        PART,
        "One single huge angel wing spread wide open to the right, made of many layered long black obsidian sword blades like feathers with thin gold edges, the wing root at the left.",
    ),
    "deadlinebody": (
        c.FREE,
        "A mighty black western dragon standing on four strong clawed legs facing the viewer, chest forward, long thick neck raised high, a big wedge shaped horned head with a long snout and open jaws full of teeth, two long swept back horns, jagged obsidian black scales, glowing violet and orange cracks at the throat and the chest, a long tail curling to the side, no wings.",
    ),
    "deadlinewing": (
        PART,
        "One single huge dragon wing spread wide open to the right, black leathery bat wing with long bony fingers and torn lower edge, glowing violet veins, the wing root at the left.",
    ),
    "zerodaybody": (
        BODY,
        "A hulking hunched war machine robot, a wide round mirror-chrome torso with no neck and no head, only one horizontal glowing red visor slit across the top of the torso, two huge identical rounded chrome shoulder plates with yellow hazard stripes, one on each shoulder, a big round glowing red bomb core with a metal grille in the middle of the chest, a giant steel fist on the left arm, a heavy three barrelled cannon as the right forearm, short thick piston legs with wide steel feet.",
    ),
    "sudobody": (
        BODY,
        "A tall imposing armoured dark sorcerer lord, layered matte black obsidian armour with glowing thin red lines along the edges, a smooth faceless black mask with one vertical glowing red slit, a tall five pointed crown fused to a deep hood, very wide spiked shoulder plates, armoured hands, a long closed floor length robe of heavy dark crimson and black cloth that flares out into a wide bell shape at the ground and hides the feet, no cape.",
    ),
}
c.OWN.update(MORE)
if __name__ == "__main__":
    c.run(sys.argv[1].split(",") if sys.argv[1] != "all" else list(MORE), [int(x) for x in sys.argv[2].split(",")], 6)
