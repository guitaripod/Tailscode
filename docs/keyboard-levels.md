# Levels on the keyboard

Asked for on 2026-12-23, in two messages: "what if volume buttons changed effort level when you're in
the composer?", and then "something that looks like it's part of the keyboard with an extremely
polished and well designed for the faces mode chosen like super". This is the look, the design and the
mocks, written before the code, and then what building it on the real keyboards changed.

## 1. What was looked at

- **The volume buttons.** App Review 2.5.9 rejects an app that changes what they do, and the one way
  round it (watch the system volume and put it back) fights the music and the calls that own it. Not
  built. What was good in the idea is that the hand is already there while it writes, and there is one
  thing closer to a writing thumb than the volume button: the keyboard.
- **The pill in the box.** Its effort half opens the rail, slides sideways a rung at a time and charges
  under a held finger. It is 34 pt tall, stands above the keyboard's upper edge between the plus and the
  microphone, and says the level in five bars. It is the right control for a glance and a small target
  for a thumb in the middle of a sentence.
- **What the system lets an app put on its keyboard.** One view over the keys (`inputAccessoryView`),
  which lives in the keyboard's own window, comes and goes with it and is not clipped by it. Since
  iOS 26 the keyboard is a sheet of glass, and what that view draws below its own foot lies behind the
  glass and shines through every key. Before iOS 26 the keyboard is a flat slab and nothing does.
- **The keyboards themselves**, measured off iOS 18.7 on an iPhone XS, 26.5, 27.2 and 27.3 on
  simulators, dark and light, on phones 375, 402 and 420 pt wide and an iPad mini (§5).

## 2. Principles

1. **It is a row of the keyboard, not a bar on it.** Same panel, same corners, same margins, same gaps,
   same keys, same ink. A person who does not know the app takes it for Apple's.
2. **One agent, standing on the key of its level.** Nobody has to read the row to know what is in force.
3. **Nothing moves under words being written.** Every motion answers a finger, a pick or a send, each
   for under a second.
4. **The same blow.** A level picked here is the pick the box, the window, the hand and the sound
   already answer, on the same frame. The row takes part in it and adds no event of its own.
5. **The style draws it.** The row asks `Power.current` for a light (`PowerBacklight`) and never knows
   which design answered.
6. **No row is better than a row in the way.** Where there is no keyboard on the glass, or no room over
   it, there is none.

## 3. The design

- **The row**: 48 pt fused to the keyboard's upper edge, one key for every level the model takes, cold
  to hot. Keys 37 pt tall, cut by the keyboard's own margins; the outermost two are rounded with the
  panel's corners.
- **The key in force** is a cap of glass over its form's light, rimmed in the form's metal. The chat's
  own agent stands on it, alive, in that form, and the level's word stands small at its foot. At rest
  (low, none) it is only a cap of another grey, as a shift key held down is.
- **The light** pools from that key under every other key of the keyboard: gold for Super 1 to 3,
  further each time, crimson for God, blue for God Blue. It holds still.
- **A press** pops a balloon out of the key, as a letter's does, only as big as the agent it holds up in
  the form it would take, with the form's name in the style's lettering and the level's own word. A
  finger that slides on takes agent, balloon and light along the row with a tick a key. One that leaves
  the row chooses nothing.
- **Let go**, the agent lands on its key with the blow of that pick: at once for the first forms, after
  the gather they share with the box for the higher ones. The key gives and flashes white hot, its
  neighbours are pushed aside, and a wave of the light runs out under the whole keyboard with what the
  form strikes along its way, lightning or glitter. The box's own light sets out from over that key and
  not from its middle.
- **A level picked anywhere else** (the pill, the rail, a charge, a preset, a model that moved, the word
  that summons ultracode) walks the agent to its key and lands it the same way. A message sent at a
  higher power throws the wave once more.
- **On a flat keyboard** (before iOS 26) no light passes the seam, so it dies away at the row's foot.
- **No row** for hardware keys, a floating keyboard, a phone on its side, less than 210 pt left over the
  keyboard, a model with one level or more than eight, or with the area off.
- **Settings › Power levels** gets the keyboard as an area of its own, with its switch, strength and
  style, and the live stage stands on a small drawn keyboard whose row is the page's level picker.

## 4. Mocks, and what looking at them changed

`docs/keyboard-levels-mocks/`: three rounds, drawn over shots of the real keyboard with faces exported
from Core (`mock.html`, `set.js`; the faces and the shots are not kept).

- **Six faces are a crowd.** `round-1.png` put the agent on every key: in one ink, in full colour, or
  dimmed. In colour the five others shouted over the one in force; in one ink they were six of the same
  small robot, and which was lit was the only thing they said.
- **Engraving the forms on the keys did not save it.** `round-2.png` cut each form into its cap as a
  legend, aura and all. Beautiful at three times the size and mud at one: a letter key says one thing,
  in one weight.
- **One agent and plain words** (`round-3.png`): the levels are words in the keyboard's own face, and
  the agent is the only thing on the row with a colour. Now it can move, since there is only one of it,
  and a pick is somebody going somewhere.
- **A wide lit key with the form's name on it** moved every other key on each pick. Keys do not move.
- **Colour ticks under the words** (xhigh in round three) read as spelling mistakes.
- **The balloon was empty in round two** and the agent stayed small on its key under the finger. It is
  the agent's stage now, and the row under it is empty while it is held up.
- **54 pt was a bar, 48 is a row.**

## 5. The keyboard, measured

What sells the row is that nobody can find the seam, so nothing about it is a guess. Everything below is
read off screenshots of Apple's own keyboard and lives in `KeyboardFinish`.

| | iOS 26 | iOS 27 | before, and iOS 18 |
|---|---|---|---|
| Shape | glass, upper corners the system's continuous curve at 27 pt | the same | a flat slab, square |
| Ground over an empty screen, dark | 23 | 32 | 43 |
| Ground, light | 226 228 232 | 226 227 232 | 209 212 219 |
| Letter key, dark | white at 16 % | the same | white at 30 % |
| Key corner, gap, outer margin | 8.5, 6⅓, 6⅔ pt | the same | 5, 6, 3 or 4 pt, over a 1 pt shadow |
| Light on the edge | three thirds of a point, 16, 12 and 8 % white in the dark, gone 29 pt down the corner | 13, 10 and 7 %, gone at 20 pt, over a hair of shadow outside it | none |
| Of a light behind it, passes | 18 % dark, 26 % light | 10 %, 13 % | nothing |
| and its colour deepens | 2.3 times, 1.7 | 2.9 times, 1.6 | |

- **The glass is a colour filter.** A gold light behind it comes out deeper and darker than a gold light
  under a grey panel, so a row painted as Apple's panel over the same light stepped by up to 28 levels at
  the seam. Six levels of light at five places on each keyboard fit one small model (how much passes, how
  much deeper, what black comes out as) to within a level or two, so the row paints its light in the
  colours that glass would give it (`KeyboardFinish.seen`). What is left of the step is 2 levels at worst
  on iOS 27 and 6 on iOS 26.
- **For a person who asked for less transparency or more contrast** the glass turns opaque, in the flat
  keyboard's greys and with no light on its edge. What lies behind it then only smears it one flat tint,
  so there is nothing behind it: the light goes out at the row's foot, and no letter is read over it. The
  light itself painted on opaque grey was a gold bar with white words on it, so there, as on the flat
  keyboard, three tenths of it lie on the ground, about what the glass would have shown.
- **The upper edge** of the row is within three levels in 255 of Apple's, along the top and down the
  corners, on both systems, dark and light.
- **A real screen agrees with the simulator.** The glass numbers come from simulators. Two screenshots of an
  iPhone Air on iOS 27, one with the chat dimmed behind its keyboard, give the same outline to the pixel, a
  ground two levels off, and 13 % of what lies behind let through, the number the row is painted with. Only
  the light on the edge is some ten levels brighter there. The row itself has stood on an iPad mini's own
  screen, at rest and at max, as it does on the simulator, but not over Apple's keys: a system alert stood
  over the app, and under one iPadOS leaves the keys out, with the row or without it.
- **What a person sets for the system's glass** reaches the keyboard in part. iOS 27's amount of Liquid
  Glass changes every other glass and not the keyboard's, which is the same to the pixel at none, half and
  all of it. With **Show Borders** the light goes off the edge and a white line runs round the glass, 90 % of
  a pixel outside it and 40 % of one inside, dark and light, on both systems, and none round an opaque one.
  `UIAccessibility.buttonShapesEnabled` tells of it, so the row wears the same line. The keyboard keeps its
  own along the seam, over anything a row puts there, so the two read as two sheets with a line each.
- **iOS 26's Tinted glass is not followed.** It lets half as much light through in the dark and a quarter as
  much in the light, so under a lit key the row is brighter than the keys below it. An empty screen comes out
  the same but for a few levels of blue. No public interface tells an app which of the two was chosen.
- `UIDesignRequiresCompatibility` in a copy's Info.plist has iOS 26 give it the old keyboard, and
  `TAILSCODE_KEYBOARD=flat` (DEBUG) dresses the row for it, which is how the row was matched to iOS 18
  without an iOS 18 simulator.

## 6. What building it changed

- **The light lies in two pieces.** One on the row, over its panel, in the glass's colours, and one behind
  the keyboard in its own. They are placed by the same numbers and moved by the same keyframes, so they
  are one light cut in two.
- **A white front reads as fog.** The wave's front was white hot in the first films. Through the glass it
  was a grey smear, so its hottest is still its own colour.
- **A row folded to nothing keeps its height.** On its side a phone has no room for the row. Shrunk to 0
  it was still counted in the frame the keyboard announces, and the box hung 48 pt over the keys. Taking
  it off with nil while the keyboard is up does the same there, and so does taking it off mid-turn. It is
  handed an empty view once the keyboard has said where it stands, and then the frame is true.
- **An animation sets out from where the layer was last drawn.** The balloon slid in from the agent's old
  key instead of growing out of the pressed one: a layer moved and then animated in one turn starts from
  the last frame on the glass. Its start is given now.
- **The caps of the flat keyboard were too dark** with a layer's own shadow under them, which shows
  through a key that lets the ground through. The shadow is drawn as the sliver that shows below the key.
- **The keyboard's lower corners are the screen's**, and every device has its own: 62 pt on a phone, 47 on
  the new iPad mini, 32 on the other iPads, none on a phone with a Home button, two different ones on an
  iPhone Duo. A guess left a sliver of bare light outside the keyboard on the mini. The light behind it is
  now cut by a corner configuration that takes its lower corners from the screen.
- **Two clocks tear a landing in two.** The agent's fall set out with the frame that drew it and the key's
  flash by the clock, so a phone slow to draw the pick flashed the key before the feet were on it.
  Everything a landing does is timed by the clock now, from the finger lifting (`CALayer.bring`, `fly`).
- **A floating keyboard docked again** leaves the message box 220 to 290 pt above the keys on the iPad
  simulator of iOS 26.5, with the row, with the area off and with nothing put on the keyboard at all. It
  is the system's own slip, so nothing here works around it. On iOS 27 it docks where it should and the
  row comes back with it.

## 7. Where it lives

- **Core** (shared, tested in `PowerDeckTests`): `PowerDeck` (which keys, which is lit), `PowerDeckLayout`
  (where they stand, which one a finger is on, where the balloon goes), `PowerBacklight` and its wave,
  `PowerPress` (when the agent lands and what the landing does), `KeySparks` (the lightning and glitter a
  style may strike), `PowerArea.keys`, and the module `PowerStyle.keys`, Super's in `SuperKeys`.
- **iPhone and iPad** (`Tailscode/PowerDeck`): `PowerKeyboard` keeps the row on a box's keyboard,
  `KeyboardPlace` says where one may stand, `PowerDeckRow` is the accessory view, `PowerDeckView` the row
  itself, with `PowerDeckCap`, `PowerDeckBalloon`, `PowerDeckLight` and `DeckPanel`, and `KeyboardFinish`
  what all of them are painted with.
- **Parity**: one capability (`effortKeys`). A desk is typed on with keys of its own, so Linux and the Mac
  answer it as not applicable.

## 8. How it is checked

The composer's walk (`TAILSCODE_COMPOSE`, `docs/input.md` §8) has verbs for a finger on the row:
`hold:<n>` presses a key or slides to it, `let` lets go, `tap:<n>` does both, `keys:<name>:<times>`
picks every level in turn and logs what each press and landing cost and how long the agent took to wear
the key's form, and `turn:side` and `turn:up` turn the device. `TAILSCODE_TRANSFORM_PACE=0.35` slows the
landing for a film. `TAILSCODE_SAMPLE=1000 TAILSCODE_SAMPLE_RAW=levels` profiles the landings and what
follows each, for `scripts/name-samples.py` to name off the phone. To match a new system: shoot
the row at every level, dark and light, and compare the ground 6 pt above the seam with the ground 5 pt
below it between the keys. Then shoot the keyboard bare (the area off) for its edge. `xcrun devicectl device
settings appearance --device <udid>` sets Show Borders, the amount of glass, transparency and contrast, on a
simulator too, and `simctl` has only the last.

## 9. What it costs

On an iPhone XS with iOS 18.7, the oldest phone it runs on, in the demo chat, with a film playing beside it
in every run:

| | with the row | without |
|---|---|---|
| A key typed with the box lit, half of them within | 7.9 and 8.1 ms | 8.7 and 9.0 ms |
| 95 in 100 within | 12.4 and 13.2 ms | 14.1 and 11.6 ms |
| A key typed at low, half of them within | 11.1 to 13.2 ms | 12.7 and 13.8 ms |
| The app with the keyboard up and nobody typing, at ultra | 7.9 % of one core | 5.5 % |
| the same at low | 10.0 % | 8.1 % |
| The system's compositor meanwhile, at ultra | 51.5 % | 53.1 % |
| the same at low | 43.5 % | 39.4 % |
| Making the row, once, the first time a box is written in | 8 to 16 ms | |

A pick, on the same phone, half of the picks within, before and after 23 December's pass over it:

| | when it was built, two runs | now, seven runs |
|---|---|---|
| A key pressed, to everything laid out again | 5.0 and 5.4 ms | 2.9 to 3.6 ms |
| The agent wearing the pressed key's form | not measured | 18 to 36 ms after the press |
| Let go, to everything laid out again | 41.7 and 44.0 ms | 15.4 to 18.6 ms |
| the same, 95 in 100 within | 55.9 and 56.0 ms | 19.8 to 26.6 ms |
| Time the screen fell behind over ten picks | 598 and 672 ms | 184 to 423 ms |

- **Typing pays nothing for it.** Nothing of the row runs for a key typed: whether the words ask for
  ultracode was read already, and the row is only told when the answer changes.
- **Standing still, it costs the agent on the key**, a second living face beside the one in the chat's bar:
  about 2 % of one core. Its light costs the compositor nothing that can be told from the film. What a phone
  with a glass keyboard pays for the light behind it has not been measured.
- **Most of what a pick cost was never the row's.** The chat's bar was built again, twice, around a menu that
  had not changed; every point of every streak along the box's edge made nine closures to choose one of
  (`EdgeLoop.point`); the whole conversation was built again in the same frame for a word in its brains'
  headers, and now is in the next; and the model's half of the pill was dressed again for a level. What is left
  is spread thin, and the largest part of it is the two writes that keep the level, which wait for the system.
- **The phone's clock decides the number.** With another core kept busy a landing took 14 ms when the same one
  took 43 on a phone at rest, so only runs alike are compared, and these are the ones at rest.
