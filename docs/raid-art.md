# The raid's figures

Thirteen bosses and four kinds of soldier, made from scratch for the raid (`docs/raid.md`). Nothing in them is taken from a game, a film or anybody's model: every one began as a sentence, and the sentences are in `scripts/raid-figures/concept*.py`. A figure is also looked at for whom it might remind somebody of, and made again if it is anyone: the first Kernel Panic was a berserker with hair of green flame and the first Null an angel with one dark wing, and both had been seen elsewhere. The kernel that panics is a kernel of maize now, and Null wears the sign for nothing where a head would be.

## What ships

| Folder in `CRaidArt` | What is in it | Size |
|---|---|---|
| `boss/` | for each boss `<name>.rbm` (18,000 to 24,000 triangles, 16 to 26 bones, four bones a corner) and four pictures: coat with what shades itself, carving, stuff (how rough, how much metal), glow | 21 MB |
| `army/` | `troops.jpg` and `troops.alpha.jpg`: four kinds of soldier in five poses from two sides, 224 pixels each | 0.4 MB |

`RaidFigure` reads an `.rbm`, `CPicture` (stb_image) the pictures, on every platform, on a thread of their own. Nothing red on a soldier is red on the screen: it is dyed in the colour of the hero it follows.

## How one is made

All of it runs on one machine with a GPU, out of `scripts/raid-figures`. Copy that folder to a disk with room (everything is written beside the scripts), start ComfyUI on port 8188, and put what Python needs beside them: `uv pip install --no-deps --target py opencv-python-headless` for the system's Python and `uv pip install --no-deps --only-binary :all: --python-version 3.13 --target pyb xatlas` for Blender's own, with numpy, scipy, Pillow and torch on the system.

1. **A picture.** `concept.py`, `concept2.py`, `concept3.py`, `concept4.py`: FLUX.2 klein 4B, four seeds a sentence. One is chosen by eye: whole from head to feet, arms away from the body, one clear light.
2. **A sculpture.** `mesh2.py <name>:<picture's seed>[:<seed>]`: BiRefNet cuts it out, TRELLIS.2 carves it at 1536, about a minute and a half each.
3. **One closed skin.** `solid.py` fills it with voxels, keeps what hangs together and draws one skin round it, 18,000 triangles, with charts of its own.
4. **The carving and the paint.** `bake.py` (Blender) bakes what the 600,000 triangles had onto it, and `project.py` lays the picture back over it from the front, fitted to within a pixel or two, since the sculptor's own colours are soft. `make.sh <name…>` does 3 and 4.
5. **What is thin.** Wings and Null's sign come out of a sculptor as lumps, so `relief.py` cuts them straight out of their picture as two curved sheets (the sign's picture is drawn, not painted), and `join.py` puts them on. A cloth that comes out with dents is filled in `solid.py` (`DENTS`) and its carving read softly in `join.py` (`CALM`).
6. **Bones and dress.** `grid.py <name>` draws the figure front and side under a ruled grid. Its joints are read off that and written into `rigs.py`; what glows, what is metal and how rough it is into `looks.py`. `pack.py <name> <folder>` works out which bone holds which corner by walking through the solid, never through the air between an arm and a hip, and writes the files.
7. **Soldiers.** `troops.py <folder>` stands the four of them in their poses and draws the sheet.
8. `python3 scripts/embed-art.py` lists the new files for the compiler, and `python3 scripts/raid-pack.py --upload` publishes them for the iPhone and the iPad (`docs/app-size.md`). `colosseum-render --raid <name>` with `TAILSCODE_RAID_ART=<folder>` shows one in its fight without any of that.

| Figure | Picture | Sculpted with |
|---|---|---|
| regression | `regression` 33 | 42 |
| daemon | `daemon` 22 | 42 |
| leak | `leak` 33 | 42 |
| sudo | `sudobody` 101 | 42 |
| duck | `duck` 22 | 42 |
| legacy | `legacy` 22 | 42 |
| creep | `creep` 11 | 7 |
| panic | `panic` 303 | 7 |
| conflict | `conflict` 33 | 42 |
| loop | `loop` 33 | 42 |
| zeroday | `zerodaybody` 105 | 42 |
| deadline | `deadlinebody` 102, wings `deadlinewing` 106 | 42 |
| null | `nullbody` 324, a drawn sign | 42 |
| footman, lancer | 204, 204 | 42 |
| mage, archer | 203, 204 | 7 |

The mage's staff and the hand on it are drawn by `troops.py`, because the sculptor left them hanging in the air.

## Licences

| Used for making them | Licence |
|---|---|
| FLUX.2 klein 4B | Apache-2.0 |
| BiRefNet | MIT |
| TRELLIS.2 | MIT |
| DINOv3, which TRELLIS.2 looks with | DINOv3 licence; what comes out is not held by it |
| Blender, xatlas, OpenCV | GPL, MIT, Apache-2.0; tools only |
| stb_image, which ships | public domain or MIT |

The figures themselves are the app's and carry its licence.
