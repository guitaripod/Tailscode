# Agents — the arena

Superseded (2026-12-22) by the Colosseum, `docs/colosseum.md`; the code this describes is gone. Kept for the reasons and the measurements.

Asked for (2026-12-21): remake the Agents board as a battle arena where every running agent fights the others in a rumble, each move true to the work it is doing, mapped to a battle royale; the Watch wall is enough to monitor, so the board was redundant, and the arena is something to leave on as decoration that still tells the truth. Then: Metal, 120 fps, efficient, because a real game will grow in this full-screen view.

The board's Now and Hour lenses are gone on all three clients (`agentsBoard` and `agentsHour` left the registry); the Agents window is Watch | Arena, and the peek, the asking cards and every action stay as `docs/agents-board.md` §5–§6 describe them. Parity: `agentsArena`, `agentPeek`, `agentsDrawer`.

## 1. The rules of the fight

- **Every move is the work.** `ArenaActs` reads the tool call `AgentTower` already published: an edit or a write is a strike on a rival, a shell command a cast, a read or search a scout, a web fetch a volley, a subagent or workflow a summon (its workers fight beside it as minions), a to-do update a rally, a skill a flare, anything else a jab, a failed call a backfire, a compaction a heal, a newcomer enters. The move says what it touched (+120 −35, the file, the command's first words). Nothing is invented: a quiet agent guards, a thinking one meditates.
- **Health is the window left**, the share of the model's context still free, never damage. Every hit is blocked, so nobody loses health to a rival.
- **Endings are the turn's.** A failed turn is K.O., a finished one is Victory, one waiting on the person stands frozen in crystal calling for them, a retry is dazed, a machine that stopped answering leaves a ghost.
- **Deterministic.** `ArenaRumble` steps on absolute time and a seed; the same state draws the same fight at 60 or 120 Hz. A fighter keeps its place while it stays.
- **The stands.** Running sessions the tower does not watch (past six) sit in the stands as seats (`ArenaStands`); pressing one opens its peek. The crowd behind them pulses on its own.
- **Reduce Motion** holds the stage still and tells every state in the roster.

## 2. Where it lives

- Core, toolkit-free: `ArenaRumble` (+`Moves`, +`Frame`) makes an `ArenaFrame` per frame, `ArenaScene` (+`Face`) turns it into renderer-neutral fills (layers with add/cut and nonZero/evenOdd), sprites (glow, dot, ring) and texts, `ArenaGround` and `ArenaEffects` the stage and its sparks, `ArenaHUD` the roster, which a client hands its interface at most 8 times a second. Faces are `AgentCrest` posed by `FaceMotion`, auras and transformations included. `WallCadence.gameRate` sets the pace: every refresh up to 165 Hz, every second one above.
- iPhone, iPad, Mac: `TailscodeMetal/Arena` — `ArenaEngine` steps on a thread of its own, `ArenaRenderer` draws fills stencil-then-cover at 4× MSAA with bloom, on `CAMetalDisplayLink` capped at 120. `arena-render` renders a frame to PNG headlessly. The phone opens it as Home's trailing drawer.
- Linux: `AgentsArenaStage` over `CGtkShim/arena.c`, GSK nodes on the Vulkan renderer at the display's own rate, and a baked still backdrop at 20 fps under the software renderer.

## 3. Linux at the display's rate

Fullscreen 2112×1333 in a hidden gamescope at 144 Hz, release: from 66 fps at a 72 target (10.5 ms a frame, 72% of a core) to 142–144 fps at 144 (3.0 ms cycle, p99 about 5 ms, 43–52% of a core; step 0.47 ms, record 1.2 ms).

- A frame's fills are painted by cairo into an atlas of 512×248 ARGB pages on a small thread pool (largest run first, work stolen by atomic index, the main thread helping), each run of consecutive fills one clip plus texture node. Bigger pages upload slower; smaller ones cost more nodes.
- The crowd is baked into three band textures that pulse by opacity.
- GTK 4.24 Vulkan traps, each an offscreen every frame: `gtk_snapshot_append_scaled_texture` (beams use the plain append), and a gradient with more than seven stops (the floor has seven). Every new `GdkMemoryTexture` gets its own upload image, so pages are few and small.

Bench: `drive '4000:agents;6000:agents-fullscreen;14000:agents-bench=8'`; the line ends `arena step= record= atlas=`.
