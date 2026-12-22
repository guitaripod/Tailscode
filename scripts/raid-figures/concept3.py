"""The army's soldiers: small, sturdy, readable at the size of a thumbnail, with one red cloth that is dyed in the colour of whoever leads them."""

import sys, concept as c

TOY = (
    "Full body character concept of a tiny video game soldier, chibi proportions, big head, short sturdy body, single character, whole body visible from head to feet, front view, "
    "standing upright in a wide A-pose with both arms held far away from the body, legs apart, strong readable silhouette, big simple sculpted shapes, stylised collectible toy figure, "
    "hand-painted materials, crisp detail, plain flat light grey studio background, soft even frontal light, no cast shadow, no floor, no text, no logo, no frame. "
)
MORE = {
    "footman": (
        TOY,
        "A small knight with a rounded polished steel helmet with a dark visor slit and a short bright pure red plume, steel breastplate over a bright pure red tabard, a short wide steel sword held upright in the right hand, a small round steel shield with a bright pure red disc on the left arm.",
    ),
    "lancer": (
        TOY,
        "A small lancer with a pointed dark bronze helmet with a dark visor slit, a big bright pure red scarf, bronze scale armour, a long straight spear with a large leaf shaped steel tip held upright in the right hand, empty left hand.",
    ),
    "mage": (
        TOY,
        "A small mage in a wide hooded bright pure red robe with a gold hem, the face hidden in deep shadow with two glowing pale blue eyes, a wooden staff with a large glowing pale blue crystal held upright in the right hand, empty left hand.",
    ),
    "archer": (
        TOY,
        "A small ranger with a dark green leather hood, a bright pure red short cape, leather armour with brass buckles, a big curved wooden longbow held upright in the left hand, a quiver of arrows on the back, empty right hand.",
    ),
}
c.OWN.update(MORE)
if __name__ == "__main__":
    c.run(list(MORE), [201, 202, 203, 204], 4)
