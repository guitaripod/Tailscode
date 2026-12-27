# Neural trace: performance

What the head costs, what can be taken away without taking anything from the picture, and whether it should be drawn with Metal. Everything below that has a number was measured on the real assets and the real shader; what was not measured says so.

## The answer

- **Metal on iOS and the Mac. On Linux, the CPU: a delta compositor in Core. Not OpenGL.**
  - On iOS a layer cannot carry the per-channel tint this look is built on: `CALayer.filters`, `backgroundFilters` and `compositingFilter` are documented "not supported on layers in iOS". Without a shader the choices are one pre-tinted picture per theme and state, or thirteen masked layers (offscreen passes on every frame). Core Image kernels are Metal underneath.
  - It is the path the orb already takes (`PresenceOrbView` is an `MTKView` that pauses when its frame is `settled` and when it has no window), so the lifecycle, the `isPaused` discipline and the tempo (`CAFrameRateRange.activityTempo`) already exist.
  - Linux cannot use a `GtkGLArea`. `shim.c` records why the orb left it: on the vendor's EGL stack "an animating GL area leaks about seventy megabytes a minute, whatever the render callback does", and the orb is the reason the app draws its creature on the CPU. A brain that animates for the whole of a turn on that stack is out. The Linux client composites on the CPU: the rest picture of the head is composited once per theme and size, and each frame only the pixels that move are recomputed (the active zone's rectangle, the eye, and a sparse list of fibre pixels for the ripple), across cores, into a cairo surface. The same pure-Swift compositor in Core is the reference for the shader, the golden for the tests and the painter for share posters on every client.
- **The fill cost is not the problem.** On an RTX PRO 6000 the whole head is 16 µs a frame at 1280 × 840. A phone GPU is a small fraction of that card, so the absolute figure does not carry over; what carries over is the ratios below. The costs that matter on a phone are frames drawn while nothing changes, memory and wake-ups, and those are policy, not shader work.

## Measured

### GPU time, real GPU

Chromium with ANGLE over Vulkan reaches the NVIDIA card (`--headless=new --enable-gpu --use-angle=vulkan --enable-features=Vulkan --ignore-gpu-blocklist`); the default headless shell silently falls back to SwiftShader, so the frame costs quoted earlier in `docs/neural-trace.md` were software figures. `EXT_disjoint_timer_query_webgl2`, 120 draws, the smallest of three medians, the shader exactly as in `hero2.js`. `docs/neural-trace-mocks/src/bench.py` reproduces it.

| Pass | 1280 × 840 | 2560 × 1680 |
|---|---|---|
| interior now (full screen, 7 fetches) | 8.1 µs | 23.6 µs |
| early-out outside the dome | 6.6 | 17.3 |
| **drawn as the dome's mesh only** | **6.5** | **12.4** |
| dome mesh, packed channels (5 fetches) | 5.9 | 11.8 |
| plus sRGB colour texture | 5.9 | 11.7 |
| one zone's quad, 3 fetches | 2.5 | 2.9 |
| front now (full screen, 6 fetches, blended) | 8.3 | 24.0 |
| front as one static blit | 4.2 | 10.8 |
| eye, ear and ribs quad only | 2.5 | 2.8 |
| **a working frame now** (interior + front) | **16.4** | **47.6** |
| dome packed + front now | 14.2 | 35.8 |
| dome packed + eye quad (front static) | 8.4 | 14.5 |

The 2× scale (a Retina Mac or an iPad) is where the mesh matters: coverage, not arithmetic, is what the card pays for. The sRGB texture format changes nothing in speed; it is for correct blending.

### What each layer can lose

The whole composite, rebuilt with one layer replaced by a down-and-up-sampled copy, against the full-resolution reference (PSNR; above about 40 dB is invisible in this content).

| Change | PSNR | SSIM | Verdict |
|---|---|---|---|
| glass at half resolution | 51.5 dB | .9985 | free |
| interior colour at half | 41.3 | .9977 | free |
| bloom at 1/8 instead of 1/4 | 50.1 to 52.8 | .9991+ | free |
| chassis at half | 39.1 | .9866 | keep full (edges, rivets, seams) |
| the four colour/mask groups at half | 34 to 36 | .98 | keep full (starfield, hex lines) |
| masks quantised to 6 bits | 54.7 | .9999 | free |
| colour layers quantised to 6 bits | 50.7 | .9965 | free |

### Block compression

ARM's astcenc at its thorough setting on the real files. Per-channel PSNR, so a channel bleeding into another would show.

| Layer | ASTC 4×4 (8 bpp) | ASTC 6×6 (3.6 bpp) | ASTC 8×8 (2 bpp) |
|---|---|---|---|
| chassis | 53.1 to 53.9 dB | 45.3 to 47.2 | 41.6 to 43.8 |
| interior | 49.4 to 50.5 | 41.4 to 42.0 | 37.7 to 38.0 |
| glass | 55.1 to 55.9 | 49.8 to 50.5 | 44.8 to 48.1 |
| masks (unpacked RGB) | 65.4 to 105 | 50.9 to 94 | 44.7 to 99 |
| masks packed into RGBA (12 channels in 3 textures) | 57.5 to 82.8 | 47.6 to 66.4 | not run |

Nothing bleeds between channels, and 6×6 stays above 47 dB on every mask channel. 8×8 is out for the colour layers (the interior drops to 37.7 dB).

### Memory

| | Now (RGBA8) | Proposed |
|---|---|---|
| chassis | 4.3 MB | ASTC 4×4, 1.05 MB |
| interior | 4.3 | ASTC 6×6, 0.47 |
| glass | 4.3 | half resolution, ASTC 4×4, 0.27 |
| masks | 5 × 4.3 = 21.5 | 3 packed RGBA (the visor backing is dropped), ASTC 6×6, 1.4 |
| bloom | 5 × 0.27 = 1.3 | 1/8 resolution, packed into 3, about 0.2 |
| **total** | **35.7 MB** | **about 3.4 MB, 4.5 MB with mips** |

The bundle carries the same bytes as ASTC (about 3.4 MB) in place of 0.6 MB of WebP; it also removes the decode and the 36 MB transient. The fetch count falls from 13 to 9 (interior 7 to 5, front 6 to 4).

### Linux: CPU time per frame of the CPU compositor

Process CPU time (`clock_gettime(CLOCK_PROCESS_CPUTIME_ID)`, every worker counted) per frame on the real layers, release build, i7-14700K, the delta frames drawn by one worker with the 16-row floor the stage sets, the full frames by four. `TailscodeCore/Tests/TailscodeCoreTests/NeuralRealAssetsTests.swift` (`cpuTimePerFrame`) prints the same measurements.

| Frame | 760 × 499 before | after | 1536 × 1008 before | after |
|---|---|---|---|---|
| full, settled | 25.9 ms | 4.5 | 97.5 | 24.8 |
| full, settled, one worker | 16.7 | 3.2 | 65.3 | 13.7 |
| full, with a dive | 64.9 | 34.5 | 270 | 154 |
| delta, working (shell zone breathing, ripple) | 9.24 | 1.26 | 36.3 | 5.2 |
| delta, thinking | 4.64 | 0.97 | 19.0 | 3.9 |
| delta, sweep (whole dome) | 24.6 | 3.45 | 100 | 14.4 |
| delta, needs approval (heartbeat) | 4.29 | 0.30 | 17.5 | 1.2 |
| delta, compacting (crunch and sweep) | 35.5 | 10.0 | 143 | 39.7 |
| resident set, idle / after a live turn | 16 / 16 MB | 18 / 22 | 65 / 65 | 74 / 90 |

What paid, in the order it was found:

- **Cost follows lit pixels, not the dirty rectangle.** `NeuralLitIndex` holds, once per size, which of the twelve channels (and whether the interior has alpha) light each pixel; a delta draws the pixels of the channels that changed, clipped to the dirty region, from ascending lists built when first asked for and cached. A pixel then sums only the channels it is lit by, in channel order, so the answer is the one the every-pixel loop gives.
- **A full render is two memcpy and the lit pixels.** The interior's rest picture existed; the front's (chassis and glass, nothing glowing) is now made once too (`frontRest`). A frame draws only the pixels a channel lights over them.
- **The gamma encode is a lookup, not `powf`.** A log-spaced table finds the one rounding threshold a value can be next to, so the byte is `byte(powf(x, 1 / 2.2))` except where the two differ by a rounding tie (35 bytes in the 36 goldens, never by more than one level).
- **The ripple is a table.** The sine and cosine of the distance to the active point are kept for every link pixel (the last two points), so the ripple at a pixel is two products and a subtraction; the sine and the square root are paid once per zone change.
- **Library calls out of the loops.** `rounded(.down)` is a call on a baseline x86-64, and `SIMD3.clamped` and the generic pointwise min and max were not inlined; the floors are a truncation and a step, the clamps are written out.
- **The crunch skips what is clear.** A flag per 8 × 8 block says whether a bilinear sample taken in it can read any of the four layers, the pixel's nearest zone is a table, and a pixel outside the box of everything lit is the rest picture.
- **Workers cost processor time.** The same full frame costs 3.2 ms with one worker, 3.7 with two and 4.5 with four on this machine, so a pass gives a worker only when it has 100 000 pixels for it: on the stage a full frame is drawn by one worker whatever `fullWorkers` says, and at 1536 wide by up to four. The stage's `deltaWorkers` of one stays right.

What did not: a vectorised `pow` for the dive (`powf` is 3.4 ns, the polynomial 13), a hand-written `exp` for the sweep (slower than `expf`), skipping blank blocks in a dive (the zoomed picture has almost none), and a branchless encode (slower on real data, which is mostly dark). A dive frame is bilinear reads of four layers and stays at about 1.8 times cheaper.

## What to do, in order

1. **Run at the app's tempo.** `ActivityTuning.frameRate` is 30 (24 at the least), pinned through `CAFrameRateRange.activityTempo` for every mark, and its own comment says a swell or turn "needs no more than this many frames". Breath (1.9 s), heartbeat (1.6 s, the sharpest feature at about 70 ms a beat) and sweep (1.05 s) all fit; the largest breath step at 30 fps is 3.6 percent of the range. The mocks ran at the display rate; they now step at 30. Only a dive and a scrub use the display's rate, and they last a second.
2. **Draw nothing that did not change.** The orb's rule: pause when the state is still, when the view has no window, when it is scrolled out of sight, when the window is occluded, and when the app is inactive. `MTKView.isPaused = true` with `enableSetNeedsDisplay` (documented as behaving like a `UIView`) for rest, hover and theme changes.
3. **Draw the dome, not the screen.** A triangle fan of the window outline (about 100 vertices, a Core constant) instead of a full-screen triangle: 20 percent faster at 1280 and 47 percent at 2560, and the pixels outside the head are never touched. Apple states A11 and later improved `discard`, so the mesh is for coverage rather than for avoiding `discard`.
4. **Compress and pack** as in the tables: ASTC on Apple (every Apple GPU from the A8 up, Apple silicon Macs included; BC is only guaranteed from the A17 and M3 generation, so it is not an option there), BC7 where the Linux driver offers it, else RGBA8, with the same packed layout. Precompiled textures upload with `replace(region:)` and no decode. Mipmaps stay in (about a third more) so a head shown at 365 pt does not shimmer. The few Intel Macs macOS 26 still supports have no ASTC: keep an RGBA8 set only in the Mac build.
5. **One set of textures per process**, loaded once at idle on a background queue, kept while any brain is open (`PaneLifetime`), shared by every window and pane. A glyph stands in until it is ready.
6. **`CAMetalLayer.maximumDrawableCount = 2`** (valid from iOS 11.2 and macOS 10.13.2, default 3): one drawable fewer (4.3 MB at 1280 × 840) and a frame less of latency. Draw rarely, so two is plenty.
7. **No per-frame allocation.** A triple-buffered uniform ring filled by `NeuralFrame.at` (13 intensities, 13 tones, a dozen scalars). The mocks allocate typed arrays per draw; the clients must not.
8. **Let the render server run the nodes.** A waiting node's heartbeat and a running node's breath are `CAKeyframeAnimation`s pinned with `runAtActivityTempo()` (the app already does this for its marks), so they cost no app CPU. Past about 60 nodes the layers give way to instanced SDF shapes in the same pass.
9. **Incremental layout.** `NeuralLayout.append` is O(1) per tool part (a per-zone counter for the slot, an edge to the previous group, a via dot when both sides fan); a transcript is rebuilt on every streamed token, so the brain's input changes only when a tool part appears or changes status, and never per token. Edges are de-duplicated by path (this brought a 174-step turn from about 170 wires to a few dozen).
10. **Function constants for the variants** (light-theme spill, ripple, sweep, crunch, rainbow): the pipeline is specialised at creation so a state that does not use a term pays nothing for it.
11. **Linux**: the Core CPU compositor behind three overlaid drawing areas (interior, nodes, front), the tick at the activity tempo through `gtk_widget_add_tick_callback`, a frame only when something moves, work split over cores with `concurrentPerform`, no GL area anywhere.
12. **Governor**: `TileGovernor.animation(level:reducedMotion:)` already decides what a level may animate; calm draws everything, strained drops the ripple, sweep and crunch, critical keeps the glyph. Low-power mode counts as strained (the client reads `isLowPowerModeEnabled`; Core has no setting).

## Worth doing only if a phone profile asks for it

- **Static front plus an eye overlay**: the chassis and glass drawn once into a texture and redrawn only on a theme or size change, with the eye, ear and ribs as a tiny quad. Measured saving 5.8 µs of a 14 µs frame on the card, but on a phone the compositor blends that static layer over the interior every frame, so part of it moves rather than goes away.
- **Rest composite plus zone quads**: bake the plate and its rest glow into one texture per theme and add only what moves (one zone: 2.5 µs against 8.1). It needs a persistent offscreen target and a re-bake on every theme and state change.
- **One pass with the nodes in the shader**: a single opaque layer, no layer sync, the nodes get the bloom too. It needs a numeral atlas and an accessibility overlay. Not needed unless layer compositing shows in Metal System Trace.

## Not worth it

- Half-resolution masks, chassis or the whole stack (34 to 39 dB), ASTC 8×8 on colour (37.7 dB).
- Core Animation filters for the tint (unsupported on iOS), pre-tinted images per theme, SpriteKit, SceneKit, Core Image kernels.
- Hand-optimising `pow` and `sin`: the sRGB format saved nothing measurable and the ripple's `sin` is gated by a constant already.
- Rendering the interior below the screen's resolution while it animates: the dive zooms into it.

## Verified, refuted, not found

From the platform documentation: layer filters unsupported on iOS (verified); `maximumDrawableCount` 2 or 3, default 3, but from iOS 11.2 not 13 (corrected); `MTKView` on-demand drawing (verified); `preferredFrameRateRange` iOS 15 and macOS 14, `NSView.displayLink` macOS 14 (verified); ASTC on Apple2 and later, BC on Apple9 only with some Apple7 and Apple8 iPad parts (verified); sRGB conversion on sample and write in hardware (verified); function constants specialise at pipeline creation (verified). `GtkGLArea` has `auto-render` and `queue_render`, but is not used: see the Linux note above.

Not found in Apple's documentation, so not relied on: that `half` arithmetic is faster (an unsourced rule of thumb; measure with Metal System Trace).

## To measure next

On the iPhone Air in Xcode's Metal System Trace: GPU time per frame for the interior and the front, with the assets as ASTC and mipmapped; energy over a minute of a live turn at the activity tempo against 60 fps; time to first picture on a cold open. On Linux, CPU time per frame of the delta compositor and the resident set across a long turn.

## Applied: what the audit found in the existing clients and what was done (2026-10-17)

The three clients were read for clocks that ignore settled, hidden or occluded, per-frame allocation, work per streamed token and the orb's CPU cost. Each item below was changed in the same change as the brain.

| Finding | Change | Measured |
|---|---|---|
| LiveCascade repainted the whole answer on every display frame for the whole turn (iOS, Mac) | Core `CascadeTempo` (`.stopped`, `.activity`, `.display`), `LiveCascade.tempo/isResting/textRevision/paintRevision/restPhase`: the band finishes its pass at the activity tempo and the row rests; clients key repaints on the revision and repaint the tail | iOS demo send: 70 + 52 ticks over a turn's writing bursts against about 60 a second; Mac 20 s of a streaming turn 4.30 s CPU before, 1.93 s after (Lines), 2.77 s with the brain |
| Linux reveal read text every frame (`reveal.c`, `ChatPaneCascade`, `CascadePainter`) | the frame fast path reads no text, the label's base render node is cached, the clock follows Core's tempo | the reveal runs at the display rate while calm (about 2 points of a core on a 60 Hz harness; `TAILSCODE_REVEAL_RATE=30` restores the old rate) |
| Linux `noteDoubledRows` hashed bodies per token | `DoubledRowWatch` hashes only the row whose length changed | |
| Transcript rebuild and diff scaled with the conversation (iOS `ChatViewController`, Mac `TranscriptViewController`) | rows remembered per message by revision (iOS `SegmentRowMemo` extended, Mac `TranscriptRowBuilder`), the turn cache keeps 4,096 turns, `keepRead` fires only when the newest message changed | iOS one streamed token: 28.0 to 7.4 ms of rows at 2,400 messages, 75 to 21 ms at 6,000; Mac 1.5 to 0.6 ms at 703 rows |
| Per-badge `CADisplayLink`s (iOS, Mac) | `CAKeyframeAnimation` on the render server locked to absolute time | no app CPU for a breathing badge |
| Display links gated on the window only (Mac call face, forge ring, studio stage, tile runtime, orb) | one `DisplayGate`: window occluded or app inactive stops them; the tile runtime and the card's own clocks go on in a window on screen beside another app (`isOnScreen`) | |
| Linux orb: per-pixel eight blobs with `expf` and `atan2f` | zero weights skipped, bytes identical but one level | 0.32 to 0.20 ms a frame at 1x, 1.17 to 0.78 at 2x; the orb's cost on a live turn about 1.6 points of a core to about 0.1 |
| Linux aura: 384 `cairo_stroke` a frame | segments cached and batched by colour; gradient strokes are smooth where round caps drew a bead at every joint | 0.81 to 0.28 ms a frame |
| Per-orb Metal devices (orb, aurora) | one process-wide `NeuralMetalContext` (device, queue, library, pipelines) warmed off the main thread and shared | |
| `Theme.Ramp.font` had no cache; Aurora built colours every frame | fonts memoised per role, colours resolved once per theme change | |
| Full-size image decode on the main thread (`ImageBubbleCell`), Game Center at launch, a 100 ms stall monitor forever | ImageIO thumbnails off main with the full bytes kept for the viewer, Game Center at idle, the monitor backs off to 250 ms after 5 s without a touch | |
| Always-on one-second timers (Mac Seatbelts, Watchdog) | stop when nothing changes | |

Not done: the iOS data-source diff is not tail-only, a single 90-message turn costs 3.4 to 3.9 ms a token on the Mac because the turn is re-read whole (an incremental turn read in `NeuralTurnCache` would fix it), the Linux Seatbelts one-second tick and the Linux cascade's chained entrance timeouts were not revisited, and nothing was measured on a phone (Metal System Trace on the iPhone Air is still the next measurement).

## Mac, scroll handoff and per-state costs (2026-10-23)

`TailscodeMac --bench brain` (Release, the macbook, main-thread CPU in a window that is never ordered front) before and after the scroll handoff, the hover revalidation and the bounded realize loop. The machine was shared with other builds (load average 35 to 130), so absolute figures are upper bounds; before and after were run back to back and agree within the noise.

| | before | after |
|---|---|---|
| scroll event over the step list (median) | 0.003-0.005 ms | 0.003 ms |
| scroll event over the account, 29 / 174 / 600 steps (median) | 0.43 / 0.83 / 1.42 ms | 0.42 / 0.84 / 1.42 ms |
| open one brain, 29 / 174 / 600 steps (median, move landed at once) | 29.8 / 36.7 / 31.9 ms | 27.8 / 35.3 / 36.7 ms |
| close one brain (median) | 11.0 / 16.8 / 18.2 ms | 11.7 / 16.9 / 17.3 ms |
| streamed token as a card, brain's own mean, 100 / 600 / 2,400 turns | 0.214 / 0.299 / 1.144 ms | 0.200 / 0.295 / 0.785 ms |
| streamed token open, brain's own mean, 100 / 600 / 2,400 turns | 0.690 / 0.644 / 0.611 ms | 0.612 / 0.805 / 0.585 ms |
| nothing arriving, open | 0.9 / 0.0 / 0.0 ms of each second | 0.8 / 0.1 / 0.0 |

The scroll handoff asks Core once per event (a few reads of the scroller's geometry), so it costs nothing a wheel can feel; the account's 0.4-1.4 ms an event is its realize, unchanged. `--bench brain-open[=rounds]` repeats the open and close for `sample`; on the loaded machine the main thread's own time was spread over string and Unicode-property work in the account and list builds with no single hot spot.

## Opening a long chat (2026-10-23)

Opening a chat used to read every turn into steps and make a `NeuralBrainModel` for each, on the main thread, in one go: about 0.35 ms a turn on the phone's simulator, so a 300-turn chat paid 36 ms inside the push and the first back swipe. It now places each brain from its **outline** and reads a turn's steps, makes its model, answer and prompt only when something looks at it.

- `NeuralTurnOutline` (Core, `NeuralTurns.outline(messages:running:awaiting:)`) is one pass over a turn's parts that classifies them and builds no detail line, output excerpt or diff tally: whether the turn is a brain (`stepCount`), the part its row goes before (`anchor`, `anchorMessageID`), the few parts the client keeps its own rows for (`keptPartIDs`, so `consumes(_:)` is a set lookup and no set of every part is built), the task-board calls, the answer, how it ended. A test holds it to the turn `NeuralTurns.partition` reads for every demo conversation and for 4,000 random turns, part by part.
- `NeuralTurnCache.partitionList` returns a `NeuralTurnList` whose elements are `NeuralTurnSlot`s: the outline now, the `NeuralTurn` the first time the list is indexed at it (`isRead(at:)` says whether), and a `generation` that is the same for as long as the turn is the same turn. A streamed token still replaces only the tail slot; every earlier slot, read or not, is shared.
- iOS `BrainStore` stamps a settled turn's row from its generation, outcome and face inputs and never from its model, so reading a model for the first time leaves the row exactly as it was and no cell is reconfigured by being looked at. The newest turn and a running one keep their model-derived stamp and are made at once, because the chat's status, haptics and Live Activity read them. Find reads `searchText(for:)` (made once per generation) and, while the bar is open and the chat is seen, a `BrainSearchWarmer` reads the rest in slices of 2 ms, newest first; a keystroke before it is done searches what is read, and the search runs again when it finishes. The Mac does the same in `TranscriptViewController` (`startFindIndex`). Linux reads a turn when its row's widget is made.
- Classifying a tool name (`ToolCall.summaryKind`) costs 2 us for a name the table knows and 8 for one it does not, and a transcript asks it of every step it holds; `ToolKindMemo` (`ToolCall.cachedKind`) answers it once per name. That alone took the eager partition of a turn of one thought and four tools from about 46 to 19 us.

What a cold open pays for Ironwit, the same conversations before and after (Release; Core on the i7-14700K, the phone on the iOS 26.5 simulator built `-O` on an M-series Mac under load, median of three runs; the Mac and Linux are their own Release builds):

| | before | after |
|---|---|---|
| Core, partition + models + rows, 40 / 300 / 1,500 turns of one thought and four tools | 5.8 / 27.6 / 136 ms | outlines 0.08 / 0.61 / 3.1 ms |
| Core, the same with 24-step turns, 40 / 300 / 1,500 | 27 / 207 / 1,104 ms | outlines 0.62 / 4.7 / 26 ms |
| iOS `BrainStore.prepare`, 40 / 300 / 1,500 turns | 2.2 / 15.5 / 76.7 ms | 0.14 / 0.66 / 2.85 ms |
| iOS `prepare`, 24-step turns, 40 / 300 turns | 15.0 / 111 ms | 0.81 / 3.7 ms |
| iOS, 40 turns of 24 steps and 20 KB outputs | 25.6 ms | 1.5 ms |
| iOS, the model of a turn nobody had looked at, made when its card is configured | 0.006 ms (it existed) | 0.06 ms (one turn), 0.12 at 1,500 |
| iOS, the open bench (`TAILSCODE_BENCH_OPEN`), Ironwit's share of one open: all passes / longest pass, 40 turns | 2.6 / 2.3 ms | 1.8 / 0.4 ms |
| the same, 300 turns | 36.1 / 30.7 ms | 5.1 / 1.5 ms |
| the same, 1,500 turns | 94.9 / 81.5 ms | 12.3 / 3.4 ms |
| iOS, a streamed token on 40 turns of 24 steps, brain preparation | 0.101 ms | 0.105 ms |
| iOS, the same with 20 KB outputs | 0.139 ms | 0.144 ms |
| iOS, a process after 30 open and pop cycles of a 300-turn chat | 56 MB, every view released | 55 MB, every view released |
| Mac `--bench brain-cold`, 40 / 300 / 1,500 turns of 14 messages | 13.3 / 139.7 / 1,731.8 ms | 0.53 / 2.1 / 10.3 ms |
| Mac `--bench brain-stream`, the first whole read in a run at 600 / 2,400 turns | 344 / 3,567-3,714 ms | 5 / 19-21 ms |
| Mac, a streamed token as a card, the brain's own mean, 600 / 2,400 turns | 0.38-0.40 / 0.45 ms | 0.42-0.53 / 0.41 ms (the machine was loaded; the median is 0.02 / 0.01 ms in both) |
| Linux, the brain ledger's first pass, 40 / 300 / 1,500 turns of 14 messages | 6.7 / 52.9 / 264.6 ms | 0.5-0.9 / 3.5-3.9 / 20.5-23.5 ms |

The iOS open bench's longest single main-thread turn at push (110-150 ms at 40 to 300 turns, 227-237 ms at 1,500) is not Ironwit's: the Lines style measures the same (134-137 ms at 40 turns, 91 at 300), and it is the chat's own build, the row builder and UIKit's layout of the first screen. What Ironwit added to it was a pass of 2.3 ms at 40 turns, 30.7 at 300 and 81.5 at 1,500; it is now 0.4, 1.5 and 3.4.

The cost that is left grows with the conversation, about 1.9 us a turn of one thought and four tools on the phone and about 12 us a 24-step turn on the desktop, because every turn is still placed when a chat opens: the row builder walks every message and asks the layout about each, and a turn has to be placed for it to be asked. The pass is therefore under 2 ms up to about 1,000 short turns or 160 long ones on the phone and passes it linearly beyond that. Placing turns on demand, as the builder reaches them, would make it independent of the length once the builder itself walks a window of the conversation instead of all of it; the store's loops over `turnIDs` and the table are the next cost after the outlines.

`NeuralColdOpenBenchTests` (`NEURAL_COLD_BENCH=1`, release) prints the Core figures; the in-app probe is `TAILSCODE_NEURAL_PERF=1` with `TAILSCODE_NEURAL_STATE=shell TAILSCODE_NEURAL_LARGE=174` ("open cold N turns", "then a token"); `TAILSCODE_BENCH_OPEN` also logs `bench brain prepare` and `bench brain realise` lines for the store's own passes. On the Mac `TailscodeMac --bench brain-cold[=40,300,1500]`, on Linux the `efficiency` brain group of the selftest (`TAILSCODE_BRAIN_GROUP=efficiency`) prints "brain ledger: a cold pass".


## Opening and closing one Ironwit (2026-10-23)

`TailscodeMac --bench brain-pane[=turns[:steps,steps]] [--rounds n]` opens and closes the newest turn of a 100-turn conversation through the real `TranscriptViewController` in a window on screen and times every main run loop turn from the press to the end of the move in the main thread's own CPU (`BrainTurnMeter`). It needs the display awake (`caffeinate -d -u`), because the move runs on a display link. The longest turn is the figure that matters: a frame is lost for every 8 ms (120 Hz) past it. Release, the macbook, before and after run back to back from the same checkout; the host was loaded by Spotlight indexing (load average 10-23 at the one-minute mark during the runs below), so read the pair and not the absolute numbers.

| | before | after |
|---|---|---|
| open, longest turn, 29 / 174 / 600 steps (median of 8 warm opens) | 42.7 / 51.5 / 54.9 ms | 12.3 / 12.4 / 13.8 ms |
| close, longest turn | 26.7 / 32.9 / 40.5 ms | 8.6 / 14.2 / 16.3 ms |
| CPU of the whole open move | 287 / 319 / 327 ms | 156 / 183 / 202 ms |
| CPU of the whole close move | 186 / 198 / 220 ms | 87 / 117 / 155 ms |
| turns of an open over 4 ms | 23 / 26 / 23 | 10 / 16 / 22 |
| first open of the process, longest turn | 57 / 86 / 93 ms | 22 / 21 / 22 ms |

What cost the time, found by sampling and by counting what each layer was asked to draw:

- Everything the press built (stage, list, account, footer) was built in the press's own turn, and the pane rebuilt its rows in the same turn. The press now builds nothing; each tick of the move builds the next part (`NeuralOpenSchedule` in Core: head, steps, nodes, account, story, footer), the account's items three to a frame, and the rows are rebuilt when the move has landed (`BrainStore.defersRebuild`).
- A view whose frame changes makes every view under it draw again. The row grew a few points on each frame of its move, so the page, the account and the list were drawn again on every frame (7-10 ms a frame). The row now keeps the frame it will rest at (`RowMotion`, `TranscriptColumn` lays the rows below out from the height the move has reached and the page from the final height), shows itself through a mask that grows with Core's height, and the account slides by a transform of a carrier view; the page is scrolled to the final row at once and eased by the render server.
- The account was read from the model on the main thread; it is read on another thread while the press is answered.
- Fonts of the ramp were made from descriptors on every use (cached once per scale); a card at rest is drawn once into a picture and put down from it (a page asking every card to draw again found them 4 ms of drawing); pills, buttons and strips marked themselves for drawing when set to what they already held; the list redraws only the rows a frame changed; the card's content for a move is made once; the stage makes its nodes and wires a frame after its head.
- `--bench` states the pane's cold costs apart: the first open of a process costs 22 ms in its longest turn.

Linux (`TAILSCODE_TRACE=1`, `lagprobe` around one open in the headless harness on display 81, Release, worst lateness of a 10 ms timer, four runs each): 29 steps 15 / 18 / 14 / 12 ms before, 10 / 6 / 8 / 11 after; 174 steps 16 / 20 / 16 / 17 before, 16 / 19 / 16 / 17 after (the head's first frame, not the build, is the longest block there); the longest gap between two frames of the move at 29 steps 18.6-20.0 ms before, 17.2-17.5 ms after (one 60 Hz frame is 16.7). The press builds the head, and the list and the account arrive one to a frame, the account read on another thread.

A regression guard runs in `--selftest` (`BrainOpenChecks`, a child process of the binary): the median of the longest turns of several opens and closes must stay under 22 ms and none past 45 ms; it says why it did not run and does not fail when the host's load average is over 4 a core or the display did not tick the move.

## Scrolling an Ironwit (2026-11-29)

Asked as "scrolling ironwit like here or the view that opens on iOS is still very jittery and not fun to browse". Measured on the iPhone XS (60 Hz, iOS 18.7) and the iPad Pro M1 (120 Hz) with `TAILSCODE_SCROLL_BENCH`, which now also scrolls the account's sheet (`sheet`, opened by a `TAILSCODE_NEURAL_WALK` `sheet` step; a fourth field `here` starts where the list stands and reads upward), counts the frames on which what was on screen moved by anything but the scroll (`jumps`) and writes a `SCROLL_COST` line a pass that prices each part by name (`ScrollCost.time`). Optimised dev build, a chat of thirty turns of twenty-four steps with the newest turn's Ironwit open and its head animating, and the account of the 174-step turn (`TAILSCODE_NEURAL_START=everything` shows the whole of it). `xctrace` cannot reach a device on Xcode 27.3, so the split came from those marks and from `sample` on an optimised simulator build.

| late frames a pass (longest wait) | before | after |
|---|---|---|
| XS, chat scrolled past an open Ironwit whose head animates | 18-20 (60-70 ms) | 0 (16.7 ms) |
| XS, the account's sheet over a running turn | 2-4 (42-50 ms) | 0-2 (17-42 ms) |
| iPad Pro, chat past an open Ironwit | 4-5 (37-39 ms) | 0, 2 on the second pass (8-25 ms) |
| iPad Pro, the account's sheet | 3 (29-32 ms) | 0-1 (8-17 ms) |
| either, jumps in a sheet opened at its end and read upward | | 0 |

What it was:

- The head waited for a drawable on the main thread. Its two layers kept two drawables each, and a frame asked for while the one before it had not been shown waited in `nextDrawable()` for the screen to give one back: 35 to 47 ms on the XS under a scroll, eleven times a pass, while the GPU spent 0.8 ms a frame. A layer now keeps three drawables and is drawn into only when the frame before it has been shown (`NeuralFramePacer`, released from the drawable's own presented handler; a frame asked for sooner is dropped and asked for again a frame later, so the picture a head settles on is never the dropped one). A head's frame is 0.5 ms of the main thread.
- A row that scrolled away gave its cell to another row, and the open Ironwit was made again every time it came back: 38 ms on the iPad, 60 on the XS. The store keeps the one open Ironwit on a shelf while its row is out of the window (`BrainOpenShelf`) and the row takes it back as it was, reading the model again only when the turn moved (`BrainOpenView.isStale`); it goes when the turn closes, the chat goes or memory is short. Coming back costs 5 to 10 ms.
- A drag of a running turn's account reported itself on every frame, and each report brought every part of the open Ironwit to the model (`browse(.scrolled)` ends in `refreshAll`). It is reported once, and only when it changes something (`NeuralBrainModel.scrollStopsFollowing`).
- The account was brought to the turn while a finger moved it: every streamed token and every second of a running turn keyed every item again and handed the list a new snapshot. The story now holds what arrives while it is dragged or coasting and takes it when it rests, as the chat does; the header and the line of the step in flight are outside the story and stay live.
- Every item set its words and measured them again each time it came on screen, and a work line made its marks, its attachments and, unfolded, forty row views. An item keeps its set words, its placement and its height while it is the same item at the same width (`BrainAccountMemo`, keyed by what the account already redraws an item for), a cell handed the item it shows is left alone (the result, the plan and the ask are one cell each and were 13, 4 and 1 ms every time), an unfolded work line draws in cells of its own pool and keeps its row views, and the item is found by its id in a dictionary. A work line went from 1.5 to 0.9 ms on the iPad and a note's measuring from 0.4 ms to nothing on its second showing.

Linux was measured where its frames are drawn by the renderer a desk uses: the release build on a hidden display of gamescope's headless backend (GTK's GL renderer on the RTX PRO 6000; the harness's Xvfb draws with cairo and prices a frame by a software raster a desk never pays), the wheel turned through XTEST at 14 and 30 notches a second over the step list, the account and the page, and `brain=meter=<seconds>` stamping every frame the window drew (the main thread's time from the start of a frame's cycle to the end of its paint). The turn is `brain=demo=largerun`, 174 steps and running, so its head animates; `brain=where` says where the open Ironwit's list and account are for the wheel to aim at. The machine was carrying other work throughout (load 11 to 40), so the pairs were run in one process, old behaviour and new in turn.

| a six-second wheel | before | after |
|---|---|---|
| main thread busy, step list at 14 notches a second | 39-43 % | 23-26 % |
| the same at 30 notches a second | 41-66 % | 27-29 % |
| main thread busy, the page with the Ironwit in it | 44-46 % | 21-26 % |
| main thread busy, the account | 37-41 % | 25-35 % |
| pictures of the head put together meanwhile | 228-336 | 26-68 |
| frames over 6.9 ms, step list, a real turn, quiet machine (of about 415) | 32 | 6 |
| the same at 30 notches a second (of about 355), and over 16 ms | 59, 4 | 11-33, 0 |
| longest layout in a list wheel, a real turn | 22-29 ms | 2-3 ms |
| account items made in one sweep down and back | 56-67 | 24 |

What it was:

- A scroll drew the head. The brain's clock runs at the display's rate while a list or the account eases to its place, and it stepped the head on every one of those frames; a page scrolled under an Ironwit asked for the head again ten times a second whether or not it had been out of view. Every picture of the head is put together on the main loop (`BrainStage.recompose`, about 5 ms), a fifth of the main thread's time in a scroll. The head now keeps its own tempo whatever the clock runs at, is not composed at all when settled, is asked for only when it comes into view, and holds its picture while its list, its account or its page is moving.
- A scroll moved the hover. The list asked which row was under the still pointer every 120 ms of a scroll and the account's items were entered and left as they slid past it; each became the hovered step, with its reading built, its node lit and its leader drawn. A hover that arrives while the content moves, or within 160 ms of its last movement, is kept back and believed when the scroll has rested (`NeuralScrollHover` in Core, on Linux and the Mac).
- Every notch of the wheel was reported to the model, and the report ended in everything a changed selection redraws: the readout, the head, and the row measured again, which lays the window out from its top. It is reported only when it changes something (`scrollStopsFollowing`).
- The account hid the items it did not place, and hiding or showing a child asks the window to be measured again; it let an item go at the edge of what it wanted and made it again a moment later. Every item that exists is placed, and items are kept a screen and a half past the wanted range. `Preferences.chatDensity` built the whole process environment as a dictionary on every call, 6 % of the main thread's busy time in an account scroll, and asks `getenv`.

What is left is the renderer's and the driver's. Sampled over a list wheel (`eu-stack` on the main thread every few milliseconds), 44 % of the main thread's busy time is the GL driver taking the frame (`ioctl` and the driver under `gsk_renderer_render`), 12 % is cairo replaying the recordings of the canvases in the damaged region into pixels, 8 % is the head's picture being put together and 3 % is the list recording its rows, so a canvas's own draw time counts only the recording of it. None of the first two is the app's to shorten: what it can do is damage less and record less, which the list of what it was above and the pictures below do. A sampler cannot attach to the app on this desk (`ptrace_scope` 1) unless the app allows it: the walk preloads a three-line library that calls `prctl(PR_SET_PTRACER, PR_SET_PTRACER_ANY)` and reads the main thread with `eu-stack -1 -q -m` and `eu-addr2line -f -C -p`. An earlier version of this page blamed part of the replay on the pane's aura, which was a guess and wrong: the aura (`AuraPainter`) is the ring round the prompt box in ultracode and nothing else, and it is not in an Ironwit's damage.

### The wheel over an Ironwit's list and story (2026-11-29)

Asked as "scrolling the middle section on desktop makes the whole chat scroll and it's really tedious to control". Four things did it on Linux, and one of them on the Mac:

- The list and the account heard the wheel through controllers that ask GTK for whole notches (`GTK_EVENT_CONTROLLER_SCROLL_DISCRETE`). Such a controller emits nothing for a fraction of a notch or for a touchpad's pixels and does not stop what it did not emit, so every event of a wheel with fine steps and of two fingers on a touchpad went on to the chat's scrolled window: the chat moved and the list under the pointer did not. They are heard as they are now (`tailscode_connect_scroll_stream`: the fractions, the pixels, the fingers touching and lifting and the speed they leave), a fraction of a notch moves that fraction, a touchpad's pixels move the content by exactly as much, and a lifted gesture glides to a stop.
- Every notch was decided on its own, so the notch that arrived at a list's end was the chat's: a list wheeled to its end sent the chat moving in the same turn of the wheel, and the chat carried the list out from under the pointer. One turn has one owner now (`ScrollTurn` in Core, held by the pane's `BrainHost`): a turn is a gesture from the fingers touching to their lifting, or the notches of a wheel that come within 0.4 s of each other (`ScrollHandoff.wheelTurnGap`), and its first event decides. Over a list or a story that can move that way the turn is the Ironwit's and ends at its edge with the chat still; anywhere else, or begun at the edge it moves past, it is the chat's and stays the chat's when a list slides under the pointer, so a chat being read is not caught by what it carries past. The chat's window hears every event on its way down (a capture-phase controller) and the open Ironwit hears it passing and coming back up, which is how the turn knows where an event went without any widget asking where the pointer is.
- The story was scrolled unseen. While the telling (In short) or a step's detail stands over the story, the wheel there moved the story underneath; and over the detail column of a wide Ironwit it moved the story beside it. Neither is the story's now (`BrainAccount.pointerIsOnStory`), and the chat takes them.
- A scrolled window of the toolkit's own inside the Ironwit (a step's detail) took a turn the chat owned as the chat carried it under the pointer. The Ironwit sees that such a window is under the pointer (`gtk_widget_pick` up to the nearest `GtkScrolledWindow` with room, on the capture pass) and moves the chat from there.

The Mac's nested scroll views already kept a gesture with whoever began it (`ScrollHandoff`), but a wheel with notches has no phases there either and every notch was routed alone, so the same list-to-its-end run moved the chat. `ScrollHandoff.route(_:in:at:)` takes a clock and keeps the first notch's owner for the notches that follow within the gap.

Checked with a real wheel (XTEST on the hidden gamescope display, the release build, `brain=demo=large` open, the page 200 points above its end; the list stands at 4800 at its end, the story at 2799, and a notch of the page is 83):

| the wheel | the list or the story | the chat |
|---|---|---|
| 100 notches down over the list in one turn, begun 10 notches above its end | runs to its end and stays | does not move |
| a rest, then 2 notches down from the list's end | stays | moves 166 |
| 8 notches down begun on the chat above the Ironwit, the list sliding under the pointer with room to move | does not move | moves 400, to its end |
| 300 notches down over the story in one turn | runs to its end | does not move |
| a rest, then 2 notches down from the story's end | stays | moves 167 |
| 3 notches down over the account while the telling stands over the story | does not move | moves 250 |

Two things about the rigs that cost an hour: the harness's Xvfb never hands GTK an XTEST wheel (buttons 4 and 5 arrive nowhere, on the build before this work as well), and on any X display the first notch after the pointer has moved onto another widget is lost, because XInput 2 reports a wheel as a position and the first report after a crossing is only where it starts. Neither is true of a Wayland desk. A check that needs the routing without a pointer plays the event through the same handlers (`BrainView.playScroll`, which the brain selftest's claims about a turn go through), and `brain=wheel=<list|account|page>[:<notches a second>[:<seconds>[:<span>]]]` turns a wheel from inside the app where nothing outside can send one.

### At 144 Hz

The first table's frame times were read on gamescope's Xwayland, where presenting through GLX costs 3 to 4 ms of every cycle whatever is drawn. A desk draws as a Wayland client, so the same release build was run as one (`gamescope --backend headless --expose-wayland -r 144`, `GDK_BACKEND=wayland`), which gives GTK a real frame clock of 6.94 ms, the wheel turned from inside with `brain=wheel` because that display takes no input from outside:

| six seconds at a 6.94 ms frame clock | a frame's cycle, mean | 99th percentile | frames over 6.9 ms |
|---|---|---|---|
| the step list, wheeled | 1.5 ms | 2.8-3.0 ms | 0 |
| the account, swept down and back | | 3.2-3.5 ms | |
| the page past an open Ironwit of a running turn | 1.7-2.5 ms | | 1-16 of 370-480 |
| the page past an open Ironwit of a settled turn | | | 0 |

So a list or a story holds 144 Hz with more than half of every frame to spare, and what is left over a frame is a running turn's own arrival (a step landing lays the row out) while the page moves.

Three more things were taken out of a scroll's frame after that, and they are worth what they measure and no more: the head keeps its nodes and its names as two pictures and puts a frame together from four copies instead of setting every word again (`BrainStage.refreshPictures`), the list keeps each row as a picture keyed by everything the row draws from and places it on whole device pixels (`BrainRowPictures`, 32 rows), and a running turn's card holds its clock while the page moves as an open Ironwit does. Sampled over the same wheel the main thread is busy for about 12 % fewer samples (752 to 647-664), the head's putting together 82 to 55-65 and the list's recording 44 to 20-23. In frame times there is nothing to see: a first pair read 42 frames over 7 ms against 1 and the pair run in the other order read 9 against 16, which is the machine's other work and not the change.
