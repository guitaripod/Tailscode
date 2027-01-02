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
- **The pill in the box** (it has left the box since, and since 2026-12-29 its bars open the models: `docs/model-chip.md`). Its effort half opens the rail, slides sideways a rung at a time and charges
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
- **The light** pools from that key under every other key of the keyboard: gold for Flare to Inferno,
  further each time, crimson for the fourth, blue for the fifth. It holds still.
- **A press** pops a balloon out of the key, as a letter's does, only as big as the agent it holds up in
  the form it would take, with the form's name in the style's lettering and the level's own word. A
  finger that slides on takes agent, balloon and light along the row with a tick a key.
- **Resting on a key takes its level**, there and then and with its whole blow, while the agent is still held
  up: the box, the window and the hand answer under the finger, as they do along the effort rail. 0.17 s on
  the key it came down on, so a tap stays a tap, and 0.05 s on one it slid to, so a sweep across the row
  takes only what it stops on (`PowerDeck.rest`). A finger that leaves the row takes back what it took.
- **A tap** lands the agent on its key with the blow of that pick: at once for the first forms, after
  the gather they share with the box for the higher ones. The key gives and flashes white hot, its
  neighbours are pushed aside, and a wave of the light runs out under the whole keyboard with what the
  form strikes along its way, lightning or glitter. The box's own light sets out from over that key and
  not from its middle.
- **A level picked anywhere else** (the pill, the rail, a preset, a model that moved, the word
  that summons ultracode) walks the agent to its key and lands it the same way. A message sent at a
  higher power throws the wave once more.
- **On a flat keyboard** (before iOS 26) no light passes the seam, so it dies away at the row's foot.
- **No row** for hardware keys, a floating keyboard, a phone on its side, less than 210 pt of the window left over
  the keyboard, a window narrower than the screen before iOS 26, a model with one level or more than eight, or with
  the area off.
- **In a split** the row is as wide as the window and the keyboard as wide as the screen. Where the keyboard runs on
  past an end, the row's foot flows out onto it in a 14 pt curve, its bed has square corners there and the light
  ebbs away over the last 110 pt, so it reads as a piece of the keyboard and not as a bar that was cut off.
- **Settings › Power levels** gets the keyboard as an area of its own, with its switch, strength and
  style, and the live stage stands on a small drawn keyboard whose row is the page's level picker.

## 4. Mocks, and what looking at them changed

`docs/keyboard-levels-mocks/`: three rounds, drawn over shots of the real keyboard with faces exported
from Core (`mock.html`, `set.js`; the faces and the shots are not kept).

- **Six faces are a crowd.** The first round put the agent on every key: in one ink, in full colour, or
  dimmed. In colour the five others shouted over the one in force; in one ink they were six of the same
  small robot, and which was lit was the only thing they said.
- **Engraving the forms on the keys did not save it.** The second round cut each form into its cap as a
  legend, aura and all. Beautiful at three times the size and mud at one: a letter key says one thing,
  in one weight.
- **One agent and plain words**, the third round: the levels are words in the keyboard's own face, and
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
  handed an empty view once the keyboard has said where it stands, and then the frame is true. Back upright
  the empty view is let go of first, because no row comes out from behind the keys where one stood.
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

### How it comes and goes

It has to move as if Apple's keyboard had been made with it, and the message box with both. The system does
most of that for a row it was handed before the keyboard came up. These are the places where it does not, each
seen on film and set right in `KeyboardTopGuide` (the edge the box stands on), `PowerDeckRow` or
`PowerKeyboard`:

- **The first keyboard after a launch.** The system animates its guide for the keys alone and then counts the
  row with no animation, so the box jumped 48 pt. While no keyboard is up the box no longer heeds that guide,
  and rises on the frame the keyboard announces.
- **A row handed to a keyboard that is up** is brought out from behind the keys by the system only where
  nothing stood before (`nil`, never an empty view), and only a row taken out of its old place, at its full
  height and with a frame of its own. The system also lays out what follows its guide at once, before it tells
  of the motion, so the box is held for that moment.
- **A finger pulling the keyboard down.** The system's guide leaves the row out, so the box would sink 48 pt
  behind it, and stops at the safe area, so the last stretch would be wrong as well. The row is counted while
  the guide moves with no animation, which only a finger does.
- **A finger letting go half way.** The system slides the keys for about 30 ms, takes them away at once and
  shows whatever stood on them alone at the foot of the screen, in every app: a bare one of sixty lines
  does it with a plain grey bar. The row goes with the keys instead. One that was pulled all the way down has
  nothing left over it and slides off as it should.
- **iOS 26 leaves twice.** After a pull to the bottom it moves its own guide off twice over, and the box hopped
  13 pt. A keyboard with only the row left in sight counts as gone.
- **iOS 26 counts the row twice** in two more places: its guide moves 96 pt for a row that folds away, and is
  sent up twice for one handed over before the keyboard has said that it is coming. The box follows what is
  announced there and not the guide.
- **A turn.** What the keyboard announces and what the system's guide says are both wrong several times on the
  way, on an iPad with a duration that looks earnest. The box is held at the height the keyboard last had on
  that side, kept by screen size and system. A phone has no room for the row on its side, so there it stays out
  of the turn. An iPad has, and the system turns the row with the keys as long as nobody takes it off or hands
  it over on the way. A chat that was on its end is kept there.
- **A keyboard that turns before the device does.** Some turns begin with a keyboard laid out as tall as on the
  other side and stretched to this one, the row loose in the middle of the chat. That height is known
  (`KeyboardPlace.isStray`), so everything stays put and the row goes out of sight until the turn is over. The
  system turns a picture of it all the same, `_UIReplicantView` in the keyboard's window, which is hidden before
  the frame it would first be seen in.
- **A window that shares the screen.** The keyboard is as wide as the screen and the row only as wide as the
  window, and with a row on it the system announces the whole keyboard as wide as the window too: 424 of 1158
  points. That read as a floating keyboard, so the row was taken off, the keyboard was wide again, and the row
  came back, several times a second with the message box jumping along. In Slide Over the frame stops at the foot of
  the window too. What is announced with a row on is therefore only the part of the keyboard that lies over the
  window, and is read as the whole of it before anything is decided (`KeyboardPlace.whole`). From 2026-12-24 to
  2027-01-02 such a window had no row at all. The room over the keyboard is counted from the top of the window: one
  in the lower half of the screen is covered whole and has none. A window that changes its size with the keyboard up
  is heard of by its resize (`KeyboardPlace.resizes`).
- **A window under a hand.** While its edge is dragged the system scales the keyboard it announces with the picture
  of the window (476 pt tall at 497 pt wide, 366 at 642) and puts the row there, and its own guide says the same.
  The keys never move. Until the hand lets go (`isInteractivelyResizing`) everything stands where it stood, and the
  row is lifted by as much as the system lets it sink (`KeyboardPlace.slip`).
- **A window that folds.** As a window crosses 680 pt the split view puts the keyboard away before it says that it
  collapses or expands, so the keys were gone with the box still up in the air. An unseen text view with the same
  words, the same traits and the same row takes the keys in `willTransition(to:with:)` and gives them back once the
  screen stands in its new place (`KeyboardKeeper`).
- **A keyboard that never comes.** The system draws none for a window under a full-screen sheet of its own, and on
  iPadOS 27.4 beta such a sheet can be there unseen: the choice of browser Europe is offered
  (`browser-choice-alert` in SafariViewService) lay over Tailscode and the app beside it for two minutes, both
  answering every touch. SpringBoard says so in its log (`Unable to use defaultPresenter … deactivation reasons:
  fullscreenTransientOverlay`); the app only sees its window inactive. A box that is written in there asks for its
  window, which has the system put the sheet away (`KeyboardClaim`).
- **Another column taking the keys.** The chat list that slides in beside a chat as an iPad turns made itself
  first responder, and the keyboard was gone. A screen takes the keys only when nobody is writing.
- **Going back with the keyboard up.** The keys slide off sideways with the page, and the system announces that
  they go down, so the box sank behind them on the way out. It is held until the slide is over
  (`KeyboardTopGuide.slides`). iOS 27 takes the row along; iOS 26 drops it before the first frame, in a bare app
  too, so there the page carries a picture of it.
- **A way back that is broken off.** The box is written in again while its keyboard is still on the glass, and
  a row taken out and handed over anew was gone for a frame. It is left where it is. On iOS 26 the keys were
  gone as well, for up to 60 ms, in any app whose page underneath can become first responder: the system asks
  that one first. A screen under others does not take the keys while a finger slides one off it
  (`KeyActionHost.mayTakeKeys`).

- **The first build went out with a drop at the end of every fall.** TestFlight build 346 was made from the
  row as it first was: the box came to rest 14 pt too high, the row's 48 pt less the 34 the phone keeps clear
  at its foot, and fell the rest in one frame once the keyboard was gone. The box follows the keyboard's own
  frame all the way down since (`KeyboardTopGuide`), and the last frames of a fall read +3, +2, +2, +1, +1, 0.
- **The face held up moved six times a second.** An aura is drawn as an animator draws, a drawing held for a
  twelfth of a second and at an idle pace for twice that, which on a key half an inch wide is what makes it
  look drawn, and at 68 pt under a finger looked broken. Held up it is drawn for every frame the clock
  beats, each flame running from one drawing into the next, and painted ahead of every other face on a queue
  of its own (`FaceMotion.isFluid`, `AgentFaceView.isHeldUp`). Put down it is a face like any other again.
- **A finger that flicks and lets go left the balloon behind.** The agent flew on to the key it was let go on
  while its balloon stood wherever the finger had caught it until the blow. Now both go on to the key first
  (`CALayer.drop`).

## 7. Where it lives

- **Core** (shared, tested in `PowerDeckTests`): `PowerDeck` (which keys, which is lit), `PowerDeckLayout`
  (where they stand, which one a finger is on, where the balloon goes), `PowerBacklight` and its wave,
  `PowerPress` (when the agent lands and what the landing does), `KeySparks` (the lightning and glitter a
  style may strike), `PowerArea.keys`, and the module `PowerStyle.keys`, Firebox's in `FireboxKeys`.
- **iPhone and iPad** (`Tailscode/PowerDeck`): `PowerKeyboard` keeps the row on a box's keyboard,
  `KeyboardPlace` says where one may stand and which of its ends are the keyboard's, `PowerDeckRow` is the
  accessory view, `PowerDeckView` the row itself, with `PowerDeckCap`, `PowerDeckBalloon`, `PowerDeckLight` and
  `DeckPanel`, and `KeyboardFinish` what all of them are painted with. `KeyboardTopGuide` (`Tailscode/App`) is the edge everything that stands on
  the keyboard is tied to, `KeyboardKeeper` holds the keys while a window folds, and `KeyboardClaim` gets them for
  a window the system holds back.
- **Parity**: one capability (`effortKeys`). A desk is typed on with keys of its own, so Linux and the Mac
  answer it as not applicable.

## 8. How it is checked

The composer's walk (`TAILSCODE_COMPOSE`, `docs/input.md` §8) has verbs for a finger on the row:
`hold:<n>` presses a key or slides to it, `let` lets go, `tap:<n>` does both, `keys:<name>:<times>`
picks every level in turn and logs what each press and landing cost and how long the agent took to wear
the key's form, `slide:<name>:<times>` runs a finger up and down the row resting on every key and logs what
each press and each level cost, `stare:<n>:<seconds>` holds a key and logs how often the agent over it was
painted and what the threads spent on it (`KEYS_FACE`), and `turn:side` and `turn:up` turn the device. What a
finger takes and gives back is held by `PowerDeckFingerTests`. `TAILSCODE_TRANSFORM_PACE=0.35` slows the
landing for a film. `TAILSCODE_SAMPLE=1000 TAILSCODE_SAMPLE_RAW=levels` profiles the landings and what
follows each, for `scripts/name-samples.py` to name off the phone. To match a new system: shoot
the row at every level, dark and light, and compare the ground 6 pt above the seam with the ground 5 pt
below it between the keys. Then shoot the keyboard bare (the area off) for its edge. `xcrun devicectl device
settings appearance --device <udid>` sets Show Borders, the amount of glass, transparency and contrast, on a
simulator too, and `simctl` has only the last.

How it comes and goes is measured, not watched: a simulator's screen is recorded, and in every frame the band
of the message box, the band of the row and the band of the keys are each found again by matching them with a
still of the keyboard at rest. The three then have to have gone the same share of the way in the same frame,
and never back. The cases are the first rise after a launch, a later one, a fall, a finger's slow pull to the
bottom, one let go half way, a flick, the row coming and going on a keyboard that is up, the emoji keyboard,
a turn both ways, and the way back by the button, by a finger and by a finger that thinks better of it. What the
system does by itself is asked of a bare app with a plain grey bar, filmed the same way. The keyboard that turns
first shows up in one turn of four or so. A slow pull is `axe drag` with many steps, and `xcrun devicectl device orientation set
--device <udid> landscapeLeft` turns an iPad, which ignores the walk's own `turn:`. The Mac has to be at rest,
or the recording drops the frames that matter.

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

A finger that slides along the row, resting on each key until its level is taken, on the same phone: a key
slid to is laid out in 3.2 ms and a level taken in 13.8, half of twenty within, 95 in 100 within 8.7 and 24.6.
The agent held up is painted 59 times a second (a film of the build before shows six, on a simulator), and
with it the app takes 12.8 % of one core, where it takes 5.4 with the agent standing on the key.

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
