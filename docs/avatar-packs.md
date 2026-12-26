# Avatar packs

A pack is a themed set of avatars that belong to no maker: drawn, sculpted, rigged and lit by this repo's own scripts, so
nothing in one is licensed from anybody. It is worn whole, when every model wears the avatar the pack has for it, or one
avatar at a time, given to any model, maker, service or agent. A pack's avatar is a character like the app's own: it
poses, sleeps, waves, stands in the Colosseum and the raid, takes a corner badge and burns at all five levels of power.
Asked for on 2026-12-26, with more to follow; the pictures of a pack are what the app is shown with when it comes out.

## 1. The packs

### Chess Masters

Six pieces in four stones, `ivoryKing` to `rubyPawn`. The **piece** says how strong a model is among its maker's own,
read from the words of its name (`ChessPiece.of`: a maker's largest is its king, the one it is known for its queen, the
quick one a rook, the one that thinks first a bishop, the one that writes code a knight, the smallest a pawn); the
**stone** says who made it (`ChessArmy.of`), and a maker itself is its stone's king. A service and an agent keep their
own avatars, so what runs a model is still told from the model.

### Starmetal Chess

The same six pieces as a real set, `starBlackKing` to `starGreenPawn`: turned and cut from a metal that fell from the
sky, with channels of light let into it, and no face. Asked for on the same day. The piece is read as above; the four
stones become four metals for the same makers (`ChessArmy.forged`), told apart by their light: violet in black, blue in
white, red and green.

An avatar with no face says everything with its light (`SculptGlow`), which is the pack's whole point:

| | The light | The parts |
|---|---|---|
| Level of power | climbs from the foot to the crown and burns whiter, an even dim glow with none | float further off one another |
| Working, thinking | pulses run up it, quick or slow | drift |
| Waiting for you | all of it swells and fades | hops, like everybody |
| Done | flares, then settles | hops |
| Failed | red, and flickers | drop, knocked askew |
| Asleep | an ember that breathes | sit on one another |

The level is the tier the face wears, so it is dark where a person has switched the power off, it climbs in the moment
a transformation lands, and a face that holds still (Reduce Motion) shows it too. The Colosseum and the raid draw the fire
themselves and take it off the face, so they hand it the level apart (`FaceMotion.frame(light:)`). An icon, which says no level, is lit
evenly (`SculptGlow.shown`). The smaller one is drawn the more its light covers (`ramp(of:pixels:)`), or a row's would be lost
in the metal.

### Origami Lanterns

Six animals folded from printed paper with a lamp inside, `indigoDragon` to `roseKoi`, and no face. Asked for on the same
day, as one unlike the two before it. The **animal** says how strong the model is, by the rank a chess piece has
(`LanternAnimal`): a dragon, then a crane, a hare, an owl, a wolf and a koi. The **paper** says who made it
(`LanternPaper`), and a maker's models stay together in every pack: snow with torn gold leaf, indigo with waves, fern with
rings and rose with hemp leaves, four prints that are centuries old and nobody's.

It says everything with its light too, by the table above, and the light is a lamp's and not a channel's: it starts at the
belly, where the lamp hangs, and spreads through the paper as the level rises, until the tips of the wings have it
(`SculptGlow.strength(at:_:from:)`). In place of floating apart, the paper opens: wings, ears and fins unfold by the level
(a limb of kind `unfold`). A lamp turned down leaves the paper its own colour, so one asleep is still told from another.

## 2. What is held to

- **A raw name never changes.** It is in the choices on every device and every server (`MarkLookLedger`, key `pack` for
  the whole set). A pack is added, never renamed or taken away; a version that does not know one keeps it as it was
  written.
- **The person's own choice wins.** A pack worn whole stands under every choice for a model or a maker and undoes none.
- **Free to look at, Pro to put on** (`AvatarGate`), where the app sells Pro: asked at the press that puts one on, never
  of one that is worn, taken off or chosen on another device, and never in the demo world. Linux and the direct Mac
  build sell nothing.
- **No company's logo, letter, mascot or name**, and nothing out of a film, a game or a book somebody owns. Pick a theme
  that is nobody's: chess, the planets, tools, weather, the deep sea.
- **Clear of the fire.** `BrandMarkTests` measures each colour against every level's flames in every theme; an avatar that
  sinks into its own fire fails there. The red pieces had to be moved twice.

## 3. How one is made

1. **Draw** it in `scripts/cast` (`chess.py` is the model): outlines in the 24-unit box, one part to each thing that
   moves, eyes as eyes. `sheet.py` draws them all to look at and `write.py` writes them to `BrandMark+Outlines.swift`.
2. **Sculpt** it: an entry for each in a `dress_<pack>.py`, then `fire.sh OUT 256 name…` and `pack.py`
   (`docs/sculpted-icons.md`, 4). OUT is large; keep it off `/tmp`. Then `python3 scripts/embed-art.py`.
3. **Name** it in Core: the cases in `BrandMark` with their names and colours, and a case of `AvatarPack` with its
   shelves, its cover (who stands on its row), its podium (who stands on its page, at which level) and the rule that
   says what a model and a maker wear. Every screen on every client is made of those.
4. **Look** at it: the three clients' pages in light and dark (`docs/pictures-and-icons.md`, 5), then
   `swift test --filter 'AvatarPack|BrandMark|Sculpt|Face|MarkLook'` and `TAILSCODE_SELFTEST_ONLY=icons` on Linux and
   the Mac, which wear every pack there is.
5. **Translate** the names.

Twenty-four avatars add about 2.5 MB to each app.

**A pack does not have to look like the cast.** One that is not clay with eyes brings a script of its own in place of
steps 1 and 2, as Starmetal Chess does: `starmetal_plan.py` has the outlines a lathe turns as numbers, `starmetal.py`
draws them flat and `sculpt/forge.py` makes them in Blender. It leaves what `fire.sh` leaves, so `pack.py` and everything
after it is the same:

```
blender -b -P scripts/cast/sculpt/forge.py -- OUT 224 starBlackKing starWhiteQueen …
```

All twenty-four take about two minutes on the workstation's card. Two things are its own. A character drawn with no eyes is `BrandMark.faceless`, and
one with a `MarkCharacter.light` is drawn in two layers a part: the metal, and a layer of kind `vein`, which is only how
bright each bit of light is. The colour and the strength are the app's, worked out for every corner in every frame, so
no level needs a picture of its own. A part that floats is a limb of kind `hover`.

Origami Lanterns is made the same way by scripts of its own: `lantern_plan.py` has every animal as folded sheets in space,
`lantern.py` draws the outline those sheets have from the front, so a fold that moves is moved in both, and
`sculpt/fold.py` prints the paper, folds it and lights it. Judge an animal by its outline at 24 points first: the crane was
folded four times, because with its neck and tail up it is a tulip.

## 4. The welcome

The first screen of every client offers the packs beside the app's own cast as a table (`WelcomeAvatarTable`, one on
each, over Core's `WelcomeAvatars`): a row for every set, a column for every level of power, and in each place one of the
set alive at that level, drawn by the painter a chat's face is drawn by. A press wears the set. It stands under the ways
into the app and over the choice of theme, because neither is a step: whoever wants to begin never has to pass it. A row
that is Pro's says so with a lock where the app sells Pro, and asks only at the press. A pack added to `AvatarPack` is a
row there with nothing more to do; it needs a `podium` of five at five levels and a `line` of a few words. In a window too
narrow for a table each row's avatars stand under its name.

See it: `scripts/dev-linuxapp.sh start --fresh --drive '1500:frwelcome=installing'`; on the Mac `--open welcome:installing`
with `CFFIXED_USER_HOME` at an empty folder, or the servers it knows are shown instead; on a fresh simulator
`TAILSCODE_WELCOME_SCROLL=avatars`.

## 5. The pictures it is shown with

The sculptures are whole models, not pictures of one side, so a pack is staged as a scene.
`scripts/cast/sculpt/tableau.py` stands them on a board, each in the fire of a level, with the app on phones among them:

```
blender -b -P scripts/cast/sculpt/tableau.py -- OUT scripts/cast/sculpt/tableaux/chess.json board.png 3840 256
SCREENS=<framed shots> blender -b -P scripts/cast/sculpt/tableau.py -- OUT scripts/cast/sculpt/tableaux/chess-phones.json phones.png 3840 256
```

OUT is what `fire.sh` or `forge.py` left; a forged piece is staged from its own `piece.blend`, lit and lifted as its level
has it. `tableaux/starmetal.json` is its board, `tableaux/starmetal-levels.json` one king at every level and
`tableaux/starmetal-phones.json` the app among them. A plan says who stands on which square and at which level, and where
the eye is; `fire` dims the flames or leaves them out, and `halo` has what burns spill round itself. Star metal is lit from
within, so its scenes have no flames: drawn round it they flatten it. The lanterns have none either, and stand on `water`
in place of the board: `tableaux/lantern.json` is all of them at night, the cranes flying, `tableaux/lantern-levels.json`
one dragon at every level and `tableaux/lantern-phones.json` the app among them. Look at one at 1600 and 32 samples, about fifteen
seconds, before the large one. Twenty-one pieces take 7 GB with those far off at
`fine: 4`; at 1 they take more than the machine has to spare.

Every set together is `tableaux/mix.json`: the cast and the chess men on the board, the lanterns hanging over it at the
third level, no flames. The same people stand in the store's pictures as portraits (`marketing/cast`,
`scripts/cast/sculpt/portrait.py`), where `CAST_LEVEL` says how far a pack's light has climbed: 5 for star metal, 3 for
paper, which goes flat above it.

The demo world shows no single set: it wears `MarkLooks.mixed`, thirteen models given one avatar after another out of
every set, because that is what the sets are for. `AvatarMixTests` holds it to every set and to
the demo's own lists. `MarkLooks.mixedLocal` puts thirteen models nobody makes on top of it, for a store's picture of the
Avatars page. A new pack gets two or three places in each, and in `FAMILY` of `scripts/cast_stage.py`.

The shots of the app: the demo world as it is, or with `TAILSCODE_WEAR_PACK=chess` for one pack, on an iPhone, framed with `frames`; the Linux window
with `scripts/landing-linux/outer-rim.sh <out> pack avatar worn`; the Colosseum with
`colosseum-render --pack chess --size 1920x1080 --scale 2 --agents 6 --at 18.8 --out war.png`, a second at which all six
stand on their stages.
