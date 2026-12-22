"""The take each track is cut from: the tempo it was asked for, the second a bar of it is known to
begin, and in bars from there where the file opens, where the loop begins, how long that is and where
the music is at its largest. The prompts and seeds behind the names are in docs/raid-sound.md."""

TAKES = {
    "camp": dict(take="camp-b-07", bpm=78, downbeat=0.0, opening=0, loop=12, bars=20, key="A minor", fade=0.4, peaks=[12, 22]),
    "battle": dict(take="battle-a-04", bpm=164, downbeat=0.0, opening=0, loop=16, bars=48, key="E minor", fade=0.25, peaks=[16, 40]),
    "clash": dict(take="clash-c-02", bpm=164, downbeat=0.0, opening=0, loop=32, bars=40, key="D minor", fade=0.2, peaks=[14, 46, 56]),
    "dread": dict(take="dread-c-04", bpm=140, downbeat=0.073, opening=0, loop=8, bars=52, key="B minor", fade=0.3, peaks=[8, 28, 36, 52]),
    "chrome": dict(take="chrome-c-05", bpm=154, downbeat=0.0, opening=0, loop=12, bars=56, key="C minor", fade=0.2, peaks=[4, 28, 56]),
    "ascension": dict(take="ascension-a-01", bpm=174, downbeat=0.074, opening=0, loop=16, bars=48, key="E minor", fade=0.25),
    "victory": dict(take="victory-a-03", bpm=140, downbeat=0.405, opening=0, loop=4, bars=24, key="D major", fade=0.2, peaks=[0, 4, 16]),
}
