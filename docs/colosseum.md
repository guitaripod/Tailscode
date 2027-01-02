# The Colosseum

Asked for (2026-12-21): take the agents' game world to the next level and name it Colosseum; a view that lets you see what the agents are doing through the war they wage against each other; a digital terrarium; every client using its screen greatly; the board of tiles fused into it as the only agents board; the way in and out smooth and cool; and the whole of it efficient.

It replaces the Watch wall (`docs/agents-watch.md`, `docs/agents-watch-ios.md`) and the arena (`docs/agents-arena.md`) on all four clients. The tower that watches, the closer look and the actions are still `docs/agents-board.md` §5–§6. Parity: `colosseum`, `colosseumPassage`, `colosseumGlimpse`, `colosseumStyle`, `agentPeek`.

The portal has two more rooms: the hunt, which it opens on until somebody chooses another, where a tiger cub is after the same agents on a steppe (`docs/hunt.md`), and the raid, where they fight a boss together (`docs/raid.md`).

## 1. What you are looking at

A walled garden under a ribbed glass sky: a baked, ray-cast colosseum at the back, a mossy bank at the front, and between them one island for every agent the tower watches. Below an island's ground line a dark plate of glass set in the rock carries the words; above it stand the turf, the fighter, its helpers and what its work has grown.

- **Islands never move.** An agent keeps the place it first took for as long as it is there; only the ground of one that asks glides up, to make room for its whole command, and down again once it is answered.
- **Words are never covered.** No spark, shadow, weapon or neighbour is drawn over a plate, and no line is cut where a wrap would do.
- **Everything is true.** Nothing in the world is decoration that could be mistaken for news:

| In the world | Is |
|---|---|
| Health | the share of the model's context still free |
| A blow | the real tool call: an edit or write strikes, a command is cast, a read or search scans, a fetch is loosed, a subagent is summoned, a plan update raises a stone |
| Its wind-up, hold and finish | the call going out, running, and its result being read; a failed call backfires |
| Stones of the monument | the agent's plan, lit as items are done |
| Plants | the files it changed |
| Small fighters beside it, named on the plate | its subagents |
| The engine | background work; it stalls when that is stuck |
| Braziers and fireflies | the last minute of activity |
| Weather over an island | its state: waiting on you, failed, retrying, quiet, away, finished |
| Banner, hue, weapon, aura | the maker, the model's weight among its maker's, the effort it runs at |
| The fighter and the small one at its shoulder | the same icon and corner its chat wears on Home, the person's own choice first (`docs/pictures-and-icons.md`); the banner bears that choice too, and the hue stays the maker's |
| The stands | the last endings, and sessions past the six the tower watches |
| The sky | the real hour where you are, in the theme's tint |

- **Rivals only shield.** A blow lands on another agent's shield and costs it nothing, because one agent's work never harms another's; an agent alone spars with its own monument.
- **Calm is a camp.** With nobody at work the last agents sleep round a fire under "All quiet", with the hour's counts and its endings. After a while of calm (`dimAfter`) the picture dims and is drawn once a second.

## 2. The way in and out

One picture carries both, in about half a second either way. What it is depends on what was pressed.

- **A small window** (§3) is itself what opens. `ColosseumPane` is a pane of glass that starts as the button's own rectangle, corner and line and ends as the screen. Its width and its height go at their own pace, so it never reads as a picture being scaled. The world hangs from its upper edge at its own width, so a pane that grows only shows more of it further down and nothing slides along the glass. The button's last picture (`ColosseumStill`) fills the pane whatever its shape, melts into its own light as it is drawn larger and that light into the world, whose agents already stand; on the way back the picture returns for the last stretch and the pane stops exactly on the button, where it rests for a tenth of a second while the button's own fight goes on underneath. No frame shows the button empty and none shows two fights.
- **It is painted before it moves.** A way in that moved while the world was still being painted dropped its first frames (seen on an iPhone Air and an iPhone XS, 2026-12-24). So the pane waits on the button, unseen (`ColosseumPassage.isWaiting`), until the world is whole and the GPU has caught up, or 0.3 s have gone by (`ColosseumDesk.patience`). A waiting frame paints what is missing and draws no world, which nobody sees, and goes on asking for the next one: a display that has been let go of took 50 to 80 ms to ask again, and on a phone all of that begins when a finger comes down, not when it lifts (`AgentsPresenter.prepare`): the world is painted at the back of the window, the button's fight stands still under the finger, and what nobody opens is let go of. On the way out what lies under the world is uncovered from the moment a finger is on Close.
- **An orb, a row or a plain button** has no fight to open. A glass globe with the whole world in it grows out of it until the world is the screen, and the fighters drop onto their islands; on the way out it shrinks back into that control.

`ColosseumPassage` is a critically damped spring read by absolute time on the drawing thread, so it can be turned round, pinched, pulled or let go at any moment without a jump. A frame that comes late makes the world's clock wait instead of skipping ahead (`ColosseumDesk.longestStep`), so a cold start is late and never cut. Under Reduce Motion it is a crossfade.

Nothing is ever laid over the drawn layer: the world draws its own Close and More, and a client puts transparent native controls over their rectangles, so the platform's hit areas, focus, hover, keyboard and accessibility are the real ones. What stands under the Colosseum rests while it is open.

## 3. Every screen

`ColosseumLayout` places the islands from the screen's size, its insets, a fold, a camera's rail, the pointer or the finger and the text size, and nothing else, so one set of rules serves a phone in either orientation, an iPad in any window, a Duo closed, open, as a book and as a laptop, a Mac and a 5K desk. Islands grow with the glass before they multiply; a narrow screen shows a strip of plate beside its fighter; words are set between 80% and 160% of their size and a plate that has room fills with the plan, the last words, the steps and the files. A new size cuts straight to the new layout, with the words already painted kept.

- iPhone, iPad, Duo: full screen over whatever was there, and an iPad can give it a window of its own.
- Mac: a window of its own, over the app's at first and then where you left it, or full screen.
- Linux: over the main window, or a window of its own, or full screen.

### A small window

Asked for (2026-12-23): the entry at Home's top right as a small window with the Colosseum's events, as wide as everything right of the Dynamic Island, and a portal in the sidebar where the Colosseum's row stood. The window beside the island was turned down the same day for how it looked, and asked for instead as one big wide button over all the room the navigation bar has for buttons, with the portal at the top of the sidebar and no recent chats under it.

`ColosseumScreen.isGlimpse` is the same world for a glass nobody reads or presses in: one agent for about every 46 points of width, side by side on one ground, at a third of a desk's size at least, with the plates laid below the glass, no control and no word but what a blow calls out where the window is 200 points wide. Who is shown is `AgentWall.glimpsed`: whoever waits for you first, then those at work, and nobody makes way for somebody there is no more to see of. The raid in it is its boss, the nearest heroes and the bar of its life. Every room is live in it, whichever was open last.

A window as low as a bar is a strip (`ColosseumScreen.isStrip`: under 64 points high and more than two and a half times as wide): the agents stand taller in it and call nothing out, and the raid lays its heroes in one line to the left of a boss that has the right third, over a life bar two points high. The hunt has everybody in one line there, the tiger among them (`docs/hunt.md`, §2).

- **Home** (`ColosseumBarWindow`), on the phone's stack and in columns — a large iPhone turned on its side, an iPad: the navigation bar's title view, a capsule as high as the bar's own buttons and as wide as everything right of the leading one, less whatever mark a render or a painting puts at the far end, and in columns less the pencil. Its round ends are cut in the drawing (`ColosseumFrame.cut`) as well as by the layer, because a display that is handed the layer directly shows it past every mask. The whole of it is one button, and it is what opens into the Colosseum and what the Colosseum closes into (§2). The edge takes the attention colour while somebody waits. A long press opens a menu made from the window's own board at that moment (`HomeViewController.barWindowMenu`): Car mode, Quick ask and Usage in one row, whoever waits, whoever works, what ended in the last hour, the other rooms and the style. An agent in it is a submenu with what can be done about it. Approve there first shows the whole command in an alert, because a menu may cut it, and then goes through `SteerGate` and Face ID like the plate's; a question's options are offered only where the server takes one as an answer, and everything else opens the chat. There is no tools button beside it: every tool has its place in the sidebar. A Duo's side bar keeps the plain item and the tools, and so does the orb where Metal cannot draw this.
- **The sidebar** on iPhone and iPad (MidgarKit's `MidgarSidebarCanopyView`): asked for (2027-01-01) as a picture and no way in, along the top and side edges, and already playing when the sidebar opens. It lies across the very top, flush with the top and both sides, behind the head or the large title: the sky under the head's words, which are light on a shade, the fight below them, and a foot that melts into the glass. The melting is drawn (`ColosseumFrame.cut(_:melt:)`), because a mask would have the system draw every frame once more. It moves with the list and folds into the bar behind the head. It takes no touch, VoiceOver passes it by and no row leads into the Colosseum; Home's bar, a key and a link do. While Pro is for sale the Pro stage has that place on the phone and there is no portal.
- **Playing before it is seen**: while Home is in front the drawer's portal is painted once, 1.2 s after everything came to rest and from what Home's window knows (`ColosseumGlimpseView.prepare`), and then stands still at no cost but the memory. The first of the drawer that shows wakes it (`sidebarWillShow`) with what Home's window knows by then, and it asks the tower at once instead of after 0.7 s. Home's window goes on until the drawer rests open. What was painted ahead goes 45 s after Home went under a chat, and at once with a memory warning or the background.
- **What it asks for** (`ColosseumGlimpseView`): nothing until it has been seen for 0.7 s; then the tower, as the Colosseum does, until 4 s after it was last seen. Behind a chat, a sheet, the Colosseum, the drawer (Home's) or the shut drawer (the sidebar's) and in the background it draws nothing, and after 45 s of that, a memory warning or the background it lets go of what the GPU kept. It is drawn 30 times a second only while something crosses it (`isSwiftFromAfar`: a blow landing, a leap, a bolt), 15 while agents work and nothing does and 10 in a camp, on the phone always on the beat of the faces and marks around it and never between two of theirs (`GlimpseClock`), and what a frame needs anew takes turns: the faces and their fires in one, the lamps' light and the raid's boss in the next, what glows of the boss and its shadow about four times a second each. It keeps no sheet for words it never says. Its last picture stands in its place from then on, and a new world is only shown over that once it is painted and clear of the mist (`ColosseumWorld.isPresentable`), so nobody who comes back finds an empty frame. It never asks for the last hour.

## 4. Answering from it

A command waiting for approval is written whole on the plate or not offered there at all (the button says *Read first* and opens the closer look). Approving is a hold, not a press, and goes through each client's own gate: Face ID or the passcode on the phone, `SteerGate` everywhere Pro is sold. Denying and watching are never gated. An answer is for the request that was on the plate when it was given: a button carries that request's id, a new request brings a new button, so a hold begun on one ends when the next takes its place, and the tower refuses an answer whose request has given way. A question a chat alone can answer opens the chat. Every answer shows where it stands on its plate: sending, sent, failed and why.

Pressing an island opens the closer look (`agentPeek`): the whole command, the last steps, the agents under it, the files, the meters, Stop, Nudge and the chat.

### By key

On a desktop the whole of it answers keys, and what they reach is what the picture shows (`ColosseumWalk`):

- `1` to `9` look closer at that agent, in the order the islands stand; `←↑↓→` and `h j k l` go to whatever stands that way, down from an agent that asks to its Approve and Deny and up again; Tab and ⇧Tab go round everything there is.
- Enter and Space press what the ring is on. Approve is held by the same key for as long as a finger would hold it, and letting go, or any other key, lets go of it.
- `s` puts letters on everything, and the last letter of an Approve holds it.
- `r` the next room, `.` the corner's menu, `,` the look, `d` dark (and in the dark only the light again), `f` full screen, `w` keep the screen awake (Linux), Escape one step out. In the raid `m` is its sound, as it is a film's, and Space calls the army on unless the ring is on something it presses.

## 5. How it is made

Core (`TailscodeCore/Sources/TailscodeCore/Colosseum/`), toolkit-free, does everything but put pixels on glass:

1. `ColosseumNews` keeps the board, the hour and the person's answers, and reads them into an `AgentWall`.
2. `ColosseumDesk` takes that reading on a queue of its own, where `ColosseumComposer` sets the page (every line, plate, control and island), and hands it to the thread that draws.
3. `ColosseumWar` turns what changed between two readings into acts, blows and callouts, all functions of absolute time and a seed: the same war is drawn at 60, 120 or 144 Hz.
4. `ColosseumPainter` writes a `ColosseumFrame` of instances for 30 small programs. The shaders are written once, in a dialect both Metal and OpenGL compile (`ColosseumShaders`): macros for the entry points, no reserved word of either language as a name. Mesa refuses what NVIDIA lets pass, so a new shader is tried on both.

Two backends draw that frame: `TailscodeMetal/Colosseum` on Apple, `ColosseumGL` with `CColosseum` on Linux. `colosseum-render` builds against either and draws any moment to a PNG or weighs every program; it is one source file in the Metal package, linked from the Linux one (the Mac scripts leave `TailscodeLinux` behind).

What keeps it cheap:

- The sky is painted in strips over several frames at half size, and the ground, its relief and the bank at the front once; then they are only sampled.
- What tears a flame or a cloud is read, not worked out: `fs_grit` paints a number for each place of a 256-wide lattice once (`ColosseumPainter.grind`), and `grain`, `cloud` and `wisp` read it. `noise` and `fbm` stay for what is painted once.
- An aura is the dearest thing on the glass, so it is painted into a cell of its own (`ColosseumFireSheet`), at a pixel and a half a point and no oftener than its face, and stood in the world as one look at that cell. Its strength is laid on there, so it still comes and goes with every frame.
- Faces are painted into an atlas, at most 33 times a second and 66 where they are large; words are laid into a sheet once, when they change. A face's outlines are counted into the stencil together where that comes to the same, and painted straight where no two of their triangles can lie on one another (`ColosseumOutliner`).
- Whoever is sculpted (`docs/sculpted-icons.md`) is posed on a sheet beside that atlas as often as it is drawn (`ColosseumCasting`), out of a page of their own that is as fine as they are large, and only lit in every frame. The atlas is left alone while nobody and nothing on it is a drawing (`ColosseumStageHand`).
- Somebody who stands from their sculpture is not drawn as an outline as well (`FaceMotion.frame(stands:)`): that was worked out for every face and thrown away.
- What a fighter was read from is held once by all of its copies (`ColosseumBoxed`), and the sheet of words begins half as high as it may have to be and gives way to a whole one the first time that is not enough (`ColosseumComposer.whole`).
- A card is its ground, its ink over that and its edge in one coat (`ColosseumScene.card`), and a bead that flies round a sculpted head is laid as the round thing it is and never as an outline.
- The sky is not drawn behind a plate or the earth (`openSky`), and the middle of a plate, which nothing shows through, has a program of its own that reads half as much (`glass`).
- Light is one half-float buffer, a pixel of it to every three points or so (`coarseness`), and lamps are added into it rather than drawn into every surface.
- The board reads a chat again when its work starts, stops or asks for something, and otherwise once for each publication, never for every word that streams in (`AgentTower.hear`). A demo does not show what that costs: it streams nothing.
- `ColosseumPace` says how often to draw: every refresh while something crosses the glass, words are on their way or a globe is in the air; 60 a second (`steady`) in the parts of a fight where nobody moves a point and a half between two frames; 60 at the desk and 30 on a phone while nobody fights; one a second once a quiet camp has dimmed; only when something changes with the fight set to still; and none at all while nobody can see it.
- Linux draws on a thread of its own into dmabufs that GTK hands to the compositor, up to 165 Hz (`ColosseumPace.fullRate`). The shaders are built once ahead of time by a short-lived child process, because NVIDIA's compiler keeps about 105 MB for as long as the process that ran it lives.

## 6. Numbers

Release builds, six agents at war.

| Where | Before | Now |
|---|---|---|
| Linux, 144 Hz, RTX PRO 6000 | arena 142–144 fps, 43–52% of a core on the window's thread | 143.9 fps, no late frame, 10–17% on the window's thread, 0.05–0.08 ms of GPU a frame |
| Linux, 2560×1440 full screen at 60 Hz | | 59.9 fps, no late frame, 6.1% of a core for the whole app, 0.16 ms of GPU |
| Mac, M5 Pro, 1240×772 at 2x, 120 Hz | | 119.9 fps, 1 late frame in 12 s, 0.53 ms of CPU and 2.4 ms of GPU a frame, 1.3% of a core on the main thread, 16% for the whole app; 119.9 fps and none late on the way in and out |
| Steam Deck, 1280×800 at 90 Hz | | 89.5–89.8 fps, 1.3–1.4 ms of GPU a frame, 49% of a core, measured while frames were still copied; not again since they go to the compositor as they are |
| iPhone XS, 60 Hz | Watch wall 7.4–8.0 ms of GPU a frame, read at 60 Hz | 60 fps, no late frame at war or on the way in and out; 12.1 ms of GPU read the same way, 3.5 at full clock (4.4 before the bank was painted once), about 4.4 ms on the thread that draws, 3–4% of a core on the main thread |
| The same, both builds run hot, one after the other | 3.71 ms of GPU at full clock; 509 ms of processor a second for the whole app, 167 on the thread that draws, 50 on the main thread | 2.21 ms; 292, 131 and 17 |
| The same, 2026-12-29, two builds one after the other, five agents | 219 M instructions a second for the whole app, 2.74 ms of GPU at full clock, 141 MB for the whole app, 44 MB of it textures; the raid 236 M, 3.64 ms and 75 MB of textures | 186–209 M, 2.50–2.62 ms, 131 MB and 36 MB; the raid 214–229 M, 3.56–3.63 ms and 67 MB. The hunt's are in `docs/hunt.md` §5 |
| iPad Pro 11-inch, M1, 120 Hz, 2026-12-29 | | 118.0 fps, 4.3 ms of GPU a frame read at that rate; the raid 119.6 and 5.4 |
| iPad mini, A20 Pro, 60 Hz | | 60 fps, no late frame at war or on the way in and out; 0.49 ms of GPU a frame at full clock; held at 120 off the screen 1 frame of 1440 was late, 0.43 ms on the thread that draws; 176 MB for the whole app |
| Home's window, iPhone XS, six agents at war, while it stood beside the island | the orb | 30 fps, 1.1 ms of GPU a frame, 4–5% of its time; 13% of a core more for the whole app, 0.7% of it on the main thread; 12 MB more |
| Home's wide button, iPhone XS, five agents at war (the demo's, who never pause), 2026-12-23 | 30 fps; 47 ms of GPU and 81 ms of the drawing thread a second; 145 million cycles a second more for the whole app; 14.3 MB of textures | 24 fps; 31 and 58; 113 million; 2.3 MB. With one agent at work it is 17 fps |
| The way out of that button and back into it, iPhone XS | a globe | 59.8 fps, 1 late frame in 6.7 s of it, 6.5 ms on the thread that draws in 99 frames of 100 |
| Home's window, iPhone Air, the same, board and raid alike | the orb | 30 fps, 0.41 ms of GPU a frame, 1.5–2% of its time; 8% of a core more for the whole app, 0.9% of it on the main thread; 29 MB more; standing up takes the main thread 1.3–1.8 ms |
| The sculpted characters against the drawings they replace, 2026-12-25, one after the other in both orders on one build | iPhone XS, run hot and so held to 30 fps, war: 8.48 ms of GPU a frame, 5.0–5.1 ms on the thread that draws, 38.7 MB of textures. M5 Pro, flat out: 0.20–0.25 ms of GPU on a phone's frame, 0.27–0.31 on a desk's. RTX PRO 6000, six agents at 2400×1600: 0.23–0.25 | 30 fps too and none late: 8.74 ms, 5.1–5.3 and 43.1; 0.19–0.25 and 0.26–0.30; 0.23 |
| The sidebar's picture, iPhone XS, agents at work, 2027-01-01, drawer drawn out and let go twice | a card in the list | 60 fps, 1 late frame in 232 of the drawer's own, and the picture moves in the first of them |

The iPad's row and the two of Home's window are of 2026-12-23; the window has moved into the bar since, which is the row above. On the M5 Pro a frame the size of an 11-inch one's costs 0.46 ms of GPU where a phone's costs 0.36.

A display's rate lets a GPU slow its clock until it is just quick enough, so milliseconds read at 60 Hz say little: the XS reads 12 for the frame it can draw in 3.5. `TAILSCODE_COLOSSEUM_WEIGH` draws flat out for that reason. A phone that has been measured for a few minutes is warm and slower for it, so two builds are compared one straight after the other, and it is the first `whole` that counts.

What is left on the XS is mostly looks at textures: about 0.2 ms for each whole screen of them. Tried and dropped: an `rg11b10Float` buffer of light costs the same as half floats there.

## 7. Trying it

- Any second of the demo's war: `colosseum-render --size 1200x800 --agents 6 --at 14.4 --out war.png` (`Order` in `Render.swift` lists the rest; `--enter x,y,w,h --window <corner> --leave <second>` draws the way out of a small window and back into it; `--glimpse` draws the small window; `--icon claude=hermes+byteDance` has a house wear another icon and one in its corner, `--pack chess` has every model wear its piece of a pack; `--weigh` prices each program and says how much of the screen it covers, `--dry --bench <seconds>` times this side alone with nothing sent to a GPU).
- iPhone and iPad (DEBUG): `--demo --agents`, `TAILSCODE_COLOSSEUM_AT=<seconds>`, `TAILSCODE_COLOSSEUM_DO="3:hold=0.5;5:drop;6:leave"`, `TAILSCODE_COLOSSEUM_BENCH=<seconds>`, `TAILSCODE_COLOSSEUM_SKIP=<program,…>`, `TAILSCODE_COLOSSEUM_WEIGH=<frames>` (what each program costs flat out), `TAILSCODE_COLOSSEUM_HOLD=<rate>` (so many frames a second off the screen, and how many were not done in time: what a faster screen would have missed), `TAILSCODE_COLOSSEUM_HELPERS=<count>` (so many more sub-agents for each, on every client), `TAILSCODE_COLOSSEUM_GLIMPSE=<seconds>` (what Home's window costs: the app with it at war, then with nothing of it there, twice; its `late` counts the calm stretches, which are drawn 15 times a second on purpose). The bench line also says the app's instructions and cycles, which do not change with the phone's clock. Its `memory` line says what the app holds and which textures of the GPU's that is, and `strays` how many frames macOS asked for from the wrong thread. `scripts/shots-colosseum.sh` photographs an iPad and every Duo pose.
- Mac: `--open colosseum`, `colosseum-look`, `colosseum-style`; `TAILSCODE_COLOSSEUM_BENCH` as on the phone; `TAILSCODE_DRIVE='3000:colosseum=toggle;6000:colosseum=look:0'` presses its buttons (`ColosseumDrive`), `colosseum=room` goes to the other room and `colosseum=fullscreen` fills the screen, and `--bench agents-check` runs its checks.
- Linux: `scripts/dev-linuxapp.sh drive 'colosseum'`, then `colosseum=scene:<name>`, `colosseum=press:<kind>`, `colosseum=hold:<share>`, `colosseum=bench:<seconds>`, `colosseum=state`; `TAILSCODE_SELFTEST_ONLY=colosseum`.
