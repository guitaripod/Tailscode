# Store listing for 2.2: Tailscode's own name, own people, own places (2026-12-24)

App Review, 2026-12-23, on the live iPhone app: Guideline 4.1 (Copycats) and 5.6. The listing leads with other companies' products in its name and pictures. A compliant update has to be submitted by 2026-12-30 or the app leaves sale, and Apple says hiding or moving the same content does not count.

## 1. What had to go, and what stands in its place

| Was | Now |
|---|---|
| "Tailscode: Claude Code Remote" | "Tailscode: AI Terminal Remote", in all 18 languages on both trains (§2) |
| Subtitle "Codex, opencode, Hermes agents" | "Coding agents from anywhere", written for each language |
| Other products in keywords, promo text, first lines and captions | none; the agents it works with are named once, near the end of the description, with the line that says nobody named there made or endorses Tailscode |
| 64 marks traced from company logos | 64 characters drawn by `scripts/cast`: agents are workers, model makers are creatures, services are places. No shape, colour or nickname points at the company |
| Megatron | Ironwit, a pot-bellied iron stove whose fire is what he is thinking |
| Outer Rim, two suns, lit blades | Far Reach: signal lights over deep space, one sun and a day moon |
| Super 1 to 3, Crimson, Blue Flame | Flare, Blaze, Inferno, Redline, Bluefire: a fire as it gets hotter, with the red line of a boiler gauge at the most a model can do |
| Two raid bosses that stood too near other games' figures | the Kernel Panic, a furious cob of maize half popped, and Null, a headless porcelain giant under the sign for nothing |
| The party's six coloured balls with a button at the heart, on the Mac and Linux | the creature of each model's maker, the one every list shows |
| Header and search art with "Claude Code, from your phone." | the cast standing on the set's amber line, "AI coding agents, from your phone." |

What stays, and why: the icon (a prompt under northern lights, mine since 1.0), and other products' names in plain text where they do a job: the model picker, Usage, setup and the works-with section. A person has to be able to tell which of their own agents they are looking at. The name Tailscode stays too; it is the riskiest of what stays, for how close it is to Tailscale.

## 2. The words the store is searched by

Measured on 2026-12-24 with `tools/store/search_demand.py` and `search_probe.py` in the Midgar repository: the letters after which the store suggests a phrase (fewer means more searches), and who stands on its first page.

- **The old name brought nobody by its own words.** "Tailscode: Claude Code Remote" is on the first page of neither `claude code` nor `claude code remote` in the US; the pages belong to the companies' own apps. What it is found by there is its own name, and `tailscale` at 11.
- **"Coding Agent Remote" is taken.** Six other apps end in exactly those words, and `coding agent`, `ai coding` and `ai coding agent` are never suggested in Germany, France, the UK or Australia.
- **`terminal` is the word to stand on.** It is suggested after 3 letters in the US, the UK, Germany, France, Japan, Norway and Australia, 4 in Spain, Brazil, Poland, Sweden and Finland, 5 in Italy and Denmark, 1 as 터미널, 终端 and 終端機: in every country read, and sooner than `ai agent` in all but Italy, Denmark, Finland, Sweden, Japan and Korea. Two large apps lead its page, and behind them stand apps with 0 to 60 ratings in most countries.
- **`ai agent` is typed almost as early (3 to 5 letters, never in Spain and Poland) and cannot be won.** Its first page is the largest AI apps in every storefront. It is carried by the name's "AI" and the subtitle's "agents" together, which costs nothing.
- **`ai terminal` and `remote terminal` are open.** Suggested in the US after 6 and 9 letters (`remote terminal` in the UK too), with pages made almost only of apps with no ratings. Five or six apps already end in "AI Agent Terminal" and one is a "Remote AI Terminal"; nobody on any page read is an "AI Terminal Remote".
- **"Vibe coding" is out.** It was the first pick on 2026-12-24 and is typed, but in the US only after 9 letters and in France not at all, and I do not want the phrase on my app. It stands in no name, caption, keyword or page.

So the name is one name in every language, **Tailscode: AI Terminal Remote** (AIターミナルをリモートで in Japanese, AI 터미널 원격 제어 in Korean, AI 终端遥控器 and AI 終端機遙控器 in Chinese), and the subtitle carries the coding agents the way each language says them. Together they hold `terminal`, `ai terminal`, `remote terminal`, `ai agent`, `ai coding` and `coding agent`. Keywords repeat no word of the name or subtitle. They hold what people type (`ssh` and `vps` after 3 letters, `linux`, `tmux` and `bash` after 4, `shell`, `developer tools`, `programming`, `local llm`, `self hosted`, `mobile ide`) and none of what they never do (`homelab`, `cli`, `git` by itself, `gpu monitor`). en-GB is read in every EU storefront beside the local language and es-MX in the US beside English, so those two carry words the others leave out.

Other products' names would be searched more (`codex` after 3 letters, `opencode` after 2). They stay out: they are what the notice was about.

## 3. The set

The same ground, amber line and type as 2.0 (`docs/marketing-2026-10.md` is still the contract). iPhone and Duo:

| | Panel | Shows |
|---|---|---|
| 1 | Send a sentence. It does the work. | the prompt and Ironwit at work under it |
| 2 | Come back to finished work. | Home, "Nothing needs you · 5 finished today" |
| 3 | Every AI agent. One board. | the Colosseum, five at work and one asking |
| 4 | A real terminal on your machine. | the shell with its key row |
| 5 | Real work. Boss fight. | the raid |
| 6 | Every quota, on one screen | the tightest window |
| 7 | Steer it mid-run | a queued message |
| 8 | Set up in one line. No SSH setup. | the install line |
| 9 | AI coding agents, from your phone. | the Lock Screen |
| 10 | It asks. You tap Approve. | the approval card |

The iPad's dead "last hour" panel and the model chooser on the phone and the Mac made room for the raid, which nobody else on the store can show. `marketing/cast/*.png` are 20 of the cast in the poses their faces strike, carved by `scripts/cast/relief.py` the way the stage lights them; `scripts/market-compose-creative.py` stands them in the header and search art.

## 4. How it is shot

- `scripts/shots.sh`, `scripts/shots.sh --ipad`, `scripts/shots-duo.sh` and `scripts/shots-mac-panels.py`, per language. The Colosseum draws a clock of its own that no status bar override reaches, so its shots launch the app in the time zone where it is 9:41 (`SHOT_CLOCK=1`). The six creatures on the English Mac party panel are set in from the other languages' captures of the same window: the Mac's window server had stopped handing out pictures before that one could be taken again, so retake it with the next set.
- The Colosseum remembers the room it was left in: a raid is shot on a fresh install, or after every other shot of the Colosseum.
- `TAILSCODE_COLOSSEUM_AT` picks the moment of the demo war. 36 on the phone and the iPad is "5 working · 1 needs you" with everybody on their own ground, 12 on the iPad is all six at work, 31 and 8 are the same two on the Mac.
- On a loaded Mac the first frame of a chat can be caught before the head is drawn: look at every `01-live`, and retake with `TAILSCODE_SHOT_PATIENCE=2`.
- Every launch names its theme. iOS may start a freshly installed copy by itself, with none of the script's arguments, and that start dresses it as a newcomer's in Far Reach.
- The Lock Screen's card lands up to half a minute after the app asks for it, over iOS's question whether it may, so the script waits for the card, answers, starts over, and stops rather than keep a picture without one.
- `duoctl` saying a booted simulator "was not found" means CoreDeviceService has gone stale: restart it once no other device job runs.

## 5. What to tell App Review

For the review notes of 2.2, both trains:

> This update answers the Guideline 4.1 notice of 23 December. The app's name, subtitle, keywords, promotional text, screenshot captions and header art no longer use any other company's name, and every mark in the app that resembled another company's logo has been replaced with an original character I drew for Tailscode. The theme and the character that were named after films are gone as well. Tailscode is my own open-source client for command-line coding agents that people install on their own computers. The names of those agents and their models appear only as plain text where a person has to tell their own apart: beside a chat, in the model picker, in usage and in setup, as some screenshots show, and in one compatibility section of the description, which states that Tailscode is independent and not affiliated with or endorsed by any of them. To look around without a server, tap Try the demo on the first screen.

## 6. How it is judged

The rename gives up the searches the old name was found by (`claude code remote` was iPhone #20 and `claude code` Mac #13 in November, when first downloads doubled, `docs/marketing-2.0.md` §1). Ranks to beat: not on the first page for `terminal`, `ai terminal` or `remote terminal` in any storefront read on 2026-12-24. Weekly from release: iPhone and Mac search impressions, tap-through and first downloads against 11-18 to 11-27. Expect fewer impressions; what has to hold is first downloads a day (iPhone 2.3, Mac 3.3), because the people who are left are looking for this and not for another company's app.

## 7. What the name did, and the next one (2027-01-01)

"AI Terminal Remote" went live with iPhone 2.3 on 2026-12-29 at 10:55 UTC and renamed the Mac listing with it.

| Per day (App Store Connect Analytics) | 12-22 to 12-28 | 12-29 | 12-30 | 12-31 |
|---|---:|---:|---:|---:|
| Impressions, all devices | 6,481 | 5,797 | 1,286 | not out yet |
| First downloads | 7.9 | 10 | 2 | 0 |

My other apps together went from 25 to 50 first downloads between 12-30 and 12-31, so this is not the holiday and not a late report.

**Why.** The name won a phrase nobody types. On 2027-01-01 it is first on the Mac for `ai terminal` in the US, the UK, Germany, France and Japan, and the store suggests `ai terminal` in the US only once all 11 letters are typed, and never in the UK, Germany or France. §2 read 6 letters for it a week earlier. §2 also set `ai agent` aside from the iPhone's first page, where the largest AI apps stand; on the Mac, which brings 57 % of the downloads, that page is held by apps with 0 to 10 ratings in most countries.

**The next name** holds what people type in each country (letters until the store suggests it), in `store/metadata/*/app-info`:

| Where | Phrase | Letters | Name |
|---|---|---:|---|
| English | `ai agent` / `ai coding` / `ai coding agent` (US only) | 4 / 5 / 6 | Tailscode: AI Coding Agents, with "Remote AI agent terminal" under it |
| German, Italian, Nordic | `ai agent` | 4 | Tailscode: AI Agent Terminal |
| French | `agent ia` | 3 | Tailscode: Agent IA à distance |
| Spanish, Portuguese | `agente ia` | 5 | Tailscode: Agente IA remoto |
| Polish | `agent ai` | 3 | Tailscode: Zdalny agent AI |
| Japanese, Korean | `aiエージェント`, `ai 에이전트` | 3 | Tailscode: AIエージェント遠隔操作, Tailscode: AI 에이전트 터미널 |
| Chinese | `智能体`, `ai编程`; `ai agent` in Taiwan | 2, 3; 3 | Tailscode: AI编程智能体终端, Tailscode: AI Agent 終端機 |

On the Mac the US page for `ai coding agent` is led by apps with 0 to 4 ratings, and Tailscode already stands 5th to 11th for it in Australia, Germany, France, Japan, Korea and Brazil with the words only in its subtitle.

Other companies' names stay out, as §1 says. What they brought will not all come back; the iPhone's pages for `ai agent` stay closed, so the gain is on the Mac.

**Judge it** seven full days after it is live: first downloads a day against 7.9, Mac impressions against 1,068, and the first page for the phrases above. Below 4 downloads a day, change it again.
