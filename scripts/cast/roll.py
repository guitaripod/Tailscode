"""Everybody there is to draw and to sculpt, by the name Core knows them under."""
from chess import CHESS, PIECES
from creatures import CREATURES
from lantern import LANTERNS
from places import PLACES
from starmetal import STARMETAL
from workers import WORKERS

GROUPS = [("makers", CREATURES), ("programs", WORKERS), ("services", PLACES), ("chess", CHESS), ("starmetal", STARMETAL), ("lanterns", LANTERNS)]
CAST = {name: make for _, group in GROUPS for name, make in group.items()}


def acts_as(name):
    """The case of Core's MarkCharacter that says how somebody moves: a piece of any army moves as the piece does."""
    return next((piece.lower() for piece in PIECES if name in CHESS and name.endswith(piece)), name)
