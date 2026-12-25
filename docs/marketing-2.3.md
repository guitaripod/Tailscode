# Store listing for 2.3: every agent has a face (2026-12-25)

The cast of 2.2 was drawn. The sculpted one (`docs/sculpted-icons.md`) is the news of 2.3, and every picture that shows an icon has been taken again with it. The words, the name and the keywords of `docs/marketing-2.2.md` stand; so does its rule: no company's logo, letter, colour or nickname in anything a store shows.

**`store/shots` on master is the 2.3 set.** 2.2 never reached the App Store (§4).

## 1. The set

One panel is new in every language and on every device: **"Every agent has a face."**, the icon picker open with the cast standing in front. The picker is open on Pennyroyal, a model that does not exist, so no company's name stands beside a character. It takes the seat of the model chooser or the carry panel, whichever the device had. The Colosseum, the raid, the Lock Screen and every list are retaken, because the icons in them changed. The header, search and universal art stand the same people on the amber line.

| Where | What |
|---|---|
| App Store: iPhone, iPhone Duo, iPad, Mac | `store/shots`, 18 store languages from 15 written ones |
| Store header, search and universal art | `marketing/appstore/creative` |
| Linux software shops | `marketing/desktop`, named by the metainfo |
| README | `marketing/social/cast.webp` |
| Site | `web/midgarcorp` on the Midgar monorepo's master, since 2026-12-25 |
| Post | `marketing/announce-2.3`, with the film |

## 2. How it is shot

- `scripts/market-cast.py` renders the 64 portraits in `marketing/cast` and the family picture; `scripts/cast_stage.py` is the one place that says who stands where, for the panels, the art, the README and the film.
- The device scripts are the ones in `docs/marketing-2.2.md` §4. The picker is staged by a launch hook and dressed with `MarkLookStore.pose`, which reaches no server. `TAILSCODE_SHOT_OUT` moves the output of `shots.sh`.
- The iPhone Duo simulator now and then turns sideways in the middle of a run. Shoot the languages that failed again; nothing else is wrong.
- `scripts/landing-mac.py` with `TAILSCODE_SHOT_THEME=outerrim` takes the site's figures, `scripts/landing-linux/outer-rim.sh` the Linux ones and the software shops'. On a software renderer the Linux app sheds panes to stay smooth, so the scene opens its panes first and lifts the limit after them.
- The film: `facefilm` in the Linux app's drive verbs writes the frames, `scripts/cast-takes.py` cuts them, `scripts/cast-film.py <takes> <out.mp4> [1600x2000]` sets them.
- Check with `market-compose.py --check-fit`, `market-compose-duo.py --check-fit` and `market-validate.py`. A caption that covers a device or a crowd that covers a caption is only seen by looking: Japanese, German and French are the ones that break.

## 3. When 2.3 ships

1. Upload `store/shots` and the creative art with the release.
2. The site has shown the sculpted cast since 2026-12-25, before the store did: Marcus asked for it, and Linux had 2.3 already. The "New · Tailscode 2.3" line above its headline comes by itself once the store has 2.3.
3. Post `marketing/announce-2.3/thread.md`.

## 4. What's New

2.2 was sent to App Review and withdrawn on 2026-12-25, before anybody at Apple had opened it, so no iPhone, iPad or Mac ever had it from the store. Its version was renamed 2.3 and its notes carried over whole, with a line about the sculptures after the line about the cast. On Linux 2.2 was released, so 2.3 there tells only what is new since. The words are in `store/metadata/*/version/2.3` and `docs/release-notes.json`; what App Review is told is `docs/marketing-2.2.md` §5, unchanged.
