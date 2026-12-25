# Store listing for 2.3: every agent has a face (2026-12-25)

2.2 went to App Review with the drawn cast. The sculpted one (`docs/sculpted-icons.md`) is the news of 2.3, and every picture that shows an icon has been taken again with it. The words, the name and the keywords of `docs/marketing-2.2.md` stand; so does its rule: no company's logo, letter, colour or nickname in anything a store shows.

**`store/shots` on master is the 2.3 set.** While 2.2 is with App Review nothing here is uploaded to it.

## 1. The set

One panel is new in every language and on every device: **"Every agent has a face."**, the icon picker open with the cast standing in front. The picker is open on Pennyroyal, a model that does not exist, so no company's name stands beside a character. It takes the seat of the model chooser or the carry panel, whichever the device had. The Colosseum, the raid, the Lock Screen and every list are retaken, because the icons in them changed. The header, search and universal art stand the same people on the amber line.

| Where | What |
|---|---|
| App Store: iPhone, iPhone Duo, iPad, Mac | `store/shots`, 18 store languages from 15 written ones |
| Store header, search and universal art | `marketing/appstore/creative` |
| Linux software shops | `marketing/desktop`, named by the metainfo |
| README | `marketing/social/cast.webp` |
| Site | branch `wt/tailscode-cast` of the Midgar monorepo (§3) |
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
2. Merge `wt/tailscode-cast` into the Midgar monorepo's master once 2.3 is in the store. The site deploys itself about ten minutes after any push there, and until then the page would show what nobody can download.
3. Post `marketing/announce-2.3/thread.md`.

## 4. What's New, drafted

Not in `docs/release-notes.json` yet: that file is written when the version is cut.

- Every agent has a face. The 64 characters are sculpted now, with fur, felt, glass and steel under a real light, on iPhone, iPad, Mac and Linux.
- They act out what the agent is doing: looking up while it thinks, bobbing while it works, waving when it needs you, smiling when it is done.
- They fight that way in the Colosseum and the raid too.
- Any of them can stand for any agent, model or server: Settings, Icons.
- The title on a running turn's card no longer runs into its clock.
