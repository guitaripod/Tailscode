# The Raid

Asked for (2026-12-22): a game, the first of several, inside the portal that opens the Colosseum. The agents at work are an army, the more of them the larger it is, and it fights a feed of bosses that never ends. Fun to watch while a turn runs, 120 frames a second without a dropped one, as much of it on the GPU as there is, a score with a battle theme and a victory theme, spells and blows that sound good, a controller that works in it and in the whole app, on every platform. Watching it is enough at first.

Parity: `raid`, `raidSound`, `controller`.

## 1. What you are looking at

The pit of the Colosseum. The army stands at the near side, the boss at the far one, and the camera is behind the army on a tall screen and beside the fight on a wide one. Heroes lead and their soldiers are massed behind them, and the camera rises in steps as the army grows (`RaidSight.crowd`), so one agent stands close under the boss and forty helpers fill the floor before it. The bosses are a programmer's nightmares, each in the shape of something larger: they are ours, names, looks and all.

| Boss | Is | What it does to the fight |
|---|---|---|
| Regression | a stone troll that was broken once already | gets up again after it is killed, once |
| Memory Leak | a mound of slime with chips and gears in it | grows for as long as the fight lasts |
| Scope Creep | a scarecrow jester with too many pockets | puts the lights out and adds one more thing |
| Merge Conflict | an ogre with two heads, half blue, half orange | its halves fight each other for the turn |
| Zero-Day | a chrome war machine with a bomb for a heart | plants it: forty seconds |
| The Daemon | shadow and furnace, with wings | runs in the background, then does not |
| Lord Sudo | a dark sorcerer with a crown | Force Push, Permission Denied |
| Infinite Loop | the serpent that lies round the world | the same attack again, faster |
| Legacy | an ash king in rusted plate | does not die when it should |
| Kernel Panic | a giant of maize, half of it popped already | swells the more it is beaten |
| Deadline | a black dragon | comes closer |
| Null | a porcelain giant with no head, only the sign for nothing over its collar | points at somebody |
| The Rubber Duck | a rubber duck | listens |

### What is true

The Colosseum's rule holds: nothing that could be read as news is there for show. The boss is a game, the army is not.

| In the pit | Is |
|---|---|
| A hero | a running session, with the face (sculpted, `docs/sculpted-icons.md`), weapon and aura it has everywhere |
| A soldier | one of its sub-agents, or one a server counts for a session nobody here watches |
| The army's steady blows | words arriving, for as long as the session works |
| An ability, with its name | the real tool call, in the words the board uses |
| The boss's blow landing on a hero | a call that failed, or a turn that did; one blow when it is both |
| A hero in crystal | one that waits for an answer; it is answered from here as from the board |
| A hero's health | the share of the model's context still free; no boss ever changes it |
| A hero healed | a compaction |
| A hero dazed | a provider that is being tried again |
| A finisher | a turn that ended well |
| Spoils | what the army did while the boss stood: calls, files, commands, turns |
| The camp | nobody at work: the boss is sealed, and nothing is fought |

What a boss does to soldiers knocks them about and costs nobody anything. Damage is a number the game makes out of real work and is never shown beside a real count.

## 2. How a fight goes

`RaidBattle` is pure: readings of the wall and a clock in, what happens and when out. A boss's life is fitted to the army that meets it, so a fight lasts about two minutes with a few agents and never less than fifty seconds; more agents kill faster, not at once. Work fills the stagger gauge, a full one breaks the boss for some bars and doubles what lands. At two thirds and one third it changes phase. It telegraphs what it does with a named cast. A kill is a finisher, a fall, the fanfare and the spoils; the next one walks in while the last fades. Every blow and every step falls on the beat of whatever is playing.

What was reached is kept on the device: the boss and what is left of it, how many have fallen and how often the round of them has been gone through. A boss that is down when the army leaves stays down, and the next one is met. Nothing asks anybody to come back.

### Calling the army on

Watching is enough, and there is one thing to do. A tap or a click on the fight, the space bar, or R2 on a controller calls the army on (`RaidRally`): a wave runs through it from the front, and on the next beat everybody at work strikes together. A call on the beat takes an eighth of the boss's patience, one beside it a twentieth, so whoever keeps time breaks it sooner; then the army needs twelve beats. It says nothing about the work. VoiceOver's two-finger double tap does the same on the iPhone and iPad.

With the fight set to Still, or Reduce Motion on, nothing is struck, heard or flashed: heroes and soldiers stand where they are, their plates tell what they do, and a boss's life goes down for as long as anybody works, straight to the spoils.

## 3. How it is made

- **One engine.** The raid is another room of the Colosseum: the same desk, thread, passage, native controls and backends. Its painter writes the same `ColosseumFrame`. What the frame learnt for it is geometry: models with bones, their pictures, a depth buffer and four samples a pixel for the pass that draws them. The boss is drawn into a texture of its own and stood in the picture as one look, so everything in front of it stays the flat, cheap world the Colosseum already is.
- **Art.** `TailscodeCore/Sources/CRaidArt` holds every file the raid ships, embedded in the binary on the Mac and Linux (`#embed`), so no package there carries a folder that can be lost. Only app targets link it. The iPhone and iPad app does not: it fetches the same files as one pack when somebody first goes to the raid (`docs/app-size.md`). `TAILSCODE_RAID_ART=<folder>` reads the files from disk instead. How they are made: `docs/raid-art.md`.
- **Sound.** `RaidMixer` makes every sample on every platform: tracks and effects out of the same art, mixed on the audio thread without a lock or an allocation, and the beat it plays is the clock the fight is fitted to. Muted, it still keeps time.
- **Settings.** `ColosseumStyle.room` is which room the portal opens. The sound is `RaidSoundSetting`: a switch in the raid's corner, and that switch with a volume each for music and blows in the Colosseum's own options on every client.
- **Controller.** The app's own buttons work the raid as they work the rest (`docs/controller.md`): the ring goes over the plates, L1 and R1 go to the room before and the next, R2 calls the army on, R3 puts the view back. The scene itself takes only the right stick, which walks round the fight and stays where it is left, and is felt when the boss lands, roars, breaks or falls (`RaidHands`), the strongest of what is due and never the army's every blow. It has both for exactly as long as somebody looks into the raid (`ColosseumDesk.take`).
- **From one room to the other.** While the room that is left is still in sight only the corner can be pressed (`ColosseumWorld.controls`), so an answer never reaches an agent that is not seen where it was pressed. The board goes on under a lower light while the raid's art is read and sent over (`RaidPainter.prepare`, inside the board's own frames), and only then is it dark, for as long as the sky takes to be painted and no longer: about 0.15 s on an iPhone XS where it was 0.35 to 0.40, and it was seconds on a machine with no time for it. Whoever goes back before that never left, and what was made ready is let go of. A small window does not dim: it shows what it showed until its other room is there. The rooms go round, hunt, raid and board (`ColosseumRoom.next`).

## 4. Gates

| What | Must be |
|---|---|
| iPhone XS, flat out | under 4 ms of GPU a frame, six heroes, sixty soldiers, a boss in the thick of it |
| iPhone Air | 120 frames a second for a whole fight, none missed after the first second |
| Mac, M5 Pro | every refresh, full screen |
| Linux, 4K at 144 Hz; Steam Deck at 90 Hz | every refresh |
| Processor | under 1.2 ms a frame on the phone |
| Memory | under 60 MB more than the Colosseum |
| Flashes | never more than three a second over a fifth of the screen; none at all under Reduce Motion |

### Measured, 2026-12-23

- **iPhone XS**, six heroes and sixty soldiers, on a phone that stayed at a serious thermal state throughout, where the app itself draws at 30: every frame on time but one or two in the first seconds. Flat out a frame weighed 6.3 ms at full size and 4.0 to 5.0 in 1.25 million pixels; back to back at one heat the budget takes 28% off what the GPU reads. The 4 ms gate has not been seen on a cool phone.
- **Processor**, the same phone: 0.4 ms a frame and 0.9 for the slowest twentieth while its clock is up, 4 to 5 ms once the heat has brought it under 1 GHz, where a frame has 33.
- **Memory**, the same phone: 133 MB on the board, 170 at most in the raid, 133 again after it. An iPad mini, where everything is painted larger: 176 on the board and 197 in the raid, where it was 187 and 260.
- **Mac, M5 Pro**, the app on its own 120 Hz screen, full screen, twelve seconds at a time and the old raid and the new by turns: 120.0 frames a second and none late, on a Mac that was compiling all the while, in half a minute of it as well. A frame costs 0.43 ms on its thread where it cost 0.56, and 0.6 to 0.85 ms of GPU where it cost 1.15 to 1.2.
- **iPad mini**, A20 Pro, 2266 by 1488. Its screen shows 60 frames a second and no more, and it has every one of them, in the fight and on the way in and out. So 120 a second were drawn off it (`TAILSCODE_COLOSSEUM_HOLD=120`), twelve seconds at a time, by turns:

| | Ten helpers, before | now | Sixty helpers, before | now |
|---|---|---|---|---|
| Frames of 1440 not done when the next was due | 52 | 14 | 97 | 23 |
| Millions of instructions a frame | 3.01 | 2.33 | 4.03 | 3.10 |
| Milliseconds on its thread, half of them and 95 of 100 | 0.67, 1.15 | 0.46, 0.91 | 0.87, 1.38 | 0.57, 1.04 |
| Milliseconds of GPU, at the clock it chose | 4.8 | 3.7 | 5.1 | 4.0 |

  Flat out a frame is 0.7 to 1.1 ms of the 8.3 it has: what is late is late because the GPU runs as slowly as it thinks it may. It stayed cool, and the thread that draws took 5% of one core.
- **Linux**, 1250 by 722 at 60: none late, 1.2 ms on its thread.
- Not measured: iPhone Air, an iPad that shows 120, the Deck, and Linux on a 144 Hz screen.

What keeps it there, and is undone at a price:

- A GPU from before the A14 draws the fight in a budget of pixels and what is read of it at the screen's own (`ColosseumEngine.budget`, `RaidPainter.share`), and then also gets a boss's coat at half the size, a floor of 1024 and a sky as much coarser: nothing finer reaches the screen. `TAILSCODE_COLOSSEUM_BUDGET=<pixels>` sets another (DEBUG).
- A picture is let go of with the last row a GPU was sent (`RaidWardrobe`, `RaidDressing`), and read again from the shelf when the GPU loses it.
- There is one boss on the GPU, never two: the next is read once nothing is seen of the last (`RaidPainter.due`), in the seven seconds its fall is talked about, and the army waits in the dark should it not be there by then.
- What is painted once and looked at for long (`ColosseumTexture.isPainted`) is kept lossily in half the memory from the A15 and the M2 on. Nobody sees it: 57 to 61 dB in a raid and 52 on the board.
- The boss, its glow and its shadow are drawn, smoothed and laid down only where their skeleton says there can be any of them (`RaidBounds`, `RaidRoom`); `RaidBoundsTests` holds every boss to it in everything it does. A pass for a part of a texture has no tile outside it, not even to wipe.
- On a screen faster than 76 frames a second the faces, the boss's glow and its shadow take turns (`RaidRota`), so that no frame has all of them to draw.
- Everything a frame is worked out from is worked out without a list being made for it: `perf stat` of `colosseum-render --raid regression --dry --bench 16 --fps 120` says what a change to it costs, to the thousand instructions.
- One thread draws. macOS 27 also calls a `CAMetalDisplayLink`'s delegate from the main thread, whatever run loop it is on and in the middle of a frame; `ColosseumEngine` hands what is asked there to its own. Two drawing at once ended the app.
- A build whose C is not optimised says nothing of the processor: the pictures and the sound are decoded in C.
