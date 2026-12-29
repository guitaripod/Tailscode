# A controller

Asked for (2026-12-22): full controller support for the whole app, for a Razer Kishi and everything like it, on iPhone, iPad, Duo, Mac, Linux and Steam Deck; the games in the Colosseum's portal are played with the same one.

Parity: `controller`.

## 1. What it is like

Press anything on a pad and a ring in the theme's accent lands on what the page is about: the open chat, the box to write in, the first thing of a sheet. The cross or the left stick moves it, slowly at first and then quicker the longer it is held, and it glides from one thing to the next. A line at the foot of the window says what the buttons do right there, with the symbols that are printed on this pad. The first touch, key, click or real movement of a pointer puts both away.

| Button | On a page or a list | In a chat | Writing | An approval or a question | Terminal | Colosseum |
|---|---|---|---|---|---|---|
| A | press | press | press | hold to allow, press to answer | Return | press, hold to allow |
| B | back | back | stop writing | back | leave it | back |
| X, or hold A | the item's menu | the item's menu | erase a word | deny, skip | Ctrl+C | deny the agent the ring is on |
| Y | new chat | write | hold: talk | write | write | open the chat |
| hold Y | talk | talk | talk | talk | | |
| L1, R1 | section before, after | chat before, after | | | Esc, Tab | the room before, after |
| L2, R2 | page up, down | page up, down | R2 sends | page | page | in the raid R2 calls the army on |
| L3 | next pane | next pane | | | next pane | |
| R3 | what waits, or the newest line | the same | | | | in the raid the view goes back |
| Menu | the side bar, held: Settings | the same | | | the same | |
| Options | the Colosseum, held: what every button does | the same | | | the same | out again |
| Share | search | search | | | | |

The right stick scrolls whatever the ring is in, at the display's rate; in the raid it walks round the fight. Back paddles turn the effort up and down, open the model dial and ask a quick question. Every one of these can be changed (§4), and A and B can change places for whoever grew up with them the other way round.

## 2. What it never does

- **It opens no gate.** Allowing a command is a hold of 0.8 seconds, and at the end of it the same button a finger presses is pressed: `SteerGate`, Face ID and the passcode stand exactly where they stood. A tap on it does nothing but say that it has to be held. The Colosseum's own button does the holding itself, so an answer still belongs to the request that was on the plate.
- **It never counts a hitch as a hold.** Pads are read on a thread of their own, and what was pressed is heard before the time is told, so a button let go while the app was busy was let go.
- **It never presses twice.** On the iPhone and iPad a `GCEventInteraction` keeps the system from moving its own focus with the same buttons, and while the switch in Settings is off the system has them back.
- **It never listens from behind.** A pad is let go of the moment the app is not in front, with every button released, unless a game has asked for it from behind (`PadHub.hearsAway`).
- **It never leaves a dead end.** Where nothing lies in a direction the page scrolls, and where the page has ended a new push goes round to the other end, while a stick that is kept pushed comes to rest.

## 3. How it is made

Core (`TailscodeCore/Sources/TailscodeCore/Pad/`), toolkit-free:

1. `PadHub` is what every pad on the device says. A client's `PadSource` tells it that a pad arrived, what it reads now and that it left; everybody else reads `latest`, `events(since:)` or `untaken(since:)`, or listens. The one that was used last speaks.
2. `PadReader` makes events of readings: dead zones with a radial curve, taps, holds, moves that quicken, and a release for everything that was ever pressed, whatever became of the pad.
3. `PadKind` knows the families (Xbox, PlayStation, Nintendo with A and B where its print has them, Steam Deck, Razer Kishi, anything else) and `PadGlyph` what each button is called and drawn as.
4. `PadRegistry`, `PadMap` and `PadMapFile` say what a button does in each `PadContext`. `controller.json` stands beside `keybindings.json` and is written the same way: only what was changed, and nothing it does not know is touched.
5. `PadSpace` finds the next thing in a direction from rectangles alone: rows, grids, bars, panes that overlap, a page that goes on under the fold.
6. `PadPilot` turns events into `PadDeed`s for the moment it is told about (`PadScene`: the context, what can be done, whether the ring is on something that has to be held), and `PadFlight` keeps the ring on what it stood on while the page changes under it.

A client adds a way to find what can be pressed, the ring, the hints, and the deeds:

- **iPhone, iPad, Duo** (`Tailscode/Pad/`): `PadFinder` walks the views in front, keeps what a finger would reach there, and names cells by their item, so a list that reloads keeps the ring. A screen that has more to say is a `PadHost`. A system menu cannot be pressed by an app, so an item's menu is `PadMenuViewController`, the same entries on a card of the app's own. An alert's buttons are pressed through accessibility.
- **Mac** (`TailscodeMac/Pad/`): the same over AppKit's views, with clicks made the way a hand makes them and marked so nothing takes them for one. Menus are the system's and hear arrow keys.
- **Linux and Steam Deck** (`padlayer.c`, `padsdl.c`, `Pad*.swift`): the ring and the hints are painted over each window and popover, and what a click would reach is asked of GTK. The pads come from SDL3, opened when the app starts and never linked, so a computer without it loses nothing but the pads and Settings says which package has it. Holding Y on a Deck talks; Steam's own keyboard comes up where a person goes to write.

Both Apple clients share `Shared/Pad/`: `PadSource` over GameController, `PadHaptics` for rumble through the pad's own engine, and the picture.

### For a game

A scene does not have to know about the ring. While it is on screen it holds a claim and reads the hub at each frame:

```swift
let claim = PadHub.shared.claim([.a, .x, .y, .l1, .r1], sticks: [.left])
let now = PadHub.shared.latest
let turned = now.left.x, isCharging = now.isDown(.a)
for event in PadHub.shared.events(since: &mark) {}
PadHub.shared.rumble(.blow, strength: 0.8)
```

What is claimed is the scene's alone and disappears from the hints; the rest goes on working the app. `events(since:)` tells everything that is pressed, `untaken(since:)` only what no scene has claimed, which is what the ring reads. While A and B are both claimed there is no ring. The claim ends when it is let go of, so a scene keeps it in a property for as long as it is on screen and sets it to nil when it leaves. The raid does this in Core (`RaidHands`): it claims the right stick alone and leaves the buttons to the map, where the context `.raid` has *Rally* on R2 and *Put the view back* on R3. Rumble comes as named patterns (`PadRumble`): tick, press, refuse, settled, blow, heavy, break, roar, heartbeat, victory.

## 4. Settings

The Controller page has the pad in hand as a picture that lights what is pressed and moves its sticks, its name and battery, the switch *Use a controller in the app*, A and B changed over, how far a stick has to go, rumble, and under it everything a button can do by where it does it. Choosing one asks for a press: a tap, a hold, or a button while a shoulder is down. A button somebody else has is named with its owner and taken only when told to, with the ring on that answer. The last button that presses and the last one that goes back cannot be taken away, because a person with only the pad in hand could not give them back; every line and the whole page can be put back.

## 5. Trying it without one

| Client | |
|---|---|
| iPhone, iPad, Mac | `TAILSCODE_PAD='down*3 a wait:1 shot:chat b'` with `TAILSCODE_PAD_KIND`, `TAILSCODE_PAD_AFTER`, `TAILSCODE_PAD_POSE`, `TAILSCODE_PAD_SEEN` (DEBUG) |
| Linux | `scripts/dev-linuxapp.sh drive '2000:pad=down*3 a wait:1 shot:chat b'`, with `padkind=playStation` before it and `padstate` after; `TAILSCODE_SELFTEST_ONLY=controller` with `--selftest` for the checks |

A script is words: `down`, `down*3`, `hold:a:1.2`, `l1+a`, `ls:x:y:seconds`, `rs:x:y:seconds`, `l2:travel:seconds`, `wait:0.5`, `shot:name`. `PadScript` reads it for every client and for the tests. Each `shot:` prints one line saying what the ring is on, where that is and what the hints say, and on the Mac a build started with `TAILSCODE_PAD_PICTURES=<folder>` writes a picture of its window there as well. `TAILSCODE_PAD_SEEN` is a folder where a file with the picture's number says that it has been taken, so the hand waits for a slow camera.
