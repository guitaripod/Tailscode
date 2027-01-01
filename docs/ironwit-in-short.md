# Ironwit in short

Asked for (2026-11-28): "can we improve ironwit by having it look like a clean ui of what the bot is doing by summarizing it with a local LLM on each platform. this would be the your model optional thing stuff", with a look ahead: 3D models that run in that window, that a person names, "like a pet too, but that's the future". Same order as the other design docs: **look** (§1), **think** (§2), **design** (§3–§5), mocks in `docs/ironwit-gist-mocks/`, then **implement** (§6). Capability `ironwitInShort`.

## 1. What an open Ironwit showed

Looked at on Linux (the screenshot the ask came with: a running turn of 354 steps, and the harness's demo turns settled and live), on the Mac (`--shot` of the demo) and on the phone (simulator).

- The right side of an open Ironwit is the account: the agent's own notes in order with the work between them folded to lines. On a long turn that is 46 quotes, each restating the last, and the one line that says what is happening is `NOW Ran a command`.
- Nothing on the surface says what the turn is *for*, how far along it is, or where in 354 steps a thing happened. The head shows the shape of the work and the list shows every step; neither is a summary.
- The rules already say everything rules can: "Ran 267 commands, read 37 files, edited 4" is true and tells a person nothing they wanted to know.
- On the phone the open Ironwit is five step rows and "170 more steps": the newest five tool calls.

## 2. What a model adds, and what it must never be trusted with

A model on the person's own machine reads the 46 notes in two seconds and writes what a person would: a title, a sentence, five stages. Measured on the real turn of 373 steps (Pennyroyal, Qwen 27B on SGLang): 5,100 prompt tokens, 1.6 to 2.4 s, and a telling that reads right. A 4B model answers too, worse: it names the agent, writes twelve stages and ends the last one at the wrong step. So:

1. **The model writes words and nothing else.** Every number a surface shows beside them is counted from the turn's own steps.
2. **Its answer is checked, not trusted.** A stage ends where an item of the account ends; stages rise and reach the last step; more than its length allows (§6g) fold into their heavier neighbours; a sentence that names the agent loses the name; anything unreadable is no answer.
3. **No answer is today's Ironwit.** Off, no model, a model that is asleep, a turn under ten steps, a failed request: the account is exactly as it was. Nothing depends on a model being there.
4. **It is the person's model on the person's network or it is not asked.** The same vetting plain words uses (`PlainModel.endpoint`), and never a model its server would have to load: whether it is in memory is read from the server first.
5. **It gets the account, not the transcript.** The notes and each run of work as its one line, secrets taken out; never reasoning, tool output or pictures. 373 steps are 19 KB.
6. **Words wear a mark.** `✦` and the theme's special ink mean a model the person runs wrote this, with who and where beside it.
7. **A turn nobody spoke in is told in parts.** opencode answers once at the end and writes no note between its calls, so there are no stages of the agent's own to find and a stage ending the model wrote would fold into the next; asked to find stages, it told a turn of two hundred steps in one. Such a turn is asked for fixed parts instead, cut at the runs its account has or evenly where it has none, and the model only names them, which is how the device's own model has always been asked. A turn the agent did speak in is still told in its own stages.

## 3. The design

**In short** is a cover page for a turn (mocks: `ironwit-gist-mocks/desktop.webp`, `phone.webp`; as built: `built-linux.webp`, `built-mac.webp`, `built-ios.webp`, `built-ios-stage.webp`).

- **Title**, small caps in the model's ink: what the whole turn is for.
- **Sentence**, the largest type a transcript sets (`TypeRole.lead`): what is happening at the end of what was read, or what a finished turn came to.
- **The step in flight** on one line under it while the turn runs: the rules' own `NOW` line, which is real time; the sentence is the gist and may be twenty seconds old.
- **The rail**: a stretch a stage, as long as its share of the steps, with a tick where an error was fixed and a taller one where it stayed.
- **A row a stage**: a check or the live dot, the model's few words, and the counts (errors left, errors fixed, lines written, steps).
- **What it changed**, once the turn settled.

A stage opens its part of the account, which is the account as it always was, scoped (`NeuralAccount.scoped`), with the cursor on the stage's first step so the list and the head show where it is. The way back is one press.

An error left in a stage is a count and a tick, never the stage's mark: the real turn has seven commands that exited non-zero and nobody re-ran, and a column of red marks said the turn had failed five times over.

## 4. When the model is asked (`NeuralGistDesk`, `NeuralGistPolicy`)

- Only while a surface is showing the turn, one request at a time across every turn, the turn asked for last first.
- A running turn again once it grew by six steps and eight times as long as the model took to answer has passed, never under twenty seconds: a model that takes thirty seconds is asked every four minutes.
- At once when the turn ends (the sentence changes tense) or work coming back wakes it.
- Stages told earlier that carry a fair share of the turn are shown to the model again so their words hold still while the story grows; light early stages are left out so they merge. Freezing every told stage was tried and rejected for a turn one ask can hold: seven tiny stages from the first forty steps stayed forever and the last one swallowed the rest. A longer turn's stages do stand once told, and fold as it grows (§6g).
- A telling is dropped the moment its turn has fewer steps than it was told at.
- Kept in memory for the 48 turns last shown, and on file for a turn of more than 280 steps (§6g). One more is kept: the large Live Activity is a surface showing its turn, so `CardTeller` asks the desk for the turn a card follows (only with a model filed and the large size chosen, once every five seconds while it runs and once when it ends) and keeps the model's title and sentence, never an outline, in the app group by conversation (`LiveActivityTellings`). It is kept outside the card's state, because tailscode-server writes that state over while the phone sleeps and cannot know a telling; the widget reads it as it draws, shows it only on a turn that began before it was kept (so the next turn drops it), and it goes with the card.

## 5. Per client

| | Desk (Linux, Mac) and iPad, account beside the head | Desk, narrow account | Phone, and an iPad's narrow window |
|---|---|---|---|
| Where | In the story's place, beside the head | Leads the account: title and sentence, the story under it | Where the step rows were, laid out for its height |
| Stages | Rows; arrows walk them, Enter opens | Not shown | Rows; a press opens the turn's page with that stage open (§6j) |
| Switch | Header: `✦ In short` / `Told 46`, and `i` | `i` | `Steps ›` in the title line, `‹ ✦ In short` above the steps |
| Inside a stage | Rail with the stage lit, `‹ In short`, `[` `]`, Esc | — | Opened where it stands: what the agent said there and the work between |

The switch (Tell each turn in short) is on the Your model page, under the demo's film turn told live by whoever writes. The demo world carries a telling for its film turn (`NeuralGistDemo`), since no model answers there.

## 6. Implemented

- Core: `NeuralGist` (value, policy, setting), `NeuralGistAsk` (the log, the instruction, the reader), `NeuralGistDesk` (who, when, the seam for a check), `NeuralGistPane` (what a client draws, every word), `NeuralGistDemo` (the demo's telling, the page's sample), `NeuralAccount.scoped`, `TypeRole.lead`. 26 tests in `NeuralGistTests`.
- Linux: `BrainAccountGist.swift` (pins of the account), selftest group `account in short` (13 claims).
- Mac: `BrainAccountGist.swift` (`AccountGistView`, `AccountGistSwitch`), `BrainAccountChecks.short`.
- iOS: `BrainGistView`, the open view's slots, the reader's heading and scope; the iPad's `BrainDeskGistView` and `BrainGistSwitch` in its account (§6i).

## 6a. What it cost, and where the list starts (2026-11-28, second ask)

Asked for: "can ironwit neatly show what everything it did cost in the user's local currency etc. the whole thing should localized anyway", and "maybe it should default to said only mode. it's quite clean, right?"

- **Cost.** A turn's price is its messages' prices summed, the answer's included (`NeuralTurn.costUSD`, set in `NeuralTurns.partition`), and it stands beside the counts in the account's header on every client and under the stages once the turn settled. A stage is priced only where the server priced every stage's messages. Looked at on the real turn: Claude Code prices a turn as one figure on one message, so the first stage said it cost everything and the others nothing; such a turn states its total and no stage's. opencode prices each message, so its stages are priced.
- **Currency.** Every such figure is an estimate priced in dollars, so the currency is presentation: `Money.estimate` converts at the European Central Bank's daily reference rate and writes the amount as the locale writes money. It is the one home (`SessionSpend.money` goes through it), so the status bar under an Ironwit never says dollars while the Ironwit says euros. The currency is the region's unless chosen (Currency, beside the answer's figures in Settings on all three clients): the desk this was written on is an English system in Finland, where the region says dollars. No table, a table ten days old, or a currency the bank does not quote, is dollars as they were always written. A balance a provider bills is never converted.
- **Said first.** The step list starts on what the agent said (`NeuralListStart`): it is the outline, and it is what the screenshot the first ask came with was already filtered to by hand. The SAID chip's last state is the start from then on, a turn in which nothing was said starts on every step, and the start is not a filter the header warns of. A stage puts the cursor on its first step the list is showing and never clears the start to do it.

## 6b. On the iPhone XS, and what it holds (2026-11-28, third ask)

Asked for: "test on the xs and optimize memory use". Run on the real phone (iOS 18.7, an optimised development build, the demo world with a 174-step turn, Pennyroyal over the tailnet writing the telling in 1.7 s), footprint as the system charges it:

| State | MB |
| --- | --- |
| Home | 48 |
| Chat, Ironwit closed | 47 to 50 |
| Ironwit open, telling off | 52 to 55 |
| Ironwit open, telling on | 55 to 58 |
| The same after four opens and closes of a second chat | 58, then 55 after a memory warning |

- **The telling is its pixels.** `BrainGistView` is one drawn bitmap, 359 by 352 points at three pixels a point: 4.5 MB, measured by clearing it and drawing it again in place. The five step rows it stands in for are 2 MB, so a telling costs about 3 MB while it is on screen. Cutting the empty strips out of that bitmap would save another 1.4 MB for a view made of a dozen parts; not done.
- **Nothing hidden keeps a picture.** The telling let go of its bitmap only when its view died, so a person who went to the steps held both. `BrainGistView`, `BrainStepRowView` and the compact list now drop a bitmap when they are hidden and draw it again when shown. A list reuses its rows, and a row put aside held 0.4 MB.
- **The desk held every turn.** `NeuralGistDesk` kept the `NeuralBrainModel` of each of the 48 turns it remembers, long after the chat that owned them was closed. It now holds a turn's model only while a telling is owed and the turn was shown in the last two minutes (`fresh`), reads it once for the asking, and lets every one go on a memory warning (`relieve`).
- **A stage with nothing said opened on nothing.** Found by pressing one on the phone: under the said-only start an account shows the notes only, so a stage in which nothing was said was an empty sheet, and an empty story on Linux and the Mac. `NeuralAccount.isNarrowed(by:)` is the one rule: a stage is told whole under the start, and what a person narrowed themselves still narrows it.
- **The head's textures** are 7.2 MB of ASTC while a head is on screen and already the size the picture needs; left alone.
- Checked with `TAILSCODE_GIST=off` or `<address>|<model>|<name>` (a writer for one launch that never touches the phone's settings), `TAILSCODE_NEURAL_SHOW=<seconds>` (the open row brought to the top for a screenshot), the walk verbs `told`, `stage`, and `TAILSCODE_BENCH_OPEN` for `CHAT_LIFETIME_OK` with the telling on.

## 6c. Every path walked, and what was in the way (2026-11-28, fourth ask)

Asked for: "on desktop and in general, it's difficult to use all the small details in the ironwit still. streamline it more and actual run through each ux path and back etc and redo what you can improve". Done on the Linux client in the harness against the real 378-step turn, with the mouse and the keys, each path there and back, then the same rules on the Mac and the phone.

What was in the way, in the order it was met:

| Path | What happened | Now |
| --- | --- | --- |
| Press a step in the list, or a node on the head, while the telling is the cover | The cursor moved, the head rang the node, and the pane beside it went on showing the telling: the step was shown nowhere | The stage that holds the step opens on it (`NeuralGistPane.row(holding:in:)`). On the phone, where the list is behind the telling, a node opens that stage's sheet at the step |
| Open a stage by its row | The cursor was put on the stage's first step, which unfolded that run of work and opened the step's whole detail: the far end of a stage, not its beginning. Whether that happened depended on whether the first step was a note | A stage opens on its story, every run of work folded, and nothing is chosen |
| A stage is open | The list beside it still listed all 378 steps | The list is the index of the stage (`NeuralStepList.Filter.range`, the reducer's `.scope`): its rows, its count ("92 of 378") and the head's dimming. The range is where the person is, not a filter: clearing the filters keeps it and nothing warns of it |
| Filter to the failures, or search, from the cover | The list narrowed and the pane beside it stayed the telling, with a FILTERED pill over it | The telling steps aside for the steps the filter leaves and comes back when it goes (`NeuralGistPane.leads`, the one rule the phone already kept) |
| Esc inside a stage | From the list or the head it let go of the cursor and then shut the whole Ironwit, skipping the cover | One rung at a time: the search, the filters, the cursor, the stage, and only then the card (`gistKeyAnywhere`) |
| `i` | Only switched while the keys were in the account | Switches from the list and the head too |
| Dive into a zone, or replay, with a stage open or the cover up | The zone's steps were drawn across the telling's pins | The telling's pins go while a dive or a replay has the pane, and the body starts under whatever stays pinned |
| Replay a Claude Code turn | Over in a second. The bridge hands a whole turn over as one message, so every step was read as a call made together: the replay fired all 378 at once and the list drew one bracket down all of them | A message in which words follow a call is several answers: words begin a group, a run of more than eight calls is one call after another (`NeuralTurns.regroup`), and a turn of hundreds of answers is fitted to the replay's twelve seconds |
| A replay ends by itself | The button went on saying Stop (Linux), and the account kept the replay's last step (the Mac) | Both are drawn from the turn again |
| The header | "FAILED" in the pill and "Failed" beside it | The pill, and beside it what failed: "7 steps failed" |
| The list in a pane 700 points tall | Four rows of a 378-step turn, under a 230-point head and a row of key hints | The hint goes first and the head gives up to 30 percent of its height, for six rows (`rowsComfort`, `headShortestShare`) |

Decided on 2026-12-12, further than recommended here: a turn that answered is Done with "7 errors on the way" in the quiet ink, never the attention ink, and red only where the turn ended on an error with no answer after it or the server reported a failure (`docs/neural-trace-readout.md`, section 11).

Not changed: the step detail still repeats the step's title and, under WHY, the note that stands right above it in the story.

## 6d. The closed card says it too, with or without a model (2026-11-28, fifth ask)

Asked for: "ironwit mini should show the in short stuff. use iphone xs as benchmark, but also validate 120hz promotion with ipad pro", and "the in short stuff must be super performant and if there's no local model the default must also be streamlined and compact".

- **No model is not no telling.** `NeuralGistOutline` makes the same title, sentence and stages from the turn's own words: the title is what was asked, the sentence is how the answer opens (the newest note while the turn runs), and a stage begins where the agent said something and is named by what it said there, folded to as many stages as a telling of that length would have. It wears no mark and no model's ink, costs no request and is the same on every machine. It is what shows with no model filed, the switch off, a model not in memory or one that did not answer, and it stands in while a first telling is written, so the skeleton that used to stand there is gone.
- **The closed card.** Its third line was the agent's first words. It is now the turn in short (`NeuralBrainCard.telling`, `NeuralGistDesk.line`): a model's title in its ink before its sentence, or "In short" before the stages of an outline. An outline's own title and sentence are the prompt and the answer's opening, which a card in a chat sits between, so the card says the part the chat folded away. A running turn's card holds a model's new telling up the way it holds up a new note. On a phone the narrow card had no such line at all: a settled turn long enough to be said in short now keeps a last line for it from the start, holding the agent's first words until the outline lands, so a card never grows under a finger, and a model's telling there is its sentence behind the mark alone.
- **What it costs.** A card asks only while it is on screen. What the turn was asked and how it answered are read from the conversation once per turn (`lacksWords`), because a row build reads them for the open Ironwit only. Reading a turn's account for its outline took 3 to 4.5 ms on the iPhone XS for a 20-step turn, on the thread that was scrolling; it now happens on a queue of its own unless the account is already read (`accountIfRead`). A desk change names its turn (`NeuralGistDesk.Change`), so a pane of thirty cards redraws one. `NeuralGistDesk.pane(for:model:)` keeps the pane for each state of a turn: the open Ironwit asked for it on every refresh and it counts every step. The phone card's line is fitted by halving, not four characters at a time.

Measured with an optimised development build, a 30-turn chat of 20-step turns scrolled a screen every 0.7 s for 16 s (`TAILSCODE_BENCH_OPEN=30x1 TAILSCODE_BENCH_STEPS=16 TAILSCODE_BENCH_SCENARIO=resume TAILSCODE_BENCH_SCROLL=1 MIDGAR_FRAME_WATCH=2`, `TAILSCODE_GIST=off|outline|<address>|<model>|<name>`):

| Device | Variant | Frames per 2 s | Late frames in the run | In short on the main thread, whole run | Slowest call |
| --- | --- | --- | --- | --- | --- |
| iPhone XS, 60 Hz | none | 119 to 121 | 7 to 22 | 0.4 to 0.8 ms | 0.04 ms |
| | outline | 119 to 120 | 13 to 22 | 6.3 to 9.4 ms | 0.37 ms |
| | Pennyroyal | 119 | 13 | 9 to 27 ms | 2.0 ms |
| iPad Pro M1, 120 Hz | none | 237 to 240 | 16 to 21 | 0.5 ms | 0.007 ms |
| | outline | 238 to 240 | 16 to 18 | 4.4 ms | 0.11 ms |
| | Pennyroyal | 237 to 240 | 22 to 24 | 7.8 to 9.3 ms | 1.1 ms |

The iPad holds 120 frames a second with thirty tellings landing while it scrolls; the late frames are the bench's own pushes and jumps and are there with the feature off. Before the outline left the main thread and a change named its turn the iPad dropped 70 frames in the outline run against 39 with it off.

The iPad's open Ironwit had no cover then; it has one since 2026-12-25 (§6i).

## 6e. The smallest model that tells it, and setting one up from the outline (2026-12-04, sixth ask)

Asked for: "what's the smallest llm that can run Tailscode's Ironwit summarizer well?", then "for users who haven't configured one, make a cta in ironwit that opens a really helpful and easy to use setup wizard where the user only has to click through it but can customize if they want a little or go full manual."

**The measurement.** 22 real asks (eleven turns from this machine's own conversations, each asked as running and as done, two in Finnish) were dumped from `NeuralGistAsk` and sent twice to each model on llama-server with the app's own body. Every answer was read by `NeuralGistAsk.read` and graded on what a person sees: the JSON shape, the last stage ending on the last step, stages that rise, sentence length, past tense in a done stage and present in the last one, the language asked for, and code or numbers in the words.

| Model | Usable of 44 | Clean | Ends on the last step | Median |
| --- | --- | --- | --- | --- |
| Qwen3.5 4B | 44 | 29 | 40 | 1.7 s |
| Gemma 4 E4B | 42 | 27 | 40 | 4.0 s |
| Qwen3 4B 2507 | 44 | 18 | 39 | 1.9 s |
| Gemma 4 E2B | 44 | 17 | 37 | 1.8 s |
| Qwen3.5 9B | 44 | 13 | 44 | 3.4 s |
| Ministral 3 8B | 44 | 13 | 41 | 4.1 s |
| Qwen3.5 2B | 28 | 4 | 19 | 1.7 s |
| LFM2.5 1.2B | 44 | 0 | 0 | 0.4 s |

Qwen3.5 4B (Q4_K_M, 3.3 GB from Ollama's library) is the smallest that tells a turn well; every model under about 4 billion parameters ends its stages on the wrong step or mixes tenses often enough that the outline reads better. Pennyroyal (27B) is the ceiling. The setup recommends and fetches Qwen3.5 4B, and marks a model under 3.5 billion parameters as one that often tells a turn wrong (`YourModelSetup.smallestThatTells`).

**Two traps in Ollama.** Its `/v1` route ignores `chat_template_kwargs`, so a Qwen3.5 thought until `max_tokens` ran out and answered nothing; every ask now also sends `"reasoning_effort": "none"`, which Ollama, llama.cpp, SGLang and current vLLM honour (1.0 s and valid JSON where it had been 5 s and empty). And on a GPU under 24 GB Ollama gives a model 4096 tokens of context, which the longest turns overrun; it says so with "longer than the context length", which `NeuralGistTooLong` already reads, so the desk halves the log and asks again (the longest turn fits at 3078 tokens).

**The offer.** An outline drawn because no model is the person's ends with one line (`NeuralGistInvite`): "Have your own model tell it", Set up… and Not now. It shows only while nothing is filed and the device has no model of its own (§6k), the switch is on, the person has not said not now and the desk is not muted for a check; Not now is remembered and taking the setup to its end settles it.

**The setup** (`YourModelSetup`, Find › Try › Use) is one state drawn by each client: a GTK dialog on Linux, a sheet on the Mac, a sheet of pages on the phone and iPad.

- *Find* looks on this device and every server's machine at once and lands on the model the person already keeps warm, saying why (`YourModelPick`). One press takes it; Choose another opens the whole list; Type an address goes manual.
- Where nothing answers it offers the roads to one: an agent on one of their servers sets one up (a new chat with the ask written out, unsent), an Ollama that is running but holds nothing worth using fetches Qwen3.5 4B with its progress in bytes (`OllamaPull`, Ollama's own pull route), Ollama's download page where there is none, or an address by hand. Nothing tells a person to open a terminal.
- *Manual* takes any address on this device or their own network (`YourModelSetup.base` adds the scheme and Ollama's port, strips `/v1`, refuses anything public), lists what its server has, and takes a typed name where the server lists nothing.
- *Try* has the chosen model tell the demo film turn (29 steps) and shows the telling and how long it took, beside the three uses it will be filed for (in short, the Studio's briefs, finding a commit's chat), each on unless turned off.
- *Use* files it: the model the setup chose is filed as found, so a better one kept warm later replaces it; one the person picked is kept.

Live against Ollama 0.13 with qwen3.5:4b: found, chosen and told in 0.4 s, again in 0.3 s.

## 6f. What the log says, and what is asked of it (2026-12-22)

Asked for: "improve ironwit's readability as well or the prompt for the local model if you can".

**The weak part was the log.** Eighteen of this machine's own conversations were read as Ironwit reads them, and the lines a person sees, which are the lines a model is given, said "Ran <<EOF" 274 times, "Ran ssh" 139, "Ran for" 82, "Ran exit" 76 and "Ran sed" 69. An agent writes what a command is for beside it ("Check the released tags") and nothing read it. `NeuralHuman` now does, for a command and for a tool with no sentence of its own, never for another service's tool (`__` in its name) and never while the call waits for a yes: what a person approves is read from the command. A command with nothing beside it says the part of the line that tells the most, a check or a commit over a script or a file it wrote, over looking around, over a folder made or a line printed (`CommandClass.weight`), past here-documents, redirections, a loop's own words and `ssh`, and it names what it read or looked for: "Read ForgeRunner.swift", "Searched for UNNotification…".

**A run of work says how it ended.** The log gave the first six things of a run; it gives the first three and the last three with a count between them (`NeuralGistAsk.did`), and a long turn shortens its runs along with its notes before whole lines are left out.

**The instruction asks for outcomes.** A finished turn's sentence answers the person who asked, from the answer, because its last step is a note or some tidying; a stage says what was found, built, fixed or decided; tests, commits and installs belong to the stage they finished. The number of the last step is written out. There is no example telling: a 4B model handed an example's stages back as the session's in three turns of 22, which is an invented story, and in none without one.

| 22 asks, on this log | Optimus Crime before | after | unrager 4B before | after |
| --- | --- | --- | --- | --- |
| Last stage ends on the last step | 19 of 20 | 20 | 17 of 20 | 19 |
| Stages over 44 characters | 18 | 8 | 0 | 0 |
| Stages that only name an activity | 28 | 14 | 16 | 16 |

## 6g. A turn that runs for hours (2026-12-23)

Asked for: "for very long sessions ironwit is very limited and only shows the recent stuff. surely this section can have everything cached at least until it's completed?", with a phone's open Ironwit on a running turn of 1,641 steps: six stages for its first 320 steps, and one, NOW, for the other 1,321.

**Nothing was missing on the phone; the ask left it out.** The log given to a model was held to 14,000 characters by dropping its middle, the turn's log was 68,500, and no turn had more than seven stages at any length. The model named what it was shown and its last stage had to reach the last step.

- **Read a stretch at a time.** A turn whose log fits one ask is told whole, as before. A longer one is read from its first step in stretches that end where the agent said something. The stages of a stretch stand once told and are shown to the model as the story so far, and only the steps after them are read, so telling the turn again costs what is new and not what is old. A telling shows once its last stretch is told; until then the one before it, or the outline, stays.
- **As many stages as the turn is long.** Seven to 280 steps, one more for every 120 after that, twenty at most. When more stand than that, the lightest neighbours fold.
- **Kept across launches.** A turn of more than 280 steps has its telling on file in Caches (`NeuralGistShelf`): the stages' words and nothing of the transcript, one small file a turn, for fourteen days and 1 MB. It is given back only while the turn still has the step it ended on, a story read part of the way goes on where it stopped, and all of it goes when the model that writes changes.
- **Every step under a row on every surface.** The phone lays its row out for all the stages. A desk's stages are pinned and nothing scrolls them, so its pane folds them to the rows that fit (`NeuralGistPane.make(most:)`, `rowsFitting`), again when the window changes; before, the seventh row of a low window stood behind the key hints.
- **Finished stages stay finished.** The last stage of a stretch was written as going on ("Testing rewind"), with a thousand steps after it. A stretch the turn goes on past is now asked for in the past tense, sentence and all.

The turn it was reported on, at 1,712 steps, read from its server by `optimus-crime` and by a 4B model on the same machine:

| | Before | Optimus Crime | unrager 4B |
| --- | --- | --- | --- |
| Asks for a first telling | 1 | 4 | 4 |
| Longest ask | 14 KB | 14 KB, 0.6 s | 14 KB, 1.9 s |
| Stages | 7 | 18 | 14 |
| Heaviest stage | 1,321 steps | 226 | 273 |
| Told again after 32 to 160 more steps | 1 ask, 14 KB | 1 ask, 3 to 14 KB, 0.2 to 0.4 s | not measured |

Told at nineteen lengths from 40 steps to 1,712 as it grew, each telling reached from step 1 to the last with no step outside a stage (`NeuralGistLongTurnTests` holds that at four log sizes).

## 6h. A Mac is not a phone (2026-12-23)

Asked for: "fix the mac in short. i assume apples on device models can drive this so i dont have to configure local llms on the mac".

They can, and were meant to: the Mac has handed the desk Apple Intelligence since 2026-12-05. Asked directly, it told twelve of that Mac's own turns (12 to 755 steps) in 1.8 to 7.2 s each, every one readable. What stood between it and the window was the pacing written for a phone in a hand.

- **A Mac rests only once it is hot.** With agents building on it a Mac's thermal state reads fair all day, and a fair phone rests eight times as long as its telling took: seven seconds of writing, fifty-seven of rest, for every turn and every stretch of one. A Mac now writes without resting until its state is serious, then paces itself as a warm phone does, and stops at critical (`NeuralGistDevicePolicy`). Twelve turns back to back in 56 s left the state where it had started. The phone and the iPad are paced as before.
- **A turn that could not be told now is told when it can.** With the window covered, the Mac hot or saving power, the ask came to nothing, and a turn that had already ended was not asked for again until something redrew it; with a filed model out of memory it was held as a failure for ninety seconds as well. It is neither now. The device's model says when it may write again (`didChange` naming no turn), and every surface asks again for what it shows. One shown while Clean had the model is told when Clean lets go of it.
- **A filed model that gives no answer is not the end of it.** The device writes instead, and the server is left alone for five minutes as if its model were out of memory.
- **A long turn does not starve the ones beside it.** A turn waiting untold for a minute goes before the next stretch of a longer one, since it is let go of after two.
- **The pane names who is writing.** It said the filed model was reading while Apple Intelligence was.
- **Nobody is asked to set up what they do not need.** An outline offers a model of the person's own (`NeuralGistInvite`) only where the device has none.
- Both apps log how each ask ended (`in short: told 755 steps in 10 stages by Apple Intelligence, 7.2 s`), never a word of the turn.

The desk on that Mac's own turns, with other builds running on it (load 200 to 350 before, 450 after, thermal state fair both times) and a filed model that was not in memory:

| | Before | After |
| --- | --- | --- |
| A turn of 755 steps, two stretches | not told in 57 s | 22 s |
| A chat of five turns, 31 to 221 steps | two told in 25 s | all five in 21 s |
| A turn of 4,535 steps, twelve stretches | not measured | 143 s |

## 6i. The iPad has its cover (2026-12-25)

Asked for: "ironwit doesn't show in short on ipad. it should be nicely".

The iPad's log had the tellings (138 steps in 0.9 s, 757 in ten stages by Apple Intelligence) and its open Ironwit drew none: the telling was built for the phone's list, and an iPad's Ironwit is a desk's, with the account beside the head. It is now laid out as a desk's is:

- The telling stands in the story's place (`BrainDeskGistView`): title, sentence, the step in flight, the rail, a row a stage with as many of its counts as the words leave room for, and what the turn changed. It folds to the rows the account has (`rowsFitting`), as on the Mac, so nothing scrolls it.
- `✦ In short` / `Told 46` in the account's header (`BrainGistSwitch`), on the first line where it fits and under the words where it does not.
- A stage opens its part of the account under the rail with that stage lit, and the list beside it is the index of its steps. A step pressed in the list or on the head opens the stage that holds it. The way back is one press and lets the step go.
- A filter, a search, a replay and a dive take the pane, and give it back.
- With a keyboard: `i`, the arrows and Return, `[` `]`, Esc, as on the Mac.
- An iPad window under 600 pt keeps the phone's layout. The open stage lives with the turn (`BrainInteraction.gistScope`), so a window dragged narrow and wide again comes back to it.

`BrainChecks.runDeskScreen` holds all of it on screen (`TAILSCODE_NEURAL_CHECK=1` on an iPad).

## 6j. The page a phone opens (2027-01-01)

Asked for, over a screenshot of the sheet on a running turn: "remake it and think about what it should have to make opening it worth it and pleasant to use on ios". The sheet was the account again with the chat behind it: a head, a filter bar and the same step rows, and the thumb had nothing.

**The fault under it.** The bar said SAID 26 and the page showed none of them. The rows were drawn with the chat's Clean setting, and Clean hides an agent's notes while it works, which are the very thing the page is for. The page now draws with Clean off; the chat keeps it.

**In short is what it opens on** (`BriefView`, from `NeuralBrief` in Core), in the order a person asks:

1. What the turn is for and where it stands.
2. What it needs (the ask, with its way there), or the step it is on with its last output and how long ago that was.
3. The answer, once there is one.
4. Files changed, checks, errors: three figures, each going to its part of the page. They are counted while the turn runs; the account's own result waits for the end.
5. The plan, folded to its current step.
6. The story: the stages with the time each took. One opens where it stands on what was said there and the work between; a running turn starts with its current stage open.
7. Errors, each with the line that names it and what became of it, then files, then checks. An error still in the way stands before the story.

A press on any of them goes to its step on **Every step**, the other side of the page, which has the filters and the search. The switch between the sides and the way to the message box are at the thumb. A long press quotes or copies.

**Traps.** A stack view with margins of its own adds the safe area to them, so a list row near the bottom of the screen was measured 22 pt too tall (`insetsLayoutMarginsFromSafeArea`). An outline's stage is cut to a row's width, so the page reads the whole note back (`NeuralBrief.Stage.title`) and leaves it out of the opened stage, where it would be said twice.

**On the iPhone XS** (iOS 18.7, an optimised development build, the 174-step demo turn, `TAILSCODE_SCROLL_BENCH=sheet:4:2500`): 60 fps, no late frame, the longest 5.5 ms of work. The first build dropped one or two frames at the top of every pass, 35 ms to make the three figures and set the answer again; a row that already wears its item is left as it is (`BriefCell.shown`), and only the part of an answer four lines can hold is set.

Walk verbs: `sheet`, `steps=<n>`, `brief`, `pagescroll=<pt>`, `pagestage=<n>`, `dismiss`.

## 6k. Who writes, and a model for a computer that has none (2027-01-01)

**The device leads.** Apple Intelligence used to stand in for a model of the person's own; now it is the other way round (`DeviceLead`). It is there without a setup, it improves with the system and it runs on the part of the chip made for it. A model a look found stands in while the device rests, is hot or saves power. Only a model the person picked by hand writes before it, because that is somebody saying so.

**A Linux computer gets one with one press** (`OwnModelDesk`, `OwnModel/`). Before, the road was Ollama, a model's name and a port. Now the Your model page has one button. It fetches llama.cpp's own build (MIT) and Qwen 3.5 2B (Apache 2.0), 1.31 GB together, each pinned by its sum.

| Asked of it | Answer |
|---|---|
| Lines lost, a pause, a quit | The download goes on from what is there |
| A computer with no graphics card | It runs on the processor and is given a shorter log (6,000 characters) |
| A game, or a laptop saving power | It is not asked |
| A desktop that must keep its frames | It reads 128 tokens at a time at the lowest priority, so nothing waits long for the card |
| Nobody asks | It leaves the card's memory after five minutes, and the disk after 120 days |
| No services in the session (a container) | It runs as a part of the app and goes with it |
| The first ask after a setup | The driver builds its programs then, which took 28 seconds on a busy machine, so the setup does it before it says it is ready |

**Why 2B is enough now.** Section 6e put the floor at 3.5 billion parameters, because a smaller model ended stages on the wrong step. Cut into parts first, as the device's model is asked, the stages are code's and the model only names them (`SmallModel`). Forty turns of this project, read by hand:

| Model | Asked | Read | Told well |
|---|---|---|---|
| Qwen 3.5 4B | in parts | 40 of 40 | 40 |
| Qwen 3.5 2B | in parts | 40 of 40 | 39 |
| Qwen 3.5 0.8B | in parts | 40 of 40 | 28 |

2B takes 0.4 seconds at the median on a graphics card and 16 on a processor alone.

**What a picture at 144 Hz notices of it** (2560x1440 in a hidden gamescope on a card other programs kept at full load, the model telling without a break for half of it):

| | p99.9 | Worst | Late frames |
|---|---|---|---|
| Nobody asks | 7.3 ms | 7.6 ms | 0 of 2,880 |
| Telling, 128 tokens at a time | 7.3 ms | 12.5 ms | 1 of 3,005 |
| Telling, 512 at a time, the engine's own setting | 13.9 ms | 14.8 ms | 4 of 2,979 |

**One page for everybody** (`YourModelRoom`). Every client draws the same reading: who writes, what it costs, the one button that is missing, a turn told live, what each use is for in a sentence. Which model, how fast and on which port is under For the curious. Everything on it that moves is an opacity or a transform, so no frame of it lays anything out. On iOS what is under the first screen is laid one piece a frame, and the two folded parts are filled when they are opened.

## 7. What this leaves room for

The head's window is a stage with a character in it; the telling is what the character says. When a 3D model stands there with a name the person gave it, the sentence is its speech, the stages are its journey, the byline is its name, and `NeuralGistPane` already hands a client all three as plain values. Nothing here knows the head is a head.

## 8. Not built

- **The closed card's second line.** The first phone mock showed a running turn's card saying what is happening without being opened. That means asking the model for every running turn in every chat on screen, opened or not, which is a choice about a person's GPU rather than a layout, so it waits for a yes.
- A telling for a subagent's own steps.

## Mocks, and what looking at them changed

1. **Stage sentences were a line and a half on a phone.** "Built the bridge changes for sign-in and turns" does not fit beside its counts at 390 pt. The instruction asks for three to six words and at most 40 characters, which the model keeps to, and a phone's row shows a dot for errors and the bare step count.
2. **Chapters and story were taken.** Chapters are a conversation's titles and the account's column is "the story" in code, so this is a telling (`NeuralGist`) with stages, and a person reads "In short".
3. **Gold read as a warning.** The mocks drew the model's words in gold, which the themes spend on attention; built, they wear the special ink.
4. **`g` was Home.** The switch is `i`.
5. **Red marks lied.** See §3.
6. **A narrow account cannot hold a cover page.** Two panes side by side on the Mac left 180 pt for it; there the telling leads with its title and sentence and the story stays.
7. **The Now box pushed the stages off the pane.** In short it is one line.
8. **Two stages for a 29-step turn felt thin.** The fewest a turn is asked for is two to three, not two.
