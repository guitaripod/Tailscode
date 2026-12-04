# One bridge

Asked for: one server on a machine instead of one per agent. Today Tailscode talks to three servers in three dialects (`opencode serve`, omp-bridge, claude-bridge). claude-bridge already hosts any ACP agent, so it can host opencode and Oh My Pi too, and then every client speaks one dialect to one port. This is the plan, what is proven, what is shipped and what is left. It is the home for this program: update it as steps land.

## 1. Why

| | Today | One bridge |
| --- | --- | --- |
| Servers on a machine | up to three (ports 4096, 4098, 4099), each installed, updated and secured apart | one (4098) |
| Client backends in CodingAgentKit | OpenCodeKit (7.6k lines, 4.2k of tests) and ClaudeCodeKit, plus per-agent branches in every client | one |
| Features | each built up to three times, parity kept by hand (`Parity.swift`) | built once in the bridge |
| What only the bridge has | shared queue, marks on every device, schedules, experts, push and Live Activities, chapters, work ledger, terminals, files, git | every agent gets all of it |
| First run | "which agent?" decides which of three install commands you paste | one command, then the agents found on the machine |
| Bridges to maintain | claude-bridge and omp-bridge (12.9k lines, a fork of the same service) | claude-bridge |

## 2. Is it possible: yes

Checked against the real agents on my machines on 2026-12-04, not from documentation.

**opencode 2.0.32 over ACP** (`opencode acp`): lists every session it holds (572 in 0.07 s, the same `ses_…` ids as its HTTP API), replays a session's history (`session/load`, a 1.1 MB chat in 0.9 s), resumes, forks, deletes, cancels, takes images, switches model (46), effort and mode (build, plan), reports usage and cost, lists 32 slash commands, runs `/compact`, reports subagent sessions (`opencode/child-session-updates`), and asks questions as ACP elicitations when the client declares `elicitation.form`. Reading a chat does not change its date. Not in ACP: revert, session diff, rename. `opencode api <operation>` reaches the same HTTP operations through the CLI, which covers them.

**Oh My Pi 18.18.6 over ACP** (`omp acp`): lists, loads, resumes, forks, closes; model (144), thinking level, mode (default, plan); 156 commands; asks permission with allow once, allow always, reject once, reject always; sends plans and real diffs; steering through `_session/steering`; usage through `_omp/usage`; compaction notices; questions and plan approval as elicitations. No delete.

**What Oh My Pi's ACP history gets wrong**, found by running it against my real chats: opening a chat appends a `session_exit` row to its transcript (so its file date, which ACP reports as the chat's date, moves every time anything reads it); replayed messages get a random id on every reading; nothing is dated; and only what the model still carries is replayed, so everything before a compaction is missing. omp-bridge solved all four long ago by reading the transcript file. The bridge does the same (`OmpLibrary`), and uses ACP only to run turns.

**Verdict:** every capability of both direct paths has a road through the bridge. Three capability flags are behind on the bridge backend today (diffs, permission cards, revert); everything else it has or exceeds.

## 3. Architecture

```
Tailscode (iOS, Mac, Linux)
        │  one wire protocol, one port
        ▼
claude-bridge
  SessionStore ── marks, queue, chapters, schedules, push, files, git, terminals
  ├─ ClaudeRunner ............ Claude Code, native (stream-json)
  └─ AgentService ............ any ACP agent: opencode, Oh My Pi, Hermes, Antigravity, …
       ├─ AcpConnection + AcpTranslator ── turns, in the shape a Claude turn has
       └─ AgentConversations ── the chats an agent holds itself
            ├─ AcpLibrary   session/list + session/load (opencode, any ACP agent)
            └─ OmpLibrary   Oh My Pi's transcripts, read-only
```

Rules that keep it one thing:

- **The agent's id is the chat's id.** A chat found in an agent's own list keeps the id the agent gave it (`ses_…` for opencode, the session UUID for Oh My Pi). A pin, a bookmark or a read mark a device made against that id while it talked to opencode directly still names the same chat through the bridge. No id mapping for opencode. omp-bridge gave a chat an id of its own once somebody opened it; those are former ids, and the bridge answers which chat each was (`GET /agents/omp/former-ids`). Listing under omp-bridge's ids instead was the first plan and was dropped: a chat omp-bridge adopts later would have changed its id under an app already showing it, and every id would have changed again the day `~/.omp-bridge` was removed.
- **The bridge finds these chats, it does not own them.** Listed only while an app that shows them is looking; a history is read when a chat is opened and again only when the agent's copy moved.
- **One session, two doors.** Sending into a found chat resumes the agent's own session, so the terminal and the app carry on one conversation. A turn taken elsewhere is merged in after what the bridge holds; nothing it holds is rewritten.
- **Old apps see nothing new.** A client declares `X-Client-Features: agent-sessions` to be shown these chats. Without it the bridge answers exactly as before, so a build that still lists opencode directly never shows a chat twice.
- **Agent-specific code is a library, never a branch.** `AgentLibrary` is the one seam: ACP by default, a reader of the agent's own files when those say more than the agent does.

## 4. Every user, whatever they run today

The app does the move (`BridgeMove` in TailscodeCore, one engine for the three clients); nobody is asked to reconfigure anything. An entry is given up only once the bridge is seen to list the chats that entry lists, so a move that cannot finish changes nothing and says why. The old server is never stopped.

| What they have | What happens |
| --- | --- |
| claude-bridge only | Nothing to do. Their bridge updates itself; opencode and Oh My Pi on that machine are found and offered under Agents. |
| claude-bridge and `opencode serve` on one machine (my setup) | The app sees both profiles resolve to one machine (`MachineAddresses.relation`; while that cannot be told, nothing is folded), adds opencode as an agent on the bridge, moves what the device kept under the opencode profile onto the bridge profile (`DeviceShelves.rehome`: pins, the archive, saved chats, read marks, drafts, queued and held messages, starred folders, the model and level of each chat) and retires the opencode profile. Chat ids are the same, so every mark carries over. Nothing is asked; one card says it happened. |
| An agent's own server saved, and a bridge on that machine nobody saved | The bridge answers on its port without a password (the tailnet vouches for the device): the saved entry becomes the bridge's in place, same id and name, and nothing is asked. It wants a password this device does not hold: one card with the line that prints its pairing link (`claude-bridge pair`), and opening that link moves the entry instead of adding a second server. |
| claude-bridge and omp-bridge on one machine | Same, with one extra step in the bridge: it reads `~/.omp-bridge` and takes over what the transcripts do not say, the name each chat had, the chats deleted there and the person's marks, into the ids Oh My Pi gave the chats, and keeps it in its own state. The app moves what it kept under an omp-bridge id (a draft) through the former ids. Both servers may run side by side while another device still talks to the old one: marks are merged, the later decision wins. |
| omp-bridge only, or `opencode serve` only | One card, Move: the app installs the bridge on that machine itself, through the terminal the server it already talks to holds (the Kit's `TerminalHostingBackend`, which exists for omp-bridge and for opencode 2), reads the pairing link the installer prints and switches the profile. One mechanism for both. A server that lends no terminal (opencode 1) gets the one command on the card and I ran it. Not now keeps the offer away for two weeks and leaves it in that server's settings. Until it has run, and for any device still on an old app, the direct connection keeps working: the old server is left running. Dropped from the first plan: the bridge serving omp-bridge's port and a last omp-bridge release that swaps itself out. An old app on that port would have met a different server, and answering it as omp-bridge would have meant keeping omp-bridge's whole dialect alive inside the bridge. |
| A machine with no Claude Code | The bridge starts chats on its first ready agent, says `claudeInstalled: false`, and its installer asks for an agent only where the computer has none. |
| New user | One command installs the bridge; the app shows the agents it found. No "which agent?" question. |

## 5. Steps

| # | Step | State |
| --- | --- | --- |
| 1 | Bridge lists, opens, continues, merges, forks and deletes the agents' own chats; Oh My Pi recipe; `OmpLibrary` | **Shipped, claude-bridge 1.45.0** (2026-12-04). 21 new tests; verified live against my real opencode (571 chats) and Oh My Pi (332 chats) stores |
| 2 | Kit: the `agent-sessions` feature name, `agentSessions` from status, `imported` on rows | **Shipped, CodingAgentKit 0.79.0** (2026-12-04). The apps declare the feature in step 5, when they stop listing opencode directly |
| 3 | Bridge parity for agent turns | **Mostly shipped.** claude-bridge 1.46.0: an agent's question is an `AskUserQuestion` card the turn ends on and the next message answers it (works with every app version); opencode's requests for leave are permission cards for an app that declares `permissions` (Oh My Pi and old apps are given leave as before); late tool inputs; subagent output kept out of the parent; modes (plan, build) listed and chosen with a message; an agent's slash commands (`GET /agents/:id/commands`). 1.47.0: usage and cost on the conversation, the context reading, compaction card and seam with the agent's summary. CodingAgentKit 0.80.0 reads all of it (permission cards through the engine the clients already draw from, `availableCommands(directory:agentID:)`, `MachineAgent.modes`, `SendPrompt.agent` as the mode). Verified live against opencode 2.0.32 on the mac and Oh My Pi 18.18.6 on arch. claude-bridge 1.49.0 and CodingAgentKit 0.84.0: Undo from here on a hosted opencode chat, so the move takes nothing away from somebody who reached opencode through its own server. ACP has no word for it, so the bridge asks opencode's own API (`opencode api --standalone`, one seam, `AgentRewinder`, chosen by the agent's recipe), keeps the standing revert on the conversation, drops what was set aside on the next message as opencode does, and says of each conversation whether it can be wound back (`canRevert`), which is what the clients now ask (`ConversationState.canRevert`) where they used to ask the server. Verified live on the mac: files put back and restored, a second revert further back, the next message making it final on both sides, an undo made in opencode itself followed within seconds. Session diff is not carried over because no client ever read it. **Left:** Oh My Pi steering as the queue (a message sent mid-turn waits its turn through the bridge, where omp-bridge steered with it), rename written back to the agent, the Live Activity saying "needs you" while a permission is held, subagent detail |
| 4 | Bridge takes over omp-bridge; a machine without Claude Code | **Shipped, claude-bridge 1.48.0** (2026-12-04). `OmpBridgeLedger` reads omp-bridge's state, `OmpTakeover` keeps names, deleted chats and former ids, marks are merged into the bridge's own; `claudeInstalled` and the stand-in model. 21 new tests, 693 in all pass on Linux. Verified live against arch's real omp-bridge store: 287 chats listed (332 before, the 45 deleted ones no longer come back), 284 former ids, every read mark carried, 2 unread as in omp-bridge |
| 5 | Clients: fold direct profiles into the bridge on the same machine, one-tap install for opencode-only machines, new first run | **On master** (2026-12-04), in the next release of each client. `BridgeMove`, `BridgeMoveDesk`, `ChatRehoming` and `AgentChatsGate` in Core; one card on every client (Home on iPhone and iPad, the sidebar on the Mac, a toast and a dialog on Linux) and the offer again in the server's own settings; first run asks nothing and rests on the one install command, then reads the machine's agents (`docs/setup.md`). 141 tests over scripted servers, and every road run live on scratch servers beside my real stores: opencode 2.0.32 on the mac (577 chats: folded into a saved bridge, taken by a pairing link, and installed through opencode's own terminal with the link read back) and Oh My Pi on arch against the real omp-bridge (287 chats, omp-bridge's ids followed to Oh My Pi's: folded and taken by a link). A pin and a draft made under the old server were found under the bridge each time |
| 6 | Delete: OpenCodeKit, the omp branches, `MarkKeepers`, omp-bridge; rename ClaudeCodeKit and `ClaudeCodeBackend` to what they are (the bridge client) | |
| 7 | Public names: claude-bridge hosts three agents and more. Renaming the binary, its service label and `~/.claude-bridge` is a decision of its own and needs a migration that cannot strand a machine | open |

## 6. Tests for every path

Each row of §4 is a test with a real bridge and a scripted agent (`Tests/BridgeTests/Fixtures/fake-acp-library.py` is an ACP agent whose library is a file the test writes), plus one live pass on my machines before a release:

- listed across pages, deleted elsewhere, proof sessions hidden
- opened as the messages a live turn would have left
- continued on the agent's own session
- a turn taken elsewhere merged in, turns taken here kept
- forked on the agent's own session; deleted in the agent's store or hidden
- Oh My Pi: listed from transcripts, exit rows move nothing, ids and times kept, compaction seams, failed answers, cut-off calls, live calls, a conversation moved to a new file is one chat and is resumed on its newest copy
- old app (no feature): 0 rows, 404 on an agent chat, fork refused, stream positions unbroken

Written with step 4 (`OmpTakeoverTests`, `NoClaudeMachineTests`, `scripts/test-install.sh`): names and former ids, deleted chats, marks under either id, a chosen name against Oh My Pi's own, two of omp-bridge's chats that are one conversation, omp-bridge's files removed afterwards, a ledger that cannot be read, a bridge restarted after omp-bridge is gone, a mark made here against an older one from there, a machine without Claude Code with a ready agent, with none and with Claude.

Written with the revert of step 3: in claude-bridge `RevertTests` (11: a revert standing, restored, made final by the next message, replaced by one further back, every refusal, a turn holding the conversation, a message sent while the agent is still winding back, a revert settled in the agent's own terminal, a clear, the wire), `AgentPromptMatchTests` (7: the person's message found in the agent's record by name, by time and words, through the bridge's own words around it, and never taken for a later one that says the same), `OpencodeRewinderTests` (7: paging, staging, restoring, refusals in opencode's words, a copy too old to answer) and `ChapterCutTests` (3); in CodingAgentKit `BridgeRevertTests` (5) and two more in `RevertTests` (a server that speaks of each conversation is taken at its word).

Written with step 5, in TailscodeCore: `BridgeMoveTests` (30: every row of §4 over `MockBackend` profiles, and what must never happen on any of them: a chat listed twice, an entry given up before the bridge shows its chats, a pin or a draft left behind), `ChatRehomingTests` (14: each thing a device keeps, under either id), the first run's four suites (94) and `LiveBridgeMoveTests`, which runs three roads against real servers named by the environment (`TAILSCODE_LIVE_MOVE=fold|install|link`; its header has the line). Every card and every first-run state draws from fixtures on each client (`BridgeMoveFixtures`, `FirstRunFixtures`) and was looked at on an iPhone XS, an iPhone Air, an iPad Pro in landscape, an iPad mini upright, the Mac and Linux.

## 7. Known edges

- **A revert begun in opencode's own terminal** (`/undo` there) is not shown in the app until the next message makes it final: the bridge follows a revert it made itself, and learns of one made elsewhere only as messages that went away. The conversation still ends up the same on both sides.
- **A message that never reached the agent is no revert point.** An answer to a question card, or a message whose turn was refused before it began, has no record in opencode, and the bridge says so in words and asks for the message before or after it.
- **A fork made while a revert stands** carries every message, set aside or not, and the files as the revert left them.
- **Oh My Pi moves a conversation to a new file** when two of its processes hold it (the app through the bridge and the terminal). The bridge shows one chat and resumes the newest copy, but a turn sent from the copy that did not move is not in the other's memory. Rare (1 of my 375 chats). Letting go of an idle Oh My Pi session sooner would make it rarer.
- **Oh My Pi cannot delete over ACP.** Deleting hides the chat in the bridge; the transcript stays on disk.
- **Upstream, worth a PR to oh-my-pi:** ACP `session/list` should date a chat by its last conversation row and carry the first prompt, and a replay should keep entry ids and timestamps. With those the bridge could drop `OmpLibrary`.
- **Not carried over from omp-bridge:** a message still queued behind a turn, chapters (the bridge makes its own when a chat is opened) and schedules (none exist on my machines; a person who has one makes it again on the bridge).
- **The old server stays** on a machine the app moved, until somebody removes it: another device may still be on an app that talks to it. Removing it is a line in the machine's settings once step 6 lands.
- **A chat open during the move:** a pane or screen showing a chat whose server entry went, or whose id changed (Oh My Pi under an omp-bridge id), is reopened on the chat as it is listed now. One that kept both its entry and its id (an entry changed in place) stays on the connection it has until it is next opened.
- **Where a turn was left to be resumed** (`ResumeStore`) is not moved: a turn cut off on the old server just before the move is not picked up again on the bridge.
- **A device the tailnet does not vouch for** (a shared node): the link the app reads through the terminal always carries the bridge's password (`BridgeMoveCommands.installAndPair` asks for it), so the move works there too. A link the person prints themselves (`claude-bridge pair`) carries it only when the machine does not trust its tailnet, and such a device is then asked for the password as on any first connection.
- **An agent the bridge cannot find** (installed where the bridge's service does not look) keeps its own server and its entry, and the card says the new server did not find it.
- **The bridge's list of an agent's chats is read on a cadence**, so a chat made in the agent's own terminal seconds before the move can be missing from the bridge's first listing. The move asks for 80 % of the newest 40, and the list catches up while an app is looking.
- **Tool cards:** a turn run through ACP names tools the way Claude Code does (`Bash`, `Edit`); an Oh My Pi chat read from its transcript keeps Oh My Pi's own names (`bash`, `edit`), which the clients already draw. Both render; normalising the transcript side in the bridge is a later cleanup.
