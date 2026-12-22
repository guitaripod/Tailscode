# The Colosseum

Asked for (2026-12-21): take the agents' game world to the next level and name it Colosseum; a view that lets you see what the agents are doing through the war they wage against each other; a digital terrarium; every client using its screen greatly; the board of tiles fused into it as the only agents board; the way in and out smooth and cool; and the whole of it efficient.

It replaces the Watch wall (`docs/agents-watch.md`, `docs/agents-watch-ios.md`) and the arena (`docs/agents-arena.md`) on all four clients. The tower that watches, the closer look and the actions are still `docs/agents-board.md` §5–§6. Parity: `colosseum`, `colosseumPassage`, `colosseumStyle`, `agentPeek`.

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
| The stands | the last endings, and sessions past the six the tower watches |
| The sky | the real hour where you are, in the theme's tint |

- **Rivals only shield.** A blow lands on another agent's shield and costs it nothing, because one agent's work never harms another's; an agent alone spars with its own monument.
- **Calm is a camp.** With nobody at work the last agents sleep round a fire under "All quiet", with the hour's counts and its endings. After a while of calm (`dimAfter`) the picture dims and is drawn once a second.

## 2. The way in and out

One picture carries both. A glass globe with the whole world in it grows out of the control that was pressed until the world is the screen, and the fighters drop onto their islands; on the way out it shrinks back into that control in about half a second. `ColosseumPassage` is a critically damped spring read by absolute time on the drawing thread, so it can be turned round, pinched, pulled or let go at any moment without a jump. A frame that comes late makes the world's clock wait instead of skipping ahead (`ColosseumDesk.longestStep`), so a cold start is late and never cut. Under Reduce Motion it is a crossfade.

Nothing is ever laid over the drawn layer: the world draws its own Close and More, and a client puts transparent native controls over their rectangles, so the platform's hit areas, focus, hover, keyboard and accessibility are the real ones. What stands under the Colosseum rests while it is open.

## 3. Every screen

`ColosseumLayout` places the islands from the screen's size, its insets, a fold, a camera's rail, the pointer or the finger and the text size, and nothing else, so one set of rules serves a phone in either orientation, an iPad in any window, a Duo closed, open, as a book and as a laptop, a Mac and a 5K desk. Islands grow with the glass before they multiply; a narrow screen shows a strip of plate beside its fighter; words are set between 80% and 160% of their size and a plate that has room fills with the plan, the last words, the steps and the files. A new size cuts straight to the new layout, with the words already painted kept.

- iPhone, iPad, Duo: full screen over whatever was there, and an iPad can give it a window of its own.
- Mac: a window of its own, over the app's at first and then where you left it, or full screen.
- Linux: over the main window, or a window of its own, or full screen.

## 4. Answering from it

A command waiting for approval is written whole on the plate or not offered there at all (the button says *Read first* and opens the closer look). Approving is a hold, not a press, and goes through each client's own gate: Face ID or the passcode on the phone, `SteerGate` everywhere Pro is sold. Denying and watching are never gated. An answer is for the request that was on the plate when it was given: a button carries that request's id, a new request brings a new button, so a hold begun on one ends when the next takes its place, and the tower refuses an answer whose request has given way. A question a chat alone can answer opens the chat. Every answer shows where it stands on its plate: sending, sent, failed and why.

Pressing an island opens the closer look (`agentPeek`): the whole command, the last steps, the agents under it, the files, the meters, Stop, Nudge and the chat.

## 5. How it is made

Core (`TailscodeCore/Sources/TailscodeCore/Colosseum/`), toolkit-free, does everything but put pixels on glass:

1. `ColosseumNews` keeps the board, the hour and the person's answers, and reads them into an `AgentWall`.
2. `ColosseumDesk` takes that reading on a queue of its own, where `ColosseumComposer` sets the page (every line, plate, control and island), and hands it to the thread that draws.
3. `ColosseumWar` turns what changed between two readings into acts, blows and callouts, all functions of absolute time and a seed: the same war is drawn at 60, 120 or 144 Hz.
4. `ColosseumPainter` writes a `ColosseumFrame` of instances for 26 small programs. The shaders are written once, in a dialect both Metal and OpenGL compile (`ColosseumShaders`): macros for the entry points, no reserved word of either language as a name. Mesa refuses what NVIDIA lets pass, so a new shader is tried on both.

Two backends draw that frame: `TailscodeMetal/Colosseum` on Apple, `ColosseumGL` with `CColosseum` on Linux. `colosseum-render` builds against either and draws any moment to a PNG or weighs every program; it is one source file in the Metal package, linked from the Linux one (the Mac scripts leave `TailscodeLinux` behind).

What keeps it cheap:

- The sky is painted in strips over several frames at half size, and the ground, its relief and the bank at the front once; then they are only sampled.
- An aura or a flame is noise only where it can burn: a pixel outside anything it could reach is let go before the first of it.
- Faces are painted at most 66 times a second into an atlas; words are laid into a sheet once, when they change.
- Light is one half-float buffer at a quarter of the screen, and lamps are added into it rather than drawn into every surface.
- `ColosseumPace` says how often to draw: every refresh while there is a fight, words on their way or a globe in the air; 60 a second at the desk and 30 on a phone while nobody fights; one a second once a quiet camp has dimmed; only when something changes with the fight set to still; and none at all while nobody can see it.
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

No iPad has been measured on a device yet: on the M5 Pro a frame the size of an 11-inch iPad's costs 0.46 ms of GPU where a phone's costs 0.36.

A display's rate lets a GPU slow its clock until it is just quick enough, so milliseconds read at 60 Hz say little: the XS reads 12 for the frame it can draw in 3.5. `TAILSCODE_COLOSSEUM_WEIGH` draws flat out for that reason.

## 7. Trying it

- Any second of the demo's war: `colosseum-render --size 1200x800 --agents 6 --at 14.4 --out war.png` (`Order` in `Render.swift` lists the rest; `--weigh` prices each program).
- iPhone and iPad (DEBUG): `--demo --agents`, `TAILSCODE_COLOSSEUM_AT=<seconds>`, `TAILSCODE_COLOSSEUM_DO="3:hold=0.5;5:drop;6:leave"`, `TAILSCODE_COLOSSEUM_BENCH=<seconds>`, `TAILSCODE_COLOSSEUM_SKIP=<program,…>`, `TAILSCODE_COLOSSEUM_WEIGH=<frames>` (what each program costs flat out). `scripts/shots-colosseum.sh` photographs an iPad and every Duo pose.
- Mac: `--open colosseum`, `colosseum-look`, `colosseum-style`; `TAILSCODE_COLOSSEUM_BENCH` as on the phone; `TAILSCODE_DRIVE='3000:colosseum=toggle;6000:colosseum=look:0'` presses its buttons (`ColosseumDrive`), and `--bench agents-check` runs its checks.
- Linux: `scripts/dev-linuxapp.sh drive 'colosseum'`, then `colosseum=scene:<name>`, `colosseum=press:<kind>`, `colosseum=hold:<share>`, `colosseum=bench:<seconds>`, `colosseum=state`; `TAILSCODE_SELFTEST_ONLY=colosseum`.
