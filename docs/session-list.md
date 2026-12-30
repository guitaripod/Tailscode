# The session list

The chat list on all three clients: the Mac and Linux sidebars and the phone's Chats list. Written 2026-11-14 from a screenshot of the Mac sidebar holding 1,800 chats in which nothing told a read chat from an unread one.

How much a row says, and how the list is filtered, scoped and saved as views: `docs/session-list-views.md`.

Mocks: `docs/session-list-mocks/` (`HEIGHT=1150 ./render.sh desktop.html 'desktop.html#light' 'desktop.html#linux'`, `WIDTH=700 HEIGHT=800 ./render.sh rows.html`, `WIDTH=980 HEIGHT=800 ./render.sh ladder.html`, `WIDTH=820 HEIGHT=1260 ./render.sh phone.html`). `app-mac.png`, `app-linux.png` and `app-iphone.png` are the shipped clients drawing `ChatListFixture`, one of every row: `TailscodeMac --demo --open chat-list --shot <png>` (`chat-list:tail` for the far end), `scripts/dev-linuxapp.sh do chatlist` (`chatlist=tail`) then `shot` on Linux, on a harness started with `TAILSCODE_DEV_GEOM=3200x2400x24 GDK_SCALE=2` and its window made 1400 by 1150 so the list reaches its offline row, and `TAILSCODE_CHATLIST_FIXTURE=1` (`tail`) with `TAILSCODE_OPEN_CHATS=1` and `--demo` on the phone. Each is the head and the far end side by side, retaken 2026-12-06 for the scope menu, the funnel and the rows that stopped lying.

## What was wrong

Ranked by what it costs a person looking for the chat that needs them.

1. **Unread does not read.** The only differences are a weight step (regular to semibold at 13 pt, light on dark glass, where irradiation closes most of the gap) and a dot that trails the title, so it sits wherever the title happens to end and is dropped whenever the row wears a state pill. A failed row that nobody has seen has no unread mark at all.
2. **The title loses its own line.** `PINNED` under the heading PINNED and `SAVED` under SAVED restate the section and take a third of the title. The title and the pills share one compression priority, so on the Mac a `LIVE` pill is crushed to a blob while a `PINNED` pill crushes the title instead.
3. **The loudest ink on every row is the least useful fact.** The model in its family hue and the effort in its heat (a nine-letter rainbow for ultracode) lead the second line of every row, and are the same two words on most of them. Colour should be spent on state.
4. **A desktop row never says what happened.** The phone has had a news line since Home was rebuilt (`ChatRowNews`); the desktops show the same `model effort project · machine` whether the chat finished a minute ago, failed, or has not moved in three weeks.
5. **Nobody is told what the agent said.** Even the phone's news line for an unread finish is the one word "Finished". The answer is the news.
6. **RECENT is one run of 1,800 rows** under a heading whose only fact is "1800". There are no landmarks in time, and the count is not something anyone acts on.
7. **An idle row wears a mark.** The state column draws `·` for a row doing nothing, so the column cannot be scanned for the rows that are doing something.

## Principles

- **The chat-list column is where the eye runs, and a mark in it always means something.** Every row wears its agent's face there (`AgentCrest`, the face the Agents board wears), and the face's badge corner holds the state (waiting, working, failed, offline), an hourglass while the chat waits for memory, or the unread dot. A read row at rest has a dimmed face and an empty corner. The dot never trails a title again.
- **Three rungs of ink.** Waiting on you and unread are bold at full strength. Working is regular at full strength. Read is regular one step back (66% title, 55% chip, 72% project and worked time). Read has to look read with no unread row beside it to compare: at 84% it did not.
- **A row with news says it, in words, on its own line.** What a waiting turn wants, what a working one is on, that it failed, that its machine went quiet, and for a finished turn nobody has seen: the first words of the answer. A read row at rest says nothing and stays two lines, so height itself is a signal.
- **The title has its line to itself.** No pills. State is the mark in the column plus the news line. Pinned and saved are a small glyph, drawn only where the heading does not already say it (a pinned chat listed under WORKING).
- **Who and where, then with what.** The last line leads with the project a person recognises the chat by, then the machine, then, at rest, when it last moved, then the model chip, then how long its agent has worked in it, in a column of its own. The chip keeps its hues and steps back with the row.
- **A quick ask says its project too.** It has no folder, so its server counts the paths its agent touched and names the repository they are in (`workedIn`, tailscode-server 1.101): a change counts more than a command, a command more than a read, and older work fades. No model is asked. `+1` says another project was touched about as much, and a chat with nothing to go by keeps the machine alone. The project's own icon stands before the name at the height of the words, with a hairline so a dark one keeps its edge on a dark list. Without an icon, a dim sparkle says the server worked the project out; a folder the person chose wears nothing. The mark goes when the project does as the row narrows (`ProjectMark`, `ProjectIconDesk`). Everything that asks which project a chat is about asks `AgentSession.projectFolder`, so a quick ask is in its project's own list, its saved views, search, New chat in same project and Copy project path. On the desktops the help over the name says where it was found, and on every client a name that is new to a row fades in once.
- **A caption is one line of text.** Work an agent left running without describing it arrives as the command itself, which may be a script of twenty lines, and GTK counts a label's line limit anew after every line break, so one such row grew as tall as the script and pushed the other chats away. `AgentPlain.caption` says a script in plain words when the rules know all of it, or else by the first line that does something, and `ChatRowNews` never holds a line break.
- **Time has landmarks.** RECENT becomes Today, Yesterday, Previous 7 days, Previous 30 days, then months, then years.
- **A heading counts only what is acted on.** NEEDS YOU, WORKING and PENDING keep their totals. Every other heading says how many of its rows are new, and nothing when none are.
- **One grammar on three desks.** The face is lit and badged only when there is something to know, on the phone and the desktops alike.

## The row

| | Desktop | Phone |
|---|---|---|
| State column | The agent's face, 24 pt on the Mac (`AgentFaceView.Size.list`) and 33 px on Linux (`AgentsFace.Size.list`), where it is centred on the row's words and its square's margin lies over the row's gaps, so the size moves neither the words nor the row's height. Its corner: activity badge, else the accent dot when unread, else empty and the face dimmed | The face, a 30 pt tile that grows to 44 with the type. Same corner, same dimming |
| Line 1 | Title, then pin / bookmark / clock glyphs | Same |
| Line 2, only with news | One line; an unread answer may take two | Up to two lines |
| Last line | project · machine · 3h ago, chip, time worked right-aligned (hover verbs replace it on the Mac) | Same |

News, in the order it is decided (`ChatRowNews.reading`):

| Row | Words | Tone |
|---|---|---|
| Waiting to run something | `ApprovalAsk` lead and object when this device holds the call, else "Needs approval" | label |
| Asked a question | the question | label |
| Stuck | "Stalled", the task and how long | label |
| Working / background | the step, the agent's task, or "Working" | accent |
| Paused to free memory | "Paused to free 14.2 GB, goes on by itself", or that it waits for you once the server has stopped trying | accent; label once it waits for you |
| Failed | "Last turn failed" | danger |
| Offline | "Last heard 3h ago", from when the machine last answered (`lastHeard`), so it keeps growing | secondary |
| Unread, finished | the answer's first words (`lastWords`); nothing on a server that cannot quote it | label at 80% |
| Read, at rest | no line | |

## Time

The figure at the row's end is how long the agent has worked in the chat, every turn added together (`SessionRowTime`). Time between turns and time a question stood unanswered are not in it. The server counts it (`workedSeconds`, with `turnStartedAt` while a turn runs, on a row of `GET /sessions`; added to and never renamed) and the device adds the running turn's own clock, so a working row ticks between two listings. When the chat last moved is an ordinary fact of the last line and is always said as an age, "3h ago"; a chat at work leaves it out. A server that does not count yet leaves the column to that same "3h ago", so a bare figure is always work. A machine that stopped answering stops its rows' clocks at the moment it was last heard.

Every length of time in the app is written by `Elapsed` (Core), and which of its ways is used says what kind of time it is: `brief` "1h 05m" altogether, `running` "4m 05s" one piece of work, `stopwatch` "4:05" what is played or spoken, `age` "3h" since, `left` "2h 05m" until. A figure is cut, never rounded up, and its smaller unit has two digits. A client formats no time of its own; a widget's or a Live Activity's ticking clock is the system's, which reads as the stopwatch does. A turn's start is `StatusFacts.turnStart(in:)` everywhere.

## What the agent said

`lastWords` is one optional string on a listing row: the first sentence or so of the last answer of a turn that has closed, markdown stripped, cut at 200 characters. tailscode-server reads it from the transcript's tail when the file changes (the same pass that reads the model and whether the turn is closed), so a listing costs nothing more per request. It is absent while a turn is open and on a server that cannot say (an older bridge), where the row has no news line: the dot and the weight say unread, and the word "Finished" that stood in for the answer was cut (`docs/session-list-views.md`). The Kit carries it as `AgentSession.lastWords`.

## Sections

`ChatListSections` (Core) is `groupIntoSections` with RECENT split by `RecentBucket` on the device's calendar: today, yesterday, previous 7 days, previous 30 days, a month by name inside the current year, a year. Home's bands keep `groupIntoSections` and their own limits. A heading's facts are `SectionHeading`: its title, the total only for NEEDS YOU, WORKING and PENDING, and the count of unread rows elsewhere.

### Pending

When a computer runs out of memory its server ends the chat holding the most of it, and until 2026-12-29 that chat was pinned and waited for somebody to notice. It is PENDING now, between WORKING and PINNED: `AgentSession.pending` (`PendingWork`: since when, what it held, whether it goes on by itself) comes from the server, which picks the chats up one at a time once the machine has been quiet and has the room (`docs/recovery.md` in tailscode-server). A pending chat is not pinned. One the server has given up on is under NEEDS YOU, pinned as before, and says that it waits for the person.

The hourglass is Core's (`Hourglass`): the sand runs for as long as the chat will go on by itself, then the glass turns over. It is drawn on the heading, in the face's corner and on the chat's own card, by each client's own drawing of the same paths. It stands still with Reduce Motion on, for a chat that waits for the person, and whenever it is off screen. A row's menu and the card carry **Continue now** and **Let it go**.

## Mocks, and what looking at them changed

- **The ladder decided the dimming.** A (weight and dot only) left the rainbow on a read row as the brightest thing in the list. C (68% / 45%) found unread instantly and made the archive grey. B (84% / 62%) was the design until 2026-12-30: with every row in view read, nothing on the Mac said so, and the list looked unread. Read is 66% / 55% and unread is bold since then.
- **An unread answer gets two lines on the desktops too.** One line cut "Dark mode is in for Settings: every row reads from the pal…" at exactly the word that mattered. Unread rows are few; the second line is the payload.
- **Needs-you is as heavy as unread.** In the first pass a waiting row was regular weight under an amber heading and read as quieter than the unread row below it.
- **The failed line is red, not grey.** It was drawn in the unread ink and looked like an excerpt.
- **The phone keeps its gutter.** Dropping the tile on a read row and pulling the title left was tried on paper and rejected: the titles of one list would start at two edges. The tile was cleared instead, and is now the agent's face, dimmed (2026-12-20).
- **The list is about a fifth taller for the same chats.** Headings in time and three-line rows cost height; the titles gained the width the pills had.

## What the real clients changed

- **The last line sheds whole facts.** At a 240 pt Mac sidebar the first build cut the chip mid-word ("ult…"). Every client now holds every length the row can be said in (`SessionRowPlan`) and draws the longest that fits: the master's mark, saved, scheduled, when it last moved, the effort, the model, the agent and the machine go in that order, then the project is cut; the time worked never goes.
- **The last line is written tight.** Dense rows name an agent by its short brand (`ServerLabel.compactHosted`: "DeepSeek", "Gemini", "Copilot", "Claude", "omp") and drop a brand the model chip already begins with, so DeepSeek Harness on DeepSeek-V4.1-Flash reads "DeepSeek  V4.1-Flash" rather than repeating it. A project every row in the list shares is left off when the machine or agent already says where, as the server and agent already are; search, voice, tooltips and agent screens keep the full names.
- **A turn in flight is never weighted for being unread.** Its clock moves with every token, so it is unread for as long as it runs; weighting it weighted the whole WORKING section.
- **The phone's working words take the badge's tone.** A green tile over blue words read as two states.
- **Every row wears its agent's face (2026-12-20).** The Agents board's faces said which program and which house's model a chat runs on at a glance, where the rows said it only in the last line's small type. The face carries the identity and stays quiet; its badge corner carries the state, so the column still scans for what is doing something. A face's corners are cut out of its tile rather than painted in a ground colour, so it sits on a card, a list or the sidebar's glass alike.
- **The figure beside a phone heading is two thirds its size.** At the prominent heading's own size "1 new" read as part of the name.
- **Linux says pinned in a word.** A text client has no symbol set, and `⌃` after a title was a mark somebody had to learn; the clock glyph the list already used stays.
- **A heading never gives up its own letters.** The first GTK build let the count beside it take the width and drew "NEEDS Y…".

## Before the machines answer

The list opens on what the last launch saved, so what it may say until a machine has spoken is a rule of its own (2026-12-28, after a Mac opened with seven chats WORKING "for 15h" that had finished the day before, while the other machine was still starting up).

- **Nothing saved is at work.** `AgentSession.remembered` takes off every field that was true only while the server was saying it: the open turn and its clock, the agents out, the background work and the question. `SessionListCache` reads every chat back through it, on every client. A new field that can make a row live, waiting or ticking is added there, and `FleetListingTests` holds each sign to it.
- **Each machine is right as it answers.** The desktops ask all of them at once (`FleetListing.ask`) and fold each answer in as it lands (`FleetListing.folding`), so a sleeping machine holds back only its own chats. The phone does the same through each server's own stream.
- **Silence is bounded and is not slowness.** A machine has eight seconds to list and four more to say that it is there: one that is there is busy and keeps its rows as they are, one that is not is offline and keeps its rows as last seen. It vouches for nobody after that (`witnessedEntries` on the Mac), and a chat missing from the list is evidence that it is gone only for a machine that listed.
- **The wait is said.** A machine not heard a second and a half after the list opened is named over it, "Checking arch…", until it answers or is called unreachable.
- **A machine that left is gone first.** Its rows go before the others are asked, and an answer from it, or one older than what its machine has said since, is dropped (`FleetPasses`): the first answer to land would otherwise reopen a chat of the demo or the server that was just put away.
- A Mac window that comes back after longer than a poll asks at once instead of waiting for the next one.

## The list above the chats

MISSED on the desktops listed every notice `ActivityInbox` holds, and with rows saying their own news most of it was said twice, one line above the other. It is not removed, because it carries two things a row cannot: a question in a chat this device is not streaming, which a listing shows as merely working, and anything in a chat the list is not drawing (below its limit, filtered out, archived). So it holds only what the rows under it do not already say (`MissedActivity.unsaid`): a notice for a row that is drawn and unread, or drawn under NEEDS YOU, is left out, and the heading counts what is left. The phone never had the block.
