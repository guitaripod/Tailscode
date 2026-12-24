# Store listing for 2.2: Tailscode's own name, own people, own places (2026-12-24)

App Review, 2026-12-23, on the live iPhone app: Guideline 4.1 (Copycats) and 5.6. The listing leads with other companies' products in its name and pictures. A compliant update has to be submitted by 2026-12-30 or the app leaves sale, and Apple says hiding or moving the same content does not count.

## 1. What had to go, and what stands in its place

| Was | Now |
|---|---|
| "Tailscode: Claude Code Remote" | "Tailscode: Coding Agent Remote", in all 18 languages on both trains |
| Subtitle "Codex, opencode, Hermes agents" | "Steer AI agents from anywhere", translated |
| Other products in keywords, promo text, first lines and captions | none; the agents it works with are named once, near the end of the description, with the line that says nobody named there made or endorses Tailscode |
| 64 marks traced from company logos | 64 characters drawn by `scripts/cast`: agents are workers, model makers are creatures, services are places. No shape, colour or nickname points at the company |
| Megatron | Ironwit, a pot-bellied iron stove whose fire is what he is thinking |
| Outer Rim, two suns, lit blades | Far Reach: signal lights over deep space, one sun and a day moon |
| Super 1 to 3, Crimson, Blue Flame | Flare, Blaze, Inferno, Redline, Bluefire: a fire as it gets hotter, with the red line of a boiler gauge at the most a model can do |
| Two raid bosses that stood too near other games' figures | the Kernel Panic, a furious cob of maize half popped, and Null, a headless porcelain giant under the sign for nothing |
| Header and search art with "Claude Code, from your phone." | the cast standing on the set's amber line, "Your coding agents, from your phone." |

What stays, and why: the icon (a prompt under northern lights, mine since 1.0), and other products' names in plain text where they do a job: the model picker, Usage, setup and the works-with section. A person has to be able to tell which of their own agents they are looking at. The name Tailscode stays too; it is the riskiest of what stays, for how close it is to Tailscale.

## 2. The set

The same ground, amber line and type as 2.0 (`docs/marketing-2026-10.md` is still the contract). iPhone and Duo:

| | Panel | Shows |
|---|---|---|
| 1 | Send a sentence. It does the work. | the prompt and Ironwit at work under it |
| 2 | Come back to finished work. | Home, "Nothing needs you · 5 finished today" |
| 3 | Every agent. One board. | the Colosseum, five at work and one asking |
| 4 | A real terminal on your machine. | the shell with its key row |
| 5 | Real work. Boss fight. | the raid |
| 6 | Every quota, on one screen | the tightest window |
| 7 | Steer it mid-run | a queued message |
| 8 | Set up in one line. No SSH setup. | the install line |
| 9 | Your coding agents, from your phone. | the Lock Screen |
| 10 | It asks. You tap Approve. | the approval card |

The iPad's dead "last hour" panel and the model chooser on the phone and the Mac made room for the raid, which nobody else on the store can show. `marketing/cast/*.png` are 20 of the cast in the poses their faces strike, carved by `scripts/cast/relief.py` the way the stage lights them; `scripts/market-compose-creative.py` stands them in the header and search art.

## 3. How it is shot

- `scripts/shots.sh`, `scripts/shots.sh --ipad`, `scripts/shots-duo.sh` and `scripts/shots-mac-panels.py`, per language. The Colosseum draws a clock of its own that no status bar override reaches, so its shots launch the app in the time zone where it is 9:41 (`SHOT_CLOCK=1`).
- The Colosseum remembers the room it was left in: a raid is shot on a fresh install, or after every other shot of the Colosseum.
- `TAILSCODE_COLOSSEUM_AT` picks the moment of the demo war. 36 on the phone and the iPad is "5 working · 1 needs you" with everybody on their own ground, 12 on the iPad is all six at work, 31 and 8 are the same two on the Mac.
- On a loaded Mac the first frame of a chat can be caught before the head is drawn: look at every `01-live`, and retake with `TAILSCODE_SHOT_PATIENCE=2`.
- Every launch names its theme. iOS may start a freshly installed copy by itself, with none of the script's arguments, and that start dresses it as a newcomer's in Far Reach.
- The Lock Screen's card is drawn late on a loaded Mac, so the script looks for it before the picture and starts over without it.
- `duoctl` saying a booted simulator "was not found" means CoreDeviceService has gone stale: restart it once no other device job runs.

## 4. What to tell App Review

For the review notes of 2.2, both trains:

> This update answers the Guideline 4.1 notice of 23 December. The app's name, subtitle, keywords, promotional text, screenshots and header art no longer use any other company's name, and every mark in the app that resembled another company's logo has been replaced with an original character I drew for Tailscode. The theme and the character that were named after films are gone as well. Tailscode is my own open-source client for command-line coding agents that people install on their own computers. The names of those agents appear only as plain text where a person has to tell their own agents apart: in the model picker, in usage, in setup, and in one compatibility section of the description, which states that Tailscode is independent and not affiliated with or endorsed by any of them. To look around without a server, tap Try the demo on the first screen.

## 5. How it is judged

The rename gives up the searches the old name was found by (`claude code remote` was iPhone #20, and the name doubled first downloads in November, `docs/marketing-2.0.md` §1). Weekly from release: iPhone and Mac search impressions, tap-through and first downloads against 11-18 to 11-27. Expect fewer impressions; what has to hold is first downloads a day (iPhone 2.3, Mac 3.3), because the people who are left are looking for this and not for another company's app.
