# The sculpted characters

A hundred and thirty-seven characters (`BrandMark`): sixty-five stand for the makers, the agents and the services, and
seventy-two are the packs of avatars (`docs/avatar-packs.md`). Each is drawn twice. The
**drawing** is outlines in one ink (`scripts/cast`), and the rig that brings it to life moves its parts. The
**sculpture** is the same character modelled, clothed in fur, feather, metal or glass and lit in Blender, cut into the
same parts and moved by the same rig, so a choice of avatar, a pose, a level's fire and a corner badge work on either
without knowing which it is. Asked for on 2026-12-24.

## 1. Which one is seen

The sculpture, wherever a character has 16 pixels of the screen or more (`SculptStudio.leastPixels`, chosen by eye from
every character at 16 to 48). The drawing is what is left:

- a mark in one ink on something coloured, a button or a banner (`stencil`, the banners' dye);
- the widgets and the Live Activity, whose process the pictures are not given to;
- Ironwit, who is a stove and was not sculpted;
- everybody, in a build that was not handed the pictures. Core never links them: a client calls `CastArt.register`
  (`CastShelf.open()` on Apple, `SculptPaint.install()` on Linux) before it draws anything.

A face that has settled steps back by its strength alone, a fifth at the most (`FaceMotion.doze`): a drawing is faded
by more than half and still reads as ink, a sculpture faded so looks like a ghost.

A character whose large page has not been read yet is drawn from its small one at once, and again when
`SculptStudio.didRead` says so.

## 2. What ships

`CCastArt`, 12.5 MB for all of them, compiled into the apps (`#embed`, listed by `scripts/embed-art.py`):

| File | What is in it | Together |
|---|---|---|
| `small/<name>.cast` | the net (which part every cell belongs to, where its corners stand and how far toward the eye), and a page a quarter of the large one's size | 2.2 MB |
| `large/<name>.color.jpg`, `.alpha.jpg` | the page: every part laid side by side, 1024 wide and as tall as it takes, 21⅓ pixels to a unit of the 24-unit box | |
| `large/<name>.normal.jpg` | which way every bit of it faces, at half that | 10.2 MB with the two above |

`CastSculpt` reads a `.cast`. A part is a net of cells about three units across rather than one square, for three
reasons: a character bends as one (`MarkRig.Bend`), a cell that is empty is not drawn, and the corners stand at
different depths, so a character that looks aside turns its head (`SculptPose.turn`): what is nearer goes further.
An eye that shuts is squeezed to a third and then becomes its lid,
a slender line hanging low; one that is shut, glad or crossed has a part of its own.

The metal pieces of Starmetal Chess have no eyes and a second layer to every part, a `vein`: how bright each bit of the
light in it is. `SculptGlow` says how strongly that burns at every height and in which colour, or, for the paper of Origami
Lanterns, at every distance from the lamp; both painters lay it over
the metal in the light's own colour, white where it is hottest, and in the Colosseum it is lit by nothing but itself.

## 3. How it is drawn

`MarkRig` answers a `SculptPose` with every frame of the drawing: where each part is moved to, what bends all of it and
what the eyes do. From there:

- **Lists, chats, icons, menus** (`SculptStudio`, `CPicture/sculpt.c`): the processor lays the cells over one another
  into a small picture, bilinear, in whole numbers, blue first and weighed by its cover, which is what Cairo and Core
  Graphics lay fastest. Pages are kept at the size they are drawn, 24 MB of them at the most, the one looked at longest
  ago let go of first, and all of them on a memory warning.
- **The Colosseum and the raid** (`ColosseumCast`): a character has a page on the GPU as fine as it is drawn, read on a
  thread of its own and sent over 1.6 MB a frame at the most; whoever stands there meanwhile is drawn as a drawing, and
  the world stays in its mist for up to 0.6 s rather than show that on the way in. Sixteen can have a page at once. Whoever is in
  either room is posed on a sheet of its own (`ColosseumCasting`), colours in the left two thirds and the way
  they face, half as large, in the right one, as often as the faces are drawn, and `fs_face` lights that anew in every frame: by the moon, by the lamps' light looked
  up on the side a bit of skin faces, and along its edge. A blow lights the side it lands on. Nothing in the room is
  drawn from the pages but that sheet.

Measured on release builds: see the numbers in `docs/colosseum.md`.

## 4. How one is made

Out of `scripts/cast/sculpt`, on a machine with Blender 5 and an OptiX card; about a minute and a half for all of them.

1. **Clay** (`clay.py`): a drawing's outline is blown up into a solid, part by part, as a field of distances: how round,
   how deep, how far apart, what grows out of what.
2. **Dress** (`dress.py`, `dress_creatures.py`, `dress_workers.py`, `dress_places.py`, `dress_chess.py`): one entry a character. What each
   part is made of and what is added to it: fur with a pattern, feathers in rows, scales, glass, cloth, rivets, eyes with
   a wet shine. The colours stand clear of the flames a level burns in, as the flat ones do.
3. **Mould** (`mould.py`) turns that into meshes and a list of layers. A part may never ride an eye's run, which it
   refuses: that part would vanish when the eye shuts.
4. **Kiln** (`kiln.py`): Cycles draws every layer on its own, with what the others throw on it, its cover and its
   normals. `glaze.py` takes a layer out of the light and the haze round it.
5. **Pack** (`pack.py`) lays the layers on a page, bleeds their colours past their edges and writes the net.
6. `python3 scripts/embed-art.py` lists the files for the compiler; `--check` says whether that was forgotten.

For print, the store and the site, `CAST_UNIT=48 fire.sh OUT 256` fires them larger and
`CAST_UNIT=48 python3 portrait.py OUT FOLDER [name…]` lays each together at rest, 1728 square with nothing behind it.

`fire.sh OUT SAMPLES [name…]` does 1 to 4; `sheet.py` draws a sheet of them on dark and light to look at. No company's
logo, letter, mascot or name may be in one, which is the rule for the drawings too (`docs/pictures-and-icons.md`).

## 5. Trying it

- `TAILSCODE_CAST_ART=<folder>` reads the files from a folder instead, on every client and in `colosseum-render`; a
  folder that is not there shows the drawings, for comparing the two. Look at both once before believing a number.
- `colosseum-render --icon claude=hermes+byteDance --agents 6 --at 14.4 --out war.png`.
- The Linux app films them: `facefilm=<folder>:<characters, or all>:<poses>:<seconds>:<side>` as a `TAILSCODE_DRIVE`
  verb writes a character acting out a pose as numbered pictures, thirty to a second, with nothing behind it.
  `scripts/cast-takes.py <takes> <out>` cuts such takes into loops for the site.
- `SculptTests` holds the files to the rigs (every part rides a run, every sculpture at rest fills its drawing's shape),
  `ColosseumCastTests` what the GPU is sent and that it is let go of.
