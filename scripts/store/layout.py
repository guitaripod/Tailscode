"""What stands on each of the store's panels, as `marketing/store/panels.json` lays it out.

A device says what all its panels have in common: their size, the type their words are set in, how the device stands in
them, how a lifted part looks, what the lake is seen from. Where its set comes in several shapes, as the iPad's and the
iPhone Duo's do, `shapes` says it for each of them and a panel names its own. A panel then only holds what is its alone.
"""

import json
import pathlib
import typing

STORE = pathlib.Path(__file__).resolve().parents[2] / "marketing/store"
COMMON = ("size", "words", "device", "lift", "lake")


class Panel(typing.NamedTuple):
    """One picture of the store's set, with everything its device and its shape say already in it."""

    device: str
    id: str
    told: dict

    @property
    def name(self) -> str:
        """What the command lines and the folders call it."""
        return f"{self.device}/{self.id}"

    def among(self, names: list[str]) -> bool:
        """Whether it was asked for, by its name, its number or its device's name; every panel is when none was."""
        return not names or any(self.name == one or self.name.startswith((one + "/", one + "-")) for one in names)


def merged(*layers: dict | None) -> dict:
    """One dictionary over another, key by key."""
    out: dict = {}
    for layer in layers:
        for key, value in (layer or {}).items():
            out[key] = merged(out.get(key), value) if isinstance(value, dict) and isinstance(out.get(key), dict) else value
    return out


def panels() -> list[Panel]:
    """Every panel there is, in the order the store shows them."""
    sets = json.loads((STORE / "panels.json").read_text())
    return [
        Panel(device, panel["id"], merged({key: made[key] for key in COMMON if key in made}, made.get("shapes", {}).get(panel.get("shape")), panel))
        for device, made in sets.items() for panel in made["panels"]
    ]
