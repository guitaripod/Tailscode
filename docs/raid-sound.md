# The raid's sound

Asked for with the raid (`docs/raid.md`): a score with a great battle theme and a victory theme, and spells and blows that sound good. Everything below is made from scratch for it. What plays is mixed by one mixer on every platform out of the same files, and the beat it plays is the clock the fight is fitted to.

## The score

| Track | For | Tempo, key | Plays once | Goes round | Largest at bar |
|---|---|---|---|---|---|
| `camp` | nobody at work | 78 BPM, A minor | 12 bars, 36.9 s | 20 bars, 61.5 s | 12, 22 |
| `battle` | the main theme | 164 BPM, E minor | 16 bars, 23.4 s | 48 bars, 70.2 s | 16, 40 |
| `clash` | the second battle theme, symphonic metal | 164 BPM, D minor | 32 bars, 46.8 s | 40 bars, 58.5 s | 14, 46, 56 |
| `dread` | the demon, the sorcerer, the ash king | 140 BPM, B minor | 8 bars, 13.7 s | 52 bars, 89.1 s | 8, 28, 36, 52 |
| `chrome` | the machine and the slime | 154 BPM, C minor | 12 bars, 18.7 s | 56 bars, 87.3 s | 4, 28, 56 |
| `ascension` | a last phase, a final boss | 174 BPM, E minor | 16 bars, 22.1 s | 48 bars, 66.2 s | 12, 24, 36 |
| `victory` | the fanfare, then the spoils | 140 BPM, D major | 4 bars, 6.9 s | 24 bars, 41.1 s | 0, 4, 16 |

Bars count from 0 at the start of the file. The files open on the first beat of a bar. A track plays what comes before its loop once, then goes round for as long as it is wanted; `skipIntro` begins at the loop, which is always the start of a phrase. All seven are 48 kHz stereo Ogg Vorbis at quality 5, −16 LUFS over the loop, true peaks under −1 dB, 13 MB in all.

### How it was made

ACE-Step 1.5 XL SFT (MIT) in ComfyUI on the desk's own GPU: `acestep_v1.5_xl_sft_bf16`, text encoders `qwen_0.6b_ace15` and `qwen_4b_ace15`, `ace_1.5_vae`. Model sampling AuraFlow with shift 3, KSampler 50 steps, cfg 7, euler, simple; `TextEncodeAceStepAudio1.5` with audio codes on, cfg 2.0, temperature 0.85, top_p 0.9, top_k 0, min_p 0; a zeroed negative. No artist, composer, game or song is named in any prompt. 177 takes, in two rounds.

Nobody listened to 177 takes, so they were ranked by measurement:

1. Audiobox Aesthetics for production quality and enjoyment (the average over the take and its worst stretch), LAION's CLAP for how well it matches what was asked, and against "distorted, noisy" and "boring".
2. A beat tracker for how steady it is, then a fit of the drums' attacks to an even grid, to a millisecond.
3. How much of it is a voice (HT-Demucs), which only `dread` and `ascension` may have. In the other picks it is −57 dB or less for most of the piece; the exception is a cello in `camp`, which it takes for a voice and CLAP does not.
4. Every pair of bars it could go round between, by how alike the notes and the loudness are before and after both.
5. The spectrogram of every finalist, looked at.

| Track | Take | Tempo and key asked for | Sampler seed | Lyric model seed | Quality, enjoyment | Match | Next best |
|---|---|---|---|---|---|---|---|
| `camp` | camp-b-07 | 78 BPM, A minor | 770219735 | 635498893 | 8.16, 7.76 | 0.55 | camp-b-01 (8.09, 7.52, 0.63); camp-b-12 (7.96, 7.31, 0.58); camp-b-02 (7.81, 7.67, 0.60) |
| `battle` | battle-a-04 | 164 BPM, E minor | 1690781100 | 646233743 | 8.22, 7.78 | 0.57 | battle-a-16 (7.93, 7.72, 0.53); battle-b-07 (7.98, 7.75, 0.47); battle-b-08 (8.21, 7.29, 0.47) |
| `clash` | clash-c-02 | 164 BPM, D minor | 1599201533 | 689631493 | 7.89, 7.28 | 0.58 | clash-b-05 (7.80, 7.49, 0.53); clash-c-04 (7.91, 7.43, 0.53); clash-c-06 (7.71, 7.30, 0.59) |
| `dread` | dread-c-04 | 140 BPM, B minor | 158002083 | 885117080 | 7.82, 7.56 | 0.50 | dread-c-10 (8.00, 7.41, 0.42); dread-c-01 (7.99, 7.56, 0.36); dread-c-08 (7.72, 7.17, 0.42) |
| `chrome` | chrome-c-05 | 152 BPM, C minor | 544684634 | 372043017 | 8.25, 7.35 | 0.45 | chrome-c-07 (8.07, 7.27, 0.53); chrome-c-01 (7.91, 7.21, 0.53); chrome-b-03 (7.91, 7.01, 0.46) |
| `ascension` | ascension-a-01 | 174 BPM, E minor | 1842271757 | 839786655 | 7.86, 7.43 | 0.49 | ascension-b-07 (8.10, 7.47, 0.40); ascension-c-03 (7.90, 7.28, 0.32); ascension-c-08 (7.66, 7.05, 0.32) |
| `victory` | victory-a-03 | 140 BPM, D major | 632041107 | 1385822201 | 8.21, 7.53 | 0.53 | victory-b-03 (8.43, 7.66, 0.45); victory-a-09 (8.14, 7.72, 0.47); victory-b-07 (8.27, 7.11, 0.48) |

Quality and enjoyment are out of 10. `dread` was the hardest to come by: the first two prompts gave nothing steady, the third did. A higher number elsewhere lost to a voice, a loop that does not close or a beat that wanders.

**camp** (120 s)

> Peaceful fantasy inn music, nylon guitar and piano duet, warm cello countermelody, soft strings, brushed percussion barely there, lilting and homely, gentle nostalgia, a singable melody that returns, cozy, high fidelity acoustic recording, instrumental

```
[Intro - guitar]

[Main Theme - piano]

[Verse - cello]

[Main Theme - piano and guitar]

[Interlude - strings]

[Main Theme]

[Instrumental]
```

**battle** (120 s)

> Epic orchestral battle theme for a fantasy role-playing game, fast driving string ostinato, bold french horns and trumpets carrying a soaring heroic melody, violins answering in octaves, galloping snare drum, thundering taiko and timpani, rock drum kit and electric bass pushing underneath, urgent, determined, adventurous, catchy lead melody, cinematic, powerful punchy modern mix, instrumental

```
[Intro - fast strings and brass hits]

[Main Theme - heroic brass melody]

[Verse - violins]

[Build]

[Chorus - soaring full orchestra]

[Main Theme - heroic brass melody]

[Chorus - soaring full orchestra]

[Instrumental]
```

**clash** (120 s)

> Epic symphonic metal battle theme for a fantasy role-playing game, driving double-kick drums with a hard steady snare backbeat, heavy palm-muted rhythm guitars, soaring lead guitar melody doubled by violins and french horns, staccato orchestral strings, heroic, catchy, headbanging groove, cinematic, polished modern metal production, instrumental

```
[Intro - staccato strings and guitars]

[Main Theme - lead guitar and violins]

[Verse - palm-muted riff]

[Pre-Chorus - build]

[Chorus - soaring orchestra and guitars]

[Main Theme - lead guitar and violins]

[Chorus - soaring orchestra and guitars]

[Instrumental]
```

**dread** (120 s)

> Dark epic orchestral battle theme for a fantasy role-playing game, a duel with a demon king, driving taiko and rock drum kit, galloping low string ostinato, menacing mixed choir singing a powerful wordless melody, pipe organ, snarling trombones, a desperate violin line above, relentless steady rhythm, tragic, cinematic, punchy modern mix

```
[Intro - low strings and drums]

[Main Theme - choir and brass]
Ah, ah, oh, ah

[Verse - string ostinato]

[Build]

[Chorus - full choir and organ]
Oh, ah, oh, ah

[Main Theme - choir and brass]
Ah, ah, oh, ah

[Chorus - full choir and organ]
Oh, ah, oh, ah
```

**chrome** (120 s)

> Energetic electronic orchestral battle theme for a role-playing game fight with a giant machine, driving analog synth bass, punchy electronic and live drums, a bright synth lead playing a catchy heroic melody, sharp string stabs and brass hits, sparkling arpeggios, futuristic, determined, steady four-on-the-floor pulse, polished modern mix, instrumental

```
[Intro - synth arpeggio and drums]

[Main Theme - synth lead]

[Verse - staccato strings]

[Build]

[Chorus - synth lead and orchestra]

[Main Theme - synth lead]

[Chorus - synth lead and orchestra]

[Instrumental]
```

**ascension** (120 s)

> Final boss battle music, colossal full choir and orchestra with pipe organ, frantic strings, blazing brass fanfares, rock drums and electric bass, soaring apocalyptic melody, operatic wordless choir, tragic and glorious, overwhelming scale, relentless climax, cinematic, massive polished mix

```
[Intro - pipe organ]

[Choir - thunderous]
Ah, ah, ah

[Main Theme - brass and organ]

[Build - frantic strings]

[Climax - full choir and orchestra]
Oh, ah, oh

[Main Theme - brass and choir]

[Climax - full choir and orchestra]
```

**victory** (60 s)

> Triumphant victory fanfare for a fantasy role-playing game, bright trumpet fanfare with crisp snare drum, then a bouncy cheerful march, pizzicato strings, playful brass, glockenspiel, walking bass, light drum kit, celebratory, proud, catchy, sunny, clean bright mix, instrumental

```
[Intro - short trumpet fanfare]

[Main Theme - bouncy triumphant march]

[Verse - playful pizzicato strings]

[Main Theme - bouncy triumphant march]

[Instrumental]
```

### How it is cut

`scripts/raid-score.py`, from the takes named in `scripts/raid_score_takes.py` (`RAID_TAKES=<folder> python3 scripts/raid-score.py --masters <folder>`; numpy, scipy, soundfile, ffmpeg):

- The tempo is fitted to the attacks of the whole take, and then every beat is put where its own attacks are, drawn through its neighbours. Those are the numbers in `RaidScore+Beats.swift`: 48 kHz frames, one for each beat, written together with the files. A new master means new beats.
- The loop is a whole number of bars from one phrase's start to another's. The last fifth to two fifths of a second before its end is crossfaded, at equal power, with what leads into its beginning, so the frame after the last is the frame that always followed it. The seam moves by 2 ms at the most to line the waves up.
- The model's decoder hums at the same few frequencies in every take, whatever the key (1749, 2648, 2950, 3536, 4400, 5291, 5935, 6291, 8886, 12000, 12583 Hz). Each is turned down by as much as it stands out and no more.
- One loudness for all, peaks turned down around themselves, and 0.7 s past the loop's end so a decoder that reads ahead never meets the end of the file.

## The effects

82 cues, 147 takes, 1.6 MB. `scripts/raid-effects.py` makes every one of them (`python3 scripts/raid-effects.py [name…]`, with `RAID_PACKS=<folder of the unpacked packs>`), `scripts/raid_beasts.py` holds the thirteen kinds of boss and `scripts/raid_dsp.py` the tools: struck metal, bells and glass by their modes, plucked strings, choirs and throats, drops, sweeps, rooms. A blow is a real recording on top and a weight made for it underneath, and that weight has a knock in the middle that a phone's speaker can say.

- Takes lie end to end in one file in equal shares, and `RaidClip` cuts them apart. A cue never plays the same take twice running, and repeated ones wander a few percent in pitch.
- Levels are fixed by kind, measured over the loudest tenth of a second: a light hit −22 LUFS, a heavy one −17.5, a critical one −14.5, a boss's slam or roar −14, the stagger −12, the bomb −10.
- A cue with notes in it uses only C, G and D. Those three, or the three a semitone up or down, lie in every major and minor key, so the mixer shifts them by a semitone at most to whatever is playing (`RaidPiece.tuning`), and a heal or a perfect rally is always in tune.

Every recording is CC0, from packs whose OpenGameArt page says so. No credit is owed; thank you all the same.

| Pack | By | Page (each says CC0) | Recordings |
|---|---|---|---|
| 100 CC0 metal and wood SFX | rubberduck | https://opengameart.org/content/100-cc0-metal-and-wood-sfx | lock_open 1, metal_sheet 1 2 5, metal_slam 1, wood_breaking 1 2, wood_falling 1 2 4, wood_hit 1 2 3 4 5 6 7 8 9, wood_slam 1 3 |
| 100 CC0 SFX | rubberduck | https://opengameart.org/content/100-cc0-sfx | dishes 1 2 3 4, spring 5 7 |
| 100 CC0 SFX #2 | rubberduck | https://opengameart.org/content/100-cc0-sfx-2 | air 1 2, footstep 1 2, footstep_wet 1 2 3, metal_hit 1, thunder 1 |
| 25 CC0 bang / firework SFX | rubberduck | https://opengameart.org/content/25-cc0-bang-firework-sfx | bang 3 |
| 37 hits/punches | Independent.nu, sent in by qubodup | https://opengameart.org/content/37-hitspunches | hit 9 17 20 22 23 32 35 |
| 40 CC0 water / splash / slime SFX | rubberduck | https://opengameart.org/content/40-cc0-water-splash-slime-sfx | bubble 2, loop_bubbles 2, slime 3 4 6 7 9 10 12 13 15, splash 2 4 11 12 |
| 50 CC0 Sci-Fi SFX | rubberduck | https://opengameart.org/content/50-cc0-sci-fi-sfx | loop_machine 2 |
| 50 RPG sound effects | Kenney | https://opengameart.org/content/50-rpg-sound-effects | cloth 1 2 3 4, creak 1 2 3, footstep 1 4 5 6 7 9, metalClick, metalLatch |
| 75 CC0 breaking / falling / hit sfx | rubberduck | https://opengameart.org/content/75-cc0-breaking-falling-hit-sfx | glass_breaking 1 2 3 4 5 6, glass_falling 2 3 4, glass_hit 1 2, hit 3 7 8 10 12, metal_falling 1 2 3 4 5, metal_hit 1 2 3 4 5 6, rock_breaking 1 2 3, rock_falling 1 3 4 5 6 7 8 9, wood_breaking 1 3 |
| 80 CC0 creature SFX | rubberduck | https://opengameart.org/content/80-cc0-creature-sfx | bug 1, burble 1 2, scream 1 2 |
| 80 CC0 RPG SFX | rubberduck | https://opengameart.org/content/80-cc0-rpg-sfx | blade 1 2 3, creature_roar 2 3, metal 1 2, spell_fire 1 2 3 4 6, stones 1 2 3 |
| Ghost | Ogrebane | https://opengameart.org/content/ghost | ghost |
| Interface Sounds | Kenney | https://opengameart.org/content/interface-sounds | click 3 4, pluck 1 2, tick 2 |
| Monster Sound Pack, Volume 1 | Ogrebane | https://opengameart.org/content/monster-sound-pack-volume-1 | monster 11 |
| RPG Sound Pack | artisticdude | https://opengameart.org/content/rpg-sound-pack | chainmail 1 2, giant 2 5, mnstr 14 5 9, ogre 3 4, shade 12 13 6 7 8 9 |
| Sci-Fi Sounds | Kenney | https://opengameart.org/content/sci-fi-sounds | explosionCrunch 0 1 2 3 4, forceField 2, lowFrequency_explosion 1 |
| Swishes Sound Pack | artisticdude | https://opengameart.org/content/swishes-sound-pack | swish 1 10 12 2 3 5 6 7 9 |

## The mixer

- `CRaidMix` is the audio thread's half, in C: 48 voices to the sample, four decks for the score, the wall in front of it (`muffle`), the step back (`duck`), a limiter with a ceiling of −1 dB. It never locks and never allocates; orders reach it through a queue.
- `RaidMixer` is the game's half. A voice too many takes the place of the quietest one. The score is decoded on a thread of its own into a ring 1.4 s ahead, and the opening of every track is held decoded, so one asked for now starts now.
- `RaidClock` says what is *heard* at a moment of the frames' own clock (`CACurrentMediaTime`, `CLOCK_MONOTONIC`): the sink's delay and the limiter's are in it. It never goes back, and it goes on when the sound is off, when there is no device and when another app's music has the floor.
- `RaidPiece.peaks` are the bars where a track is at its largest, for a finisher or a phase that can wait for one.
- The two volumes start at 0.7 for the music and 0.9 for the effects (`RaidSoundSetting.standard`). Over the scripted fight that puts a light hit level with the score, a heavy one 4 dB over it, a critical one 7, a slam 10 and the stagger 17, and the whole at −18 LUFS.
- `CVorbis` is stb_vorbis 1.25 (public domain or MIT), unchanged, behind a small door.
- `CRaidArt` holds the files (`#embed`). `python3 scripts/embed-art.py` lists them again after one is added; `--check` says whether that was forgotten. Then `python3 scripts/raid-pack.py --upload` publishes them for the iPhone and the iPad (`docs/app-size.md`). Core never links it: a client registers the lookup, and `TAILSCODE_RAID_ART=<folder>` reads the files from disk instead.

The sinks: `RaidSpeaker` in TailscodeMetal is an `AVAudioEngine` with a source node. On an iPhone it is an ambient session that mixes with others: the ring switch silences it, and while another app plays the score is quiet and the effects go on. `RaidSpeaker` in the Linux app is a thread that keeps PulseAudio 30 ms ahead and asks it for its delay. Neither runs when the raid is closed, when everything is off, or while anything in the app has a microphone open (`OpenMicrophone`, which every capture holds for as long as it listens).

## Trying it

```
swift run --package-path TailscodeCore raid-sound fight.wav
swift run --package-path TailscodeCore raid-sound --write-script fight.jsonl
swift run --package-path TailscodeCore raid-sound fight.wav --script fight.jsonl
swift run --package-path TailscodeCore raid-sound --list
swift test --package-path TailscodeCore --filter Raid
```

On Linux the app's own speaker is checked by `TAILSCODE_SELFTEST_ONLY=raidsound tailscode --selftest`. It opens no stream unless `TAILSCODE_SELFTEST_AUDIO` is set, and then it is run with `PULSE_SINK` and `PULSE_SOURCE` naming a null sink and its monitor, so what it plays is heard by the check and by nobody else.

A script is one call a line with the second it is made at. `RaidMixer.listen` hands over every call a real fight makes in that form, so a film can carry the sound the app made.
