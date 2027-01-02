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

The name chosen here lasted from 2026-12-29 to the next review: §7 says what it did and which name replaced it. The measurements below are an iPhone's only.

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

| Per day (App Store Connect Analytics) | 12-10 to 12-21 | 12-22 to 12-28 | 12-29 | 12-30 | 12-31 |
|---|---:|---:|---:|---:|---:|
| First downloads | 11.8 | 7.9 | 10 | 2 | 0 |
| of them on a Mac | 6.8 | 4.7 | 5 | 0 | 0 |
| Impressions | 7,586 | 6,481 | 5,797 | 1,286 | not out yet |
| of them on a Mac | 6,517 | 5,628 | 5,143 | 1,068 | not out yet |

My other apps together went from 25 to 50 first downloads between 12-30 and 12-31, so this is not the holiday and not a late report.

**Why.** The name won a phrase nobody types. It is first on the Mac for `ai terminal` in the US, the UK, Germany, France and Japan, and no Mac suggests `ai terminal` at all; an iPhone does in the US once all 11 letters are typed. §2 read iPhone suggestions only, and set `ai agent` aside because the largest AI apps hold its iPhone page. What the old listing lived on was other companies' names: a Mac in the US suggests `claude` after one letter and `codex` after two. They stay out, as §1 says, so part of the old volume is gone under any name.

**The Mac suggests from a list of its own.** Letters until the store suggests a phrase, and its place in the list then, on 2027-01-01 (`tools/store/search_demand.py --device mac` in the Midgar repository):

| Phrase | On a Mac | On an iPhone, US |
|---|---|---|
| `ai agent` | US 4/4, UK 3/7, Germany 3/6, France 4/3, Japan 4/2, Korea 2/8, China 3/2, Taiwan 2/6; 2 to 4 letters in the other 14 countries measured | 4/3 |
| `terminal` | US 3/2; 3 letters in every country measured but Finland, where it is not suggested | 3/6 |
| `ai coding` | US 4/10, nowhere else | 5/8 |
| `ai coding agent` | nowhere | 6/1 |
| `ai usage`, `agentic ai` | US 4/1 and 4/5 | 4/10 and 5/5 |
| `agente ia`, `agente ai`, `agent ai`, `ki agent`, `ai编程` | nowhere | |
| `agent ia`, `aiエージェント`, `ai 에이전트`, `智能体` | France 2/8, Japan 3/1, Korea 3/5, China 2/2 | |

**The name**, in `store/metadata/*/app-info`:

| Where | Name | Under it |
|---|---|---|
| United States | Tailscode: AI Coding Agents | Remote AI agent terminal |
| Everywhere else in Latin letters | Tailscode: AI Agent Terminal | each country's own words for a coding agent |
| Mexico and Australia, from 2.4.2 (§10) | Tailscode: Remote AI Assistant | |
| France | Tailscode: Terminal Agent IA | Vos agents IA de code, partout |
| Japan, Korea | Tailscode: AIエージェント用ターミナル, Tailscode: AI 에이전트 터미널 | |
| China, Taiwan | Tailscode: AI Agent 智能体终端, Tailscode: AI Agent 終端機 | |

- The US is the exception because its Mac pages for `ai coding`, `ai code` and `agentic ai` are held by weak apps, an iPhone there suggests `ai coding agent` first after six letters, and the US store also reads the Spanish, Portuguese and French listings, which say AI Agent Terminal.
- The phrase stays whole, and the brand may stand before it. Over 25 phrases on the US Mac, apps with fewer than 20 ratings are on the first page in 25 % of the cases when the name is the phrase, 14 % when it opens with it, 13 % when it comes later, 8 % when only its words are there, and 3 % when they are not. For `ai agent`: 6 of 20 with the phrase, none of 11 with the words apart.
- On an iPhone the page for `ai agent` stays closed, so the gain is expected on the Mac.

**How it goes out.** The name belongs to the app and not to a version: the first version approved puts it on both stores. Mac 2.4 was already waiting for review (sent 2026-12-30) and took the new names, subtitles and keywords without losing its place. iPhone 2.4.1 (build 382, tag `ios-2.4.1-382`) carries the same name: it is the live 2.4 with two crash fixes and nothing else from master.

**Judge it** seven full days after it is live (P6.162 and D98 in the Midgar repository): first downloads a day against 11.8 and 7.9, Mac impressions against 5,628 and 1,068, and the Mac's first page for `ai agent` and, in the US, `ai coding agent`. Below 4 downloads a day, change it again.

## 8. The agents' names, and where they can work (2027-01-02)

The description names Claude Code, Codex, opencode, Hermes, Gemini CLI, goose and Oh My Pi once each, in its last section, "Works with the agents you already run", in all 18 languages and on both trains. That section stays as it is, and the listing gets no more of them.

**App Store search does not read it.** First pages in the US on 2027-01-02, with the description of 2.4 live for two days:

| Searched for | iPhone | Mac | Where Tailscode has the words |
|---|---|---|---|
| `claude code`, `codex`, `opencode`, `oh my pi`, `hermes agent`, `goose ai agent`, `gemini cli`, `agent client protocol` | not there | not there | the description only |
| `delegate board` | not there | not there | the description only |
| `ai terminal remote` | 3rd | 1st | the name |
| `ai terminal` | not there | 1st | the name |
| `tailscode` | 1st | 1st | the name |

`delegate board` is the one that settles it: nobody else uses those words, the page fills up with college boards and boardrooms, and Tailscode is still not on it. Apple asks that a description not be filled with words for the search's sake.

**So the names are on the website**, which search engines do read. [midgarcorp.cc/tailscode/agents](https://midgarcorp.cc/tailscode/agents/) lists every agent, and Claude Code, Codex, OpenCode, Oh My Pi, Hermes and Antigravity have a page each, with the setup and the usual questions. All of it is one file in the Midgar repository, `web/midgarcorp/src/data/tailscode-agents.ts`; one more agent is one more entry. Both READMEs link there, and the two repositories carry the names in their descriptions and topics.

What those pages keep to:

- Every one says that the agent's makers have no part in Tailscode.
- "Runs Claude Code on your own computer" is a fact and fine. An agent's name in the name of the app or of a feature is not.
- What the makers' own apps do and Tailscode does not is said, with the day it was read.
- OpenCode is spelled as its makers spell it. The description does the same from 2.4.2 on. The app still says "opencode" on its own screens: change that with its next version.

**Judge it** on 2027-01-30 (P6.173 in the Midgar repository): page views that came from websites against 30 of 2,035 in the four weeks from 11-30 to 12-27, about 7 a week.

## 9. The eight languages the store did not have (2027-01-02)

Apple names what its search reads: the name, the subtitle, the keywords and the primary category, then downloads, ratings and reviews ([App Store search](https://developer.apple.com/app-store/search/)). The website of section 8 is none of these. Of what Apple names, one thing stood empty: eight listing languages.

**Three of them are read in the United States too.** I searched the US store for the exact subtitle two of my other apps carry in each language. Russian, Arabic and Vietnamese came first, second or third on both the Mac and the iPhone; Turkish, Indonesian, Thai and German were never found. So the US, which brings 45 of every 100 first downloads, had three names, subtitles and keyword fields with nothing in them.

**What the languages did before.** On 2026-11-02 thirteen of my other apps got the same six. Counted without Master of Flags, first downloads in those countries went from 45 to 84 a month, and everywhere else they stood still (550 and 564). Tailscode was left out then.

| Language | Name | Subtitle | Why these words |
|---|---|---|---|
| ru | Tailscode: Терминал ИИ-агентов | Программирование с ИИ удалённо | `терминал` comes first after 3 letters on a Mac, `ии агент` after 4 on an iPhone |
| ar-SA | Tailscode: وكيل ذكاء اصطناعي | تحكّم بوكلاء البرمجة عن بُعد | the phrase comes after 3 letters, and no name on its page carries it |
| vi | Tailscode: AI Code, Lập Trình | Terminal điều khiển AI agent | `lập trình` comes after 3 letters in Vietnam, and `ai code` is the second suggestion after 5 letters on a US Mac, where no name on the page carries it |
| tr | Tailscode: AI ile Kod Yazma | Yapay zeka ajanları, terminal | `kod yazma` is the first suggestion after 5 letters, and no name on its page carries it |
| id | Tailscode: Coding dengan AI | Kendalikan AI agent dari jauh | `coding` comes after 3 letters on a Mac |
| th | Tailscode: เขียนโค้ดด้วย AI | สั่งงาน AI agent จากทุกที่ | `เขียนโค้ด` has ten small apps on its page and no name with it |
| en-CA | as en-GB | as en-GB | a Mac in Canada suggests `ai agent` after 4 letters and `ai coding agent` never |
| fr-CA | as fr-FR | as fr-FR | Canada reads only its own two languages, never fr-FR |

`AI agent` and `terminal` are not repeated in every name, because the English (U.K.) name carries them in nearly all of these countries already.

**English keywords.** `developer` and `tools` are out, since the category says both, and `assistant` and `git` are in: `ai coding assistant` is suggested on a US Mac after 5 letters, and its page holds no app with twenty ratings. Mac 2.4 took them while it waited for review, and the iPhone gets them with 2.4.2.

**What carries them.** A language can only be added to a version that is still open. That is iPhone 2.4.2: the code of 2.4.1 with two fixes: a message cut off at its edge after turning the phone, with Metal Chat on, and the heat (the avatars printed by the GPU in one pass and everything on one 30 Hz beat, `docs/colosseum.md`). Its texts are in `store/metadata/ios/version/2.4.2`. `store/metadata/macos/version/2.4.2` holds the Mac's descriptions and keywords in all 26 languages for the next Mac version, whatever its number is; its What's New is 2.4's and has to be written again for that version. The app itself is not translated into the six, and their pages show the English pictures.

**Judge it** 28 days after 2.4.2 is live, against 3 to 30 December: 30 of 271 first downloads came from these countries (Russia and Ukraine 16, Thailand 4, the Arab countries, Vietnam and Canada 3 each, Türkiye and Cyprus 1, Indonesia none). On 2027-01-02 Tailscode was on the first page for none of these: Mac `ai code`, `ai coding`, `ai agent` and `ai coding assistant` in the US, `терминал` in Russia, `ai agent` in Canada, `kodlama` in Türkiye, `ai code` in Vietnam; iPhone `ии агент` in Russia, `وكيل ذكاء اصطناعي` in Saudi Arabia, `lập trình` in Vietnam, `kod yazma` in Türkiye, `เขียนโค้ด` in Thailand, `coding` in Indonesia.

## 10. Tailscode stands on its own, and `AI Assistant` joins its words (2027-01-02)

**The rule.** Tailscode is more than a remote for one agent, so no agent's name goes into its own. That holds even where the maker would agree: OpenCode's tells other projects to write "Linear for OpenCode" and gives permission for a product's name when asked ([brand page](https://opencode.ai/brand)). Anthropic and OpenAI do not allow theirs ([Agent SDK](https://code.claude.com/docs/en/agent-sdk/overview), [brand page](https://openai.com/brand/)). The names stay where they say what works together: the last section of the description, and the website (§8).

**What they brought**, as first downloads a day:

| The listing | iPhone | Mac | iPad |
|---|---:|---:|---:|
| No agent's name, 16 July to 3 September | 0.8 | 0.3 | 0.1 |
| Names in the subtitle, 5 to 15 September | 2.5 | 0.7 | 0.5 |
| The same, 17 September to 15 October | 4.3 | 0.8 | 0.7 |
| The same, 16 October to 13 November | 2.7 | 1.0 | 0.1 |
| Claude Code in the name, 15 November to 13 December | 2.9 | 4.5 | 0.7 |
| The same, 14 to 28 December | 3.9 | 5.5 | 0.8 |
| AI Terminal Remote, 29 to 31 December | 2.0 | 1.7 | 0.3 |

**What plain words have to offer instead**, in the US. Letters typed until the store suggests the phrase and its place then, and how many apps on its first page have fewer than 20 ratings:

| Phrase | Mac | Small apps | iPhone | Small apps | The name that carries it |
|---|---|---|---|---|---|
| `ai assistant` | 2/6 | 8 of 11 | 4/1 | none of 10 | Spanish (Mexico), from 2.4.2 |
| `terminal` | 3/2 | 9 of 12 | 3/7 | 2 of 12 | Portuguese (Brazil) |
| `coding` | 3/4 | 10 of 11 | 3/5 | none of 10 | English (US) |
| `agent` | 3/8 | 11 of 11 | 4/7 | 2 of 11 | Portuguese (Brazil) |
| `ai agent` | 4/4 | 9 of 12 | 4/3 | 2 of 11 | Portuguese (Brazil) |
| `ai coding` | 4/10 | 12 of 12 | 5/8 | 6 of 11 | English (US) |
| `ai coding agent` | never | 10 of 12 | 6/1 | 8 of 12 | English (US) |

`claude code` stands at 3/9 on a US Mac, level with `terminal`, `coding` and `agent`.

**`AI Assistant` was missing.** It is the only plain phrase that fits Tailscode and that a Mac offers after two letters: 2/5 in the UK, 2/4 in India, 2/7 in Australia, 2/10 in Canada, and 9 or 10 of the 12 apps on those pages are small. Macs in Mexico, Brazil, Spain, Italy, Denmark, Norway, Finland and Poland do not offer it. It also says what the coding words leave out: questions, errands on the computer, everything a chat does that is not code.

**It goes where a name only repeated another.** Mexico and Australia read English (UK) beside their own language ([Apple's table](https://developer.apple.com/help/app-store-connect/reference/app-information/app-store-localizations/)), so both had `AI Agent Terminal` twice. The US reads Spanish (Mexico) and Portuguese (Brazil), and the Brazilian name keeps `AI Agent Terminal` there.

| Language | Name | Under it |
|---|---|---|
| es-MX | Tailscode: Remote AI Assistant | Agentes de IA para programar |
| en-AU | Tailscode: Remote AI Assistant | Terminal for AI coding agents |

The US name stays `AI Coding Agents`: on an iPhone the page for `ai coding agent` is open, while ChatGPT, Claude and the like hold the one for `ai assistant`.

**Judge it** a week after 2.4.2 is live, together with §9 (P6.174): `ai assistant` on a Mac in the US, Mexico and Australia. If the US finds it through the Mexican listing, the German, Italian, Spanish, Polish and Nordic names, which repeat English (UK) as well, get a second phrase of their own. If it does not, the phrase can only work from the US name itself.
