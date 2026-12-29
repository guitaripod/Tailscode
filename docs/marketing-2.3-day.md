# Store listing for the second 2.3: a day with the app (2026-12-27)

The set of 2.3 led with the avatars. A person who looks for this app has an agent at work on a computer in another room, and wants to know what they can do about it from here. So every panel now says one thing the app does for them and shows it on the app's own screen, and an avatar is seen only where the app itself puts one. The name, the subtitle and the keywords stand, and so does the rule of `docs/marketing-2.2.md`: no other company's name, logo, letter or colour in anything a store shows.

**`store/shots`, `marketing/appstore/creative` and `store/previews` on master are this set.** App Review refused the first 2.3 (build 364) on 2026-12-28, so master went back as 2.3 and this set went with it.

**The description and the promotional text are new too**, in all eighteen languages: `store/metadata/ios/version/2.3` and `store/metadata/macos/version/2.3`. They go through the same day in the order of the panels, with the panels' headlines as their headings, and the avatars are one line of forty. The description also names the monthly plan ($7.99, D85), which is sold from this version on: `com.guitaripod.tailscode.pro.monthly` goes to review beside it, and `whatsNew` says it.

## 1. The idea

It is the picture of midgarcorp.cc/tailscode: a lake with one lit window on the far side. The cabin is the computer, the water is the distance, and the device is on this side. All ten panels look across from the same spot at an hour of their own, so a person who swipes sees one day go by.

| | iPhone | iPhone Duo | iPad | Mac | Hour |
|---|---|---|---|---|---|
| 1 | Your coding agents, from your phone. | on both screens. | from your iPad. | in one window. | 22:47 |
| 2 | It asks. You tap Approve. (the Lock Screen) | It asks. You decide. | the same | the same | 23:32 |
| 3 | Come back to finished work. | Ask tonight. Read it at breakfast. | the same | the same | 6:58 |
| 4 | Read every change before it lands. | the same | the same | the same | 8:20 |
| 5 | Say it. Or show it. | the same | the same | Ask from any app. | 12:52 |
| 6 | A real terminal, when you want one. | Fold it halfway. It is a laptop. | A real terminal | A real terminal | 15:10, rain |
| 7 | Any model. Even on your GPU. | the same | the same | the same | 18:35 |
| 8 | Know the limit before you hit it. | the same | the same | the same | 20:10 |
| 9 | Every machine on one board. | the same | the same | in one list. | 20:40 |
| 10 | Set up in one line. Nothing in between. | the same | Set up in one line. | the same | 23:20 |

The first three carry the pitch, because search shows no more than that: what it is, what it saves you from, what you wake up to. The rest are in the order people asked for them.

- **One thing is lifted out of every screen**, because a phone in a search result is as wide as a thumb: the question, the approval, the lines that changed, the limit. What was lifted is out of focus on the device under it, so nothing is there twice.
- **Themes.** Far Reach and Cloud Nine, the two that are places as well as colours: Far Reach by night and by day, Cloud Nine for the evening panels.
- **Type.** Geologica, left aligned, sentence case. The headline has one size for a whole device in a language, so the longest headline of the ten sets it: make that one shorter before making anything smaller.
- **Read at a fifth of its size.** The store shows a panel small, so every row of words has 4.5 to 1 against the worst twentieth of the sky behind it, in every language. The small line is nearly the headline's ink. The skies in between, noon, gold and the aurora, get the landing page's veil behind the words (`words.veil` in `panels.json`): without it the noon line had 3.4.
- **Eighteen languages from fifteen written ones.** The app's own words are the language's, and so are the filmed chats (`marketing/store/talk`). The demo world behind them stays English.
- **What is claimed is what the code does.** Git screens only read. A schedule is kept by the computer and runs with every app closed. "No relay, no sign-in, no tracking" is `store/privacy-label.md`; "no account" would be false, Tailscale has one.

The App Preview is the same day in 30 seconds of plain footage, in every language, on the iPhone (`marketing/store/preview.json`) and on the Mac (`marketing/store/preview-mac.json`), which has 87 of every 100 impressions and never had one. The Mac's shows what a phone cannot: three agents side by side, a question asked from over another app, a shell under the chat. The header and the search picture of iOS 27 are the lake with the phone and one card.

The search result moves. It begins as the still picture, somebody taps Approve, the light goes out, and morning comes with the work done; the rest of the day passes behind the screens of panels 4, 5, 7 and 8 until it is night and the next question is there. It takes 18 seconds, has no cut in it and ends where it begins (`marketing/store/moving.json`).

The header moves too, for the person who has already opened the page. It stays in one night and shows the one exchange the app is about: the answer has been read, the phone goes to sleep, the next question lights it up, a light crosses the lake to the cabin, the window burns brighter while the work is done, and the light comes back with the new answer. That takes 12.6 seconds and begins again without a seam.

## 2. How it is made

Everything is in `scripts/store` and `marketing/store`; each script says at its top what it takes.

1. **Screens.** `shoot.py` for iPhone, iPad and iPhone Duo, `shoot-mac.py` for the Mac. `scenes.json` names every screen with its theme and hour, and `FilmScenes` in the app plays the scene and stops where the picture is wanted. The Lock Screen is the system's own, put on the lake by `lockstill.py`.
2. **The lake.** `lake.py` draws it from the world of the landing page, `web/midgarcorp` in the Midgar monorepo, at the panel's own hour and size. That world is built in `scripts/store/world`.
3. **Panels.** `compose.py` frames the screen with `frames`, lifts the card and sets the words. `panels.json` holds where everything stands, `captions/<language>.json` what it says. It names a caption that touches the device or takes more rows than it may. `legible.py` then measures every row of words against the sky behind it and names those under 4.5 to 1.
4. **The search result and the header.** `moving.py` winds the same lake by hand, once for each film, and sets every language over it.
5. **Preview.** `film.py` plays every scene slowed and lets `~/Dev/preview-kit` cut it to life speed. A take that misses a frame is taken again, slower. Two runs can share the languages when each has a simulator of its own (`--simulator NAME`): twelve minutes a language, two at a time, on a Mac that builds nothing in the meantime. The Mac films itself: `film-mac.py` plays the same kind of scenes on a virtual display that nobody sees and the app records its own windows (`TailscodeMac/LiveFilm.swift`), which asks for no permission and needs nobody at the Mac.
6. **Staging.** `stage.py --made DIR --films DIR --preview ios DIR --preview macos DIR` fills `store/shots`, `marketing/appstore/creative` and `store/previews` and checks all three. `midgar shots tailscode` uploads the panels, `~/Dev/preview-kit/upload.sh` the preview, every language its own, and `scripts/asc-creative.py <version>` the header and the search result: the films with their first frames as the posters, or the still pictures with `--pictures`.

What it cost to find out:

- A panel is a JPEG at quality 92, and so is the search picture. The eighteen sets weigh a quarter of what they did as PNG, and no difference is to be seen at any size. The header has to be a PNG, Apple takes nothing else.
- Words that fade from white to dark are the colour of the sky half way, and gone. The day is swept across them instead, so there is ink on both sides of its edge.
- The preview kit takes a rest of 70 to 250 ms for a stall. Where two scenes meet, both have to rest longer than that.
- A filmed scene wants an optimized debug build and a slow pace. In a plain one the simulator stalls long enough to be seen in the cut.
- The nightly TestFlight run (midnight, six, noon, six) loads the Mac for forty minutes, and no take of the iPhone passes in that time. `film.py` waits while the Mac's load is over five for each core; stopped and started again it goes on from the last whole take.
- One run of `film-mac.py` with every language in it, for the same reason as `shoot-mac.py` below.
- The Mac films itself a frame at a time. Its clock goes on only when the frame before is written (`FilmClock`, `LiveFilm`), so its takes have no holes on a Mac that builds four other apps; slowed and left to run, none passed at a load of forty. Everything the picture counts by has to be on that clock: the answers of the scripted machines, which the scene says itself, and the time of day (`film-wall.c`), or "Working 8 s" is 55 s two seconds later. What AppKit steps itself, its scrolls and its fading panels, stays on the system's. The app draws once for each frame of the film (`FilmBeat`), not at every refresh of the display: the chat list drew all its faces each time, and a scene took 207 seconds where it takes 29 now.
- The screen recorder hands over no picture while nothing on the display moves, only word that it is idle. After four such words the picture before is the frame.
- A window that nobody works in loses its default button, and Send comes out grey in about half of the dark scenes. Naming the window's `defaultButtonCell` again turns it blue (`LiveShot.redraw`), and `film-mac.py` still looks at the button's colour in every scene that says `"sends": true` and takes it again if it is grey.
- The iPhone's app is slowed together with its time of day, so the marks it writes are in slowed time too. `recorded()` in `film.py` turns them back into the seconds of the recording; without that the cut ends before the agent asks its question.
- On a Mac that never gets calm, `film.py --busy` waits for nothing and accepts a take that is whole at the film's own 30 frames a second. Look at the first nine seconds of every language afterwards: that is the scene with the most to draw.
- The Mac's own model is muted while it is filmed. It tidies one answer at a time and rests in between, on the system's clock, so of three answers only the first came in time.
- A film has to name its colours (`setparams` in `moving.py`). Left to guess, a player opens it paler than the picture that stood there before it.
- App Store Connect takes a film for a trial on any day, with no version open: upload it to the asset library, wait the ten minutes until it says ready, delete it.
- One run of `shoot-mac.py` with every language in it, never a run per picture: each run opens a virtual display, and a hundred of them in an hour stopped that Mac's window server.
- One Duo simulator at a time. Two of them hang `devicectl` for every session on that Mac.
- Look at every panel in every language. What was wrong in the end was never the layout: a word the app itself had wrong, a row that ended on "a", a card that let the line under it show.

## 3. How it is judged

28 days to 2026-12-24, before any of it, from Apple's engagement and download reports with every day counted once: 202,751 impressions, 2,094 page views, 283 first downloads, 4 sales.

| | iPhone | iPad | Mac |
|---|---|---|---|
| Impressions | 21,499 | 5,334 | 175,786 |
| Page views in 100 impressions | 3.7 | 2.2 | 0.67 |
| First downloads in 100 page views | 12 | 19 | 14 |
| **First downloads in 1,000 impressions** | **4.5** | **4.3** | **0.93** |
| First downloads a day | 3.4 | 0.8 | 5.9 |

The row in bold is what pictures can change, since they have no part in how often the app is shown. **It has to double:** 9 on the iPhone and the iPad and 1.9 on the Mac, which at these impressions is twenty first downloads a day where there were ten.

Read it 28 days after the version with this set is live, and not before: a week of this traffic says nothing. If the page views rise and the downloads do not, the first three panels promise something the rest do not show. If neither moves, the header, the search picture and the icon are what a person sees first, and they are next.

## 4. The next set

The first version after 2.3 has Blender models in the chat, and **panel 8 becomes theirs**: "Made in Blender. Live in the chat.", at 20:10 under the same evening sky, on all four devices. The limits step aside for it. The landing page made the same change on 2026-12-29: its evening film is the robot of `marketing/film-robot`, drawn by the app's own Metal renderer, and the limits moved to its shelf.

- The screen on the iPhone, the iPad and the Duo is the scene `robot` of `FilmScenes`, stopped at the answer with the finished robot. The robot is what is lifted out of it. The Mac's own `FilmScenes` has no such scene yet and needs one.
- The small line says that the agent makes it on your computer and the app draws it in native Metal.
- Not before 2.3 is through. While it waits, master has to be able to go back to App Review as 2.3 with the set that is on it, and 2.3 has no models in the chat.
