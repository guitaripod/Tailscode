# Store listing for the version after 2.3: a model wears what you give it (2026-12-26)

Three packs of avatars came after 2.3 was sent in (`docs/avatar-packs.md`). This set shows a little of every one of them beside the app's own cast, and says what they are for: **a person gives one model after another an avatar of its own, over weeks.** The words, the name and the keywords of `docs/marketing-2.2.md` stand, and so does its rule: no company's logo, letter, colour or nickname in anything a store shows.

**`store/shots` on master is this set.** 2.3 was in review when it was made and keeps the pictures it was sent with; nothing here goes up before the version that has the packs.

## 1. The set

- The demo world wears a mix (`MarkLooks.mixed`), so every list, chat, party, Colosseum and raid in the set has chess men, star metal, paper lanterns and the cast side by side. No panel is about one pack.
- The avatar panel says **"Give each model its own avatar."** with the Avatars page open on *Chosen by you* and some of every set standing in front. The line under it says the packs come with Pro, because the store wants that said of whatever costs money.
- On that page alone the models are ones nobody makes (`MarkLooks.mixedLocal`: Marigold, Bolt, Bramble), so no company's name stands beside a character under a headline about characters. Elsewhere the names of real models are plain text where a person tells their own apart, as App Review was told.
- The header, the search art, the universal picture and the README's photograph stand seventy-eight on the amber line: the sixty-four and fourteen out of the packs.

| Where | What |
|---|---|
| App Store: iPhone, iPhone Duo, iPad, Mac | `store/shots`, 18 store languages from 15 written ones |
| Store header, search and universal art | `marketing/appstore/creative` |
| Linux software shops | `marketing/desktop`: `linux-avatars` and `linux-arena` are named by the next release's metainfo, and `linux-cast` and `linux-colosseum` stay until then, because the metainfo of 2.3 reads them off master |
| README | `marketing/social/cast.webp`, and `cast-poster.jpg` for a wall |
| Posts | `tableaux/mix.json` and `mix-phones.json` (`docs/avatar-packs.md` §5) |
| Site | `web/midgarcorp` in the Midgar monorepo, a page of its own making; it takes what it needs from `marketing/cast` and `marketing/desktop` |

## 2. How it is shot

As in `docs/marketing-2.3.md` §2, with this besides:

- Nothing has to be staged for the mix, the demo wears it unasked. The avatar panel is `TAILSCODE_WEAR_PACK=local`, `--open icons:worn:local` on the Mac and `icon=staged:local` on Linux.
- The Colosseum is a fight on a clock, so waiting longer for a busy Mac shows a later second of it: take `fl-agents` and `fl-wall` with `TAILSCODE_SHOT_PATIENCE=1` whatever the rest is taken with, or somebody has fallen by then.
- A picture of a pack's avatar for a panel is `scripts/cast/sculpt/portrait.py` with `CAST_LEVEL` 5 for star metal and 3 for paper; it goes to `marketing/cast` and into `FAMILY` of `scripts/cast_stage.py`.
- The Mac scripts want a Python with PyObjC, Pillow and numpy; Homebrew's has none, so make a venv beside the build.
- The line under a headline has to hold on one row on the iPad: two rows push the headline of the whole set below its floor, in every panel of that language. `scripts/market-compose.py --check-fit` says so, before anything is shot.
- `store/shots/{iphone,ipad,mac}/<locale>` are the panels as composed, `en-GB` and `en-AU` copies of `en-US` and `es-MX` of `es-ES`; the Duo's are laid out by `scripts/market-compose-duo.py --stage`.
- One run of `scripts/shots-mac-panels.py` per language with every name in it, never a run per picture: each run opens a virtual display, and a hundred of them in an hour stopped that Mac's window server.
- Two extra Duo simulators at once, or a Mac already at its limit, hang `devicectl` for every session on it: one Duo lane, and `xcrun devicectl list devices` before each language.
