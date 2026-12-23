"""Third round: two bosses given a joke of their own for a shape. The kernel that panics is a kernel of corn, and null is a robe nobody wears under the sign for nothing."""

import sys, concept as c
from concept2 import BODY

MORE = {
    "panic": (
        BODY,
        "A gigantic furious corn cob creature, its whole body and head are one single huge thick golden corn cob with big round glossy kernels in rows, wide heavy brows and a jagged angry mouth carved into the rows of kernels, small eyes glowing hot orange, a burst of big fluffy white popcorn erupting out of the top of its head like an explosion, white popcorn bursting out of both shoulders, long green corn husk leaves peeled back and hanging around the waist like a torn kilt, two huge arms of thick braided green corn stalks that end in big heavy fists of golden kernels, two short thick legs of braided green stalks with wide root feet, thin glowing orange cracks of heat between the kernels.",
    ),
    "nullbody": (
        BODY,
        "A tall menacing headless porcelain giant, one solid statue of smooth white glazed porcelain with fine gold kintsugi cracks, slender waist, very wide shoulders under a mantle of big overlapping curved porcelain plates like the petals of a closed flower, a high flared collar filled with solid glossy black stone and nothing above it, absolutely no head, a very long heavy porcelain gown of tall vertical folds that reaches the ground all round in a wide bell and hides the feet completely, long narrow arms with black ceramic gloves up to the elbow and long elegant fingers, a black ceramic breastplate with a thin gold rim, no belt, no shoes.",
    ),
}
c.OWN.update(MORE)
if __name__ == "__main__":
    c.run(sys.argv[1].split(",") if sys.argv[1] != "all" else list(MORE), [int(x) for x in sys.argv[2].split(",")], 6)
