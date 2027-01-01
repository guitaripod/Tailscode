# Swarm: @ a model, the chat's model leads

What was asked: t3code lets you @-mention models from different harnesses and subscriptions in a prompt, so one model can run multi-step swarms where the models check each other's work, clean up and optimise, and local models take the tasks that are expensive or get refused. Tailscode should have this and do it better, with attention to the small UX and functionality details. The doc follows the same order as the other design docs: **look** (§1), **design** (§2 to §9, mocks in `docs/model-swarm-mocks/`), **contracts** (§10), **implement** (§12).

A chip that opens the message is no peer since 29 December 2026: that model answers the person itself, in the chat (`docs/guests.md`). This doc is about a chip further into the sentence.

The words used throughout: the chat's own model is the **lead**. A model the person @-mentions is a **peer**. One piece of work the lead gives a peer is a **run**.

## 1. What I looked at

### t3code (master, nightly 0.1.17, 2026-12-17)

- **Mentions are text.** Picking an @ model writes `model:<providerInstanceId>/<modelSlug>` into the prompt and the editor draws it as a chip. The server never parses the mention; the lead model reads it. Typed words must start a word of the model's name, the query needs at least 2 letters, at most 8 rows show, and threads and files share the same list (`packages/client-runtime/src/composerModelMentions.ts`).
- **Spawning goes through MCP tools the server gives every harness** (`apps/server/src/mcp/toolkits/orchestrator/tools.ts`):
  - `orchestrator_capabilities`: the lead is told to call this once per thread, and every transcript shows "Checked orchestration capabilities".
  - `delegate_task{task, target, role, isolation: shared|worktree, mode: async|wait, runtimeMode, …}`
  - `task_status`, `task_cancel`, `t3_thread_send`, `t3_thread_wait` (45 s at most), `t3_thread_read`
  - The child gets only `task`, never the parent's history.
- **The default is async with a wake.** A still-running result tells the lead "do not wait on it or poll it, end your turn". When a child finishes, the server puts a synthetic user message on the parent, which starts a wake run.
- **Children can run on other machines** (`target.environmentId`, `apps/server/src/peer/RemoteDelegation.ts`).
- **The UI:**
  - an inline subagent row with elapsed time
  - a subagents panel with Needs approval and Needs input, and Stop subagent and Stop entire workflow
  - a child pane headed "Subagent of …" with its own composer
- **No per-child token or cost appears anywhere.**
- **Its open issues are the design brief for this doc.** Each of them has an answer below:

| t3code issue | What goes wrong |
|---|---|
| #46329 | Stop on a Claude thread silently kills its children |
| #46843 | Deleting a parent orphans its children |
| #42054, #50610 | Status dots disagree with the real state; finished children stay blue |
| #31344 | A cross-model child runs at the wrong effort |
| #54632 | A remote child ignores the parent's Full access |
| #58127 | Reusing a forked child wakes the wrong parent |
| #49749 | The agent moves the thread instead of delegating |
| #34706 | A mixed fan-out runs one at a time |
| #57873 | Active delegates vanish from the UI |
| #43713 | A wake reply does not show until the next message |
| #15992 | Children can use models hidden in settings |
| #53509 | Agents mis-copy task ids, leaving dead thread links |
| #49419 | Results reach Pi as the user steering |
| #39314 | The "don't poll" rule is over-applied, so the lead won't read a child even when asked |
| #52497 | Storage blows up (40 GB sqlite) |

### Oh My Pi (18.18.6)

The `task` tool takes a model per call only when `task.perCallModel` is on, and only from an allow-list. Every child is omp itself, on the same machine: it cannot spawn on another harness or another machine.

### Tailscode today

Most of the parts exist. What does not exist is a way for one model to hand work to another.

- **The party** (`docs/model-party.md`): six slots, each a model at a level with an optional name and a home server (`PartySlot.home`). It is the person's shortlist on every client.
- **Carry** (`docs/model-carry.md`): a conversation travels as a brief built on the device, prose only. Its tag rides after the person's words and is folded away by every client.
- **Native subagents** draw as a `SubagentCard` at their spawning tool call (`SubagentSummary` over the hub's `agents` event), and a wide fan-out collapses behind `SubagentGroup`. They are never chats of their own.
- **The Agents board** nests the agents doing work under their session, across machines.
- **Delegate** tries a packet in an isolated worktree, judges it with a verifier, and applies it unstaged.
- **Masters** append a brief to the system prompt.
- **The bridge:**
  - It starts Claude Code with a fixed command line that has no `--mcp-config` (`ClaudeProcess.arguments`).
  - It opens every ACP agent (opencode, Oh My Pi, Codex, registry agents) with `mcpServers: []` (`AcpConnection`).
  - It already starts a turn on the person's behalf when background work returns, carrying a `notice` that clients draw as a note, never as a prompt.
  - It admits tailnet peers by `tailscale whois`.
- **`@` finds files only** (`docs/input.md` §4.3).

## 2. Principles

1. **A mention is a chip, never a guess.** What the person picked is what runs: the model, the door, the machine and the level. The roster is the allow-list. A peer that is not mentioned cannot be called (this is the answer to #15992).
2. **Peers are real chats on their own machines.** They have their own transcript and composer, and they show up in the list nested under the lead. A native subagent stays a card, as before.
3. **The person answers for the person.** A peer's approval or question goes to the person, never to the lead.
4. **Changes travel as patches and land only when the lead applies them.** They are applied unstaged and never committed. A Check peer sees every change before the lead does.
5. **Every state is the server's truth, drawn from one vocabulary** (`ActivityKind`). Motion means work, stillness means settled (the answer to #42054 and #50610).
6. **Spend shows while it is spent**, per peer and summed, as an estimate (`Money.estimate`).
7. **Nothing does more than it said.** Stop says what it stops, deleting says what it deletes, and nothing runs at a level, machine or permission other than the one shown.

## 3. Composer

### 3.1 `@` finds a model (mock 1)

The `@` list gains two sections. Files keep everything they have today.

- **`@` alone** opens:
  1. **Party**: the filled slots as one row of its makers' creatures with their names and machines. A hollow slot is not drawn, and an empty party leaves the row out.
  2. *In this change*.
  3. *Files*.
- **Letters** open:
  1. **Models**: up to four rows.
  2. **Files**: as today.
- **How a model matches:** letters match a slot's name or a model's badge word (`ModelBadge.word`) at the start of a word, never mid-word, ranked with `FuzzyRank`'s five tiers, with a hyphen read as a space on either side ("GLM-5.3" answers "glm 5.3"). Slots come first, then every ready model on every server this device holds — then, before the letters' own fit, the model the chat already runs and every other row through the door it already runs: a bare name means the model in hand, never another door that spells the same name through a different bill (`docs/model-switcher.md` §7).
- **The Models section appears only while letters match a model.** `@MainActor` still finds nothing, and `@Assets` still finds the folder.
- **A row** is its maker's creature, the title (the slot's name or the model's word), and a second line of model, door, agent and machine. A slot row says `slot n` at its trailing edge. The same model through two doors is two rows, because they are two accounts (as in the party).
- **A server whose bridge cannot take calls** (it lacks the `peers` feature) keeps its rows, dimmed, with the second line "arch's server needs 1.72 to take calls". Choosing one does nothing but shake.
- **A chat whose own bridge cannot lead** shows the Models section with a single dimmed row: "This chat's server needs 1.72 to lead others".
- **A chat with no project** still gets models (Ask peers need no folder). It has no Files section, as today.
- **Keys on the desktops:** `@` then letters, ↑ and ↓ to move, Tab or Return to choose. ⌃⌥⇧1 to ⌃⌥⇧6 insert party slot n as a chip. (⌃⌥1 to ⌃⌥6 already *take* slot n as the chat's model, so these keys add Shift.)

### 3.2 The chip (mock 2)

- **Choosing a model writes one chip and a space.** The chip is an atomic token: an `NSTextAttachment` on Apple platforms, a `GtkTextChildAnchor` on Linux.
- **What the chip says:** the house dot and the name, the machine in small type when it is not the lead's machine, and `×n` for copies.
- **Backspace works like Mail's recipient tokens:** the first press selects the chip (an accent ring), the second removes it. The caret never lands inside a chip.
- **A tap or click (Return on a selected chip) opens its menu:**
  - **Role**: Work (the default), Ask or Check. A line under the control says what the role means (§5.1).
  - **Level**: the model's own levels, starting at the slot's.
  - **Copies**: 1 to 4. Each copy is its own run and chat, named "Qwen 1", "Qwen 2".
  - **Runs on**: the servers that run this model through this door, as the party card's menu lists them.
  - **Remove**.
- **The lead's own model can be mentioned.** It is another instance and its chip reads "another Opus".
- **Mentioning the same model twice is one chip.** The second mention adds a copy and flashes the first chip.
- **The handle the lead reads** is the chip's name in lower case with spaces as hyphens (`astra`, `qwen-2`). Two different models with one name get the machine appended (`opus-arch`). Handles are words the person sees, never ids (the answer to #53509).
- **Drafts keep chips.** A draft is saved as its text with the `<peers>` block (§4.1), and loading it turns the block back into chips (`PeerMark.undraft`, as `PasteFold.undraft` does for pastes).
- **Dictation** never creates a chip. A spoken "at Astra" stays words.

### 3.3 The line (mock 2)

While the box holds a chip, at most three lines of 16 pt tertiary text sit above the field. Each line names a consequence, and each is drawn only when it is true:

| Line | When |
|---|---|
| ◆ **Opus** leads · **Astra** and 2 **Qwen** on arch, **Neon** here | always |
| ✓ Neon checks every change before Opus applies it | a Check peer and at least one Work peer |
| ⇢ Your 3 uncommitted files go with them to arch | a Work peer on another machine and a dirty tree |
| ⚠ arch has no copy of this project: Astra can only answer | a peer on a machine where §6.2 finds no checkout. The chip's role turns to Ask. |
| ◌ arch doesn't answer: Astra waits up to 10 minutes for it | that server is away |
| ✕ Neon is not signed in on macbook | that agent's state is not `ready`. The chip strikes through and sending is refused until it is removed. |

Send keeps its faces (`SendFace`). With chips, the field's placeholder for the next message reads "Message Opus" so it stays clear who receives the words.

### 3.4 Sending

- **The send passes `SteerGate` like any send.** Peers are part of that send and need no gate of their own. A free copy can watch peers work, and the Allow on a peer's approval is gated like any approval.
- **A message sent while the lead is running is queued as today.** Its roster joins when the message is taken off the queue.
- **The sent bubble shows the chips, never the tag** (`PeerMark.split`).

## 4. What the lead is told

### 4.1 The roster rides in the message

The bridge writes the roster after the person's words. Older clients and the transcript both read the message as a whole, and titles read its first line.

```
Have @astra build the level loader, @qwen write its tests, @neon check both

<peers lead="Opus 4.8" machine="macbook">
@astra: GPT-6.3 Astra via Codex on arch, level high, role work, folder ~/Dev/iOS/Mushroom (tree carried)
@qwen-1, @qwen-2: Qwen 3.6 35B via Oh My Pi on arch, local, level medium, role work, folder ~/Dev/iOS/Mushroom (tree carried)
@neon: Gemini 4 Neon via opencode on macbook, level medium, role check, folder ~/Dev/ios/Mushroom (read-only)
You lead. Hand each peer a self-contained task with the tailscode peer tools; peers do not see this conversation unless you carry it. Start runs that do not depend on each other together. Apply a change only after you have read it.
</peers>
```

- **The client sends structured data and the bridge writes the text.** The client sends the roster in `SendRequest.peers` (§10). The bridge checks every entry, stores it on the session as its roster, and writes the block. The client never writes the block itself, so an old bridge never receives a roster it cannot honour.
- **An `@` is for the message it stands in** (2027-01-02; until then it lasted for the conversation, and a lead went on handing work to a peer the person had named once). The block lists only the peers this message names, `peer_start` refuses anybody else, and the check peers of a run are the ones its own message named. A peer is also named by saying its name in words ("ask Opus again"). The roster itself is kept, so the runs a peer already has can still be read, answered, stopped and applied.
- **There is no capability call.** Everything the lead needs is in the block, so no turn opens with "Checked orchestration capabilities".

### 4.2 The tools

The bridge serves one MCP server, `tailscode`, to every agent it starts. For Claude Code that is `--mcp-config` with a stdio entry. For ACP agents it is the `mcpServers` list of `session/new`, `session/load` and `session/fork`, which every ACP agent must accept as stdio. The server is the bridge's own binary in a mode (`tailscode-server peers-mcp --session <id> --token <per-session>`), so there is nothing extra to install. It speaks to the bridge over its local socket. An agent session with no roster is offered no tools, so a chat that never mentioned anyone pays nothing in context.

| Tool | Arguments | Answer |
|---|---|---|
| `peer_start` | `runs: [{peer, task, title?, files?: [path], carry?: bool, reply?: "short"\|"full"}]` | each run's `run` handle (`astra#1`), its state, and the line *"Results come back to you as a notice when each run settles; you may end your turn."* |
| `peer_wait` | `runs?: [handle]`, `seconds ≤ 50` | the runs that settled, with results. The rest come back with state and step. |
| `peer_read` | `run`, `from?: n` | the peer's transcript as prose and steps, a page at a time |
| `peer_send` | `run`, `message` | continues **the same** peer chat, which keeps its context (for example "fix what Neon found") |
| `peer_stop` | `run` | stopped, with whatever the peer had handed in |
| `peer_apply` | `run`, `paths?: [path]` | applied, or conflicts per file. Unstaged, never committed. Refused while the run is still under check. |

The details:

- **`peer_start` takes a list,** so a fan-out starts in parallel in one call (the answer to #34706).
- **A run handle is the peer's handle plus a counter** (`astra#2`), and it belongs to one lead session. A handle from another session is refused, so the wrong parent can never be woken (the answer to #58127).
- **There is no tool that moves the conversation,** because moving is the person's act (Continue on…). The answer to #49749.
- **`carry: true` attaches the lead's conversation** as the carry brief (`ConversationBrief`: prose only, budgeted to the peer's window). Without it the peer gets the task, the files named and a header (§5.3).
- **A result** carries:
  - `summary`: the peer's last answer, at most 4k tokens. The rest is available through `peer_read`.
  - `patch`: `{files: [{path, added, removed}], applies: clean|conflicts}`
  - `checks`: `[{peer, verdict: pass|concerns|fail, notes}]`
  - `spend`: `{tokens, estimate}`
  - `ran`: `{model, level, machine}`, so a model that was substituted is said, never hidden.
- **Reading is never discouraged.** The tool text says results arrive by themselves, never "do not read" (the answer to #39314).
- **The limits:**
  - A lead has at most six live runs, the size of the party. A seventh is refused with that sentence.
  - Peers get no peer tools, so the depth is 1. A peer that mentions a model is ignored.
  - A run idle for 60 minutes is stopped and reported as such.

### 4.3 Waking the lead (mock 4)

- **The lead may end its turn while runs are going.** When runs settle and the lead is idle, the bridge waits 20 seconds for siblings to finish, then starts one lead turn. That turn carries a `notice` ("Astra, both Qwens and Neon finished") and the settled results as the turn's input. This is the same road background work already uses to come back (`ChatMessage.reportsWorkBack`).
- **Clients draw the notice as a note, never as the person's words** (the answer to #49419). The turn streams like any other turn, live on every client (the answer to #43713).
- **A message the person sends while results wait carries them.** A queued wake is folded into the next turn and never started separately.
- **A lead that was stopped is not woken.** Its results wait in the ledger until the person next sends something.

## 5. Where and how a peer runs

### 5.1 Roles

| Role | May change files | Where it works | What comes back |
|---|---|---|---|
| **Work** | yes | its own git worktree (§6) | answer and patch |
| **Ask** | no | the project folder, read-only where the agent can be held to it (Claude: `--permission-mode plan` and `--disallowedTools Edit,Write,NotebookEdit`; ACP: the agent's `plan` mode when it offers one), and otherwise a worktree that is thrown away | answer |
| **Check** | no | a worktree of the lead's tree with the change applied | a verdict, `pass`, `concerns` or `fail`, with notes and file:line references |

A Check peer is run by the bridge, not by the lead's judgement. Every Work patch goes to every Check peer in the roster before the lead sees the result. The verdicts ride on the result, and `peer_apply` waits for them, so cross-model checking is the protocol and not a request in a prompt. With two Check peers, both must finish. A Check run that fails or is stopped leaves the verdict missing, and the result says so; the lead may then apply.

### 5.2 Level, model and permission

- **A peer runs at exactly the chip's level.** A level the agent does not offer is refused before send, on the chip ("Astra has no xhigh on Codex"), never quietly lowered (the answer to #31344).
- **A peer gets the lead's permission mode, never a higher one.** The mode is printed on the peer chat's header (the answer to #54632). Bypass is carried only when the lead's chat runs in bypass.
- **`ran` names what answered.** When a provider substitutes a model, the card says "answered by …" in the warning tone.

### 5.3 What a peer is given

The first message of a peer chat is the lead's task, drawn as a grey bubble (mock 5), never as the person's blue one. A header the bridge writes rides with it:

```
<peer-task lead="Opus 4.8" chat="Mushroom game" machine="macbook" role="work" run="astra#1">
You are working for another model. Your folder is a worktree made for this task; what you change is handed back as a patch.
</peer-task>
```

- **The tag is folded by `PeerMark`** like `<peers>`, and it is added to, never renamed.
- **The peer chat's title is the task's first line,** cut at 40 characters.

### 5.4 Approvals and questions

- **A peer's approval appears in three places:** on its card in the lead's chat (the whole command, Deny and Allow, as the board shows it), on the Agents board, and as a push notification titled "Astra on arch asks to run …".
- **The lead never sees an approval as a tool result,** and it has no tool to answer one.
- **A peer's question** (Claude `AskUserQuestion`) shows on the card as "Astra asks you" and opens the peer chat. That chat is the question's only road (the existing rule).
- **A run that waits on the person is not timed out** while it waits.

## 6. Code between machines

### 6.1 Same machine

- **A Work run gets a worktree** at `~/.tailscode-server/peers/<run>`, outside the project, so it never shows as an untracked folder or wakes a file watcher. It is made from the lead's `HEAD`, and the lead's uncommitted diff is applied on top, so the peer starts from exactly what the lead sees.
- **When the run settles,** the patch is taken with `git diff` against that starting point, untracked new files included, and the worktree is removed.
- **No worktree outlives its run.** `peer_send` to a settled run makes a fresh worktree from the same base with the patch applied.

### 6.2 Another machine

- **Finding the project.** The peer's bridge looks for a checkout of the same repository: the same `origin` URL, normalised (ssh and https, a `.git` suffix, letter case). It searches the folders its chats have used, then `~/Dev` and the home folder two levels down (`GET /peers/folder?remote=…`). Case differences between machines (`ios` and `iOS`) are expected and fine.
- **Carrying the tree.** The lead's bridge sends the `HEAD` commit and the uncommitted diff.
  - The peer's bridge fetches `origin`. If it still lacks the commit, the lead's bridge sends a `git bundle` of `origin/<branch>..HEAD`.
  - The diff carries untracked files up to 1 MB each and 20 MB in all.
  - It never carries files that look like secrets: `.env*`, `*.pem`, `*.p12`, `*.key`, `id_*`, and what `.gitignore` ignores. The ⇢ line (§3.3) counts what goes.
- **No checkout there.** Before send, the chip's role turns to Ask and the line says so. The person can open the chip's menu and choose Runs on another machine instead.
- **The patch comes back** to the lead's bridge as bytes, stored in the run ledger. `peer_apply` applies it with `git apply --3way` to the lead's working tree.

### 6.3 Applying

- **`peer_apply` refuses a file that has changed since the run started** unless the 3-way merge is clean. It answers with the conflicting hunks so the lead can do the work itself.
- **The card says what happened:** "Applied by Opus", "Applied 3 of 4 files", "Not applied" or "Conflicts in LevelLoader.swift".
- **Nothing is committed, ever.** The lead may commit later as it would any edit.

## 7. In the lead's chat

### 7.1 The peer card (mock 3)

The card sits at the call that began the run, as `SubagentCard` does. It keeps one height while it works, so the transcript does not jump.

- **Which call that was** is read from what the call answered (`opus#1 started on arch (work).` as its opening lines), and the tool's name only says it before there is an answer. Oh My Pi reaches its tools through its own `write`, so its `peer_start` arrives under another name (`PeerSeat.begun`).
- **A run no call names** stands at the end of the turn it began in, over the next message of the person's (`PeerSeating.beforePrompt`), so nothing said later has it underneath. It stays after the last message only while its turn is the newest or while it waits for the person, and one that ended before the loaded page began is on the page that holds it.

- **Header:** its maker's creature (breathing while it works, still when settled, as `ActivityMotion` says), the name, the machine, the role tag, the elapsed time, the spend (`free` for a local model), and a ■ that stops this run alone.
- **While working:** one line for the current step in plain words (`AgentFacts`, the board's reading, never a raw tool name), and, when the peer keeps a todo list, a progress bar in its house tint with "3 of 7 · current todo".
- **Needs you:** a ring in the needs-you tone, the whole command, Deny and Allow. "waits for you" replaces the time.
- **Waiting:** a Check peer before any change has arrived, or a peer whose machine is away ("Waiting for arch · 2:10 of 10:00").
- **Settled:** one flat line with no card around it (`PeerReading.isLine`): the creature, the name, what came of it, and the time. The machine is named only when it is not this chat's own, and the role is not named.
  - what came of it is the first sentence of the words the run closed on, as plain words, cut to the line
  - under it, only for a run that has one, the patch line: `+212 −18 · 4 files`, each check's verdict as a chip, and the apply state
  - pressed, it is the card again: the role, the machine, the headline whole, the steps, the files, and **Open chat**
- **Failed:** the same line in the danger tone with the reason, said as words: "Codex is out of quota until 14:00", "arch went quiet for 10 minutes", "Qwen stopped: the model ran out of room". Its handle stays valid for `peer_send` to try again.
- **Expanding in place** shows the last six steps live, then the answer. On the desktops, hovering the machine shows the folder and worktree.

### 7.2 Many peers

- **More than three runs started at one call** collapse behind one group row (mock 4): their creatures in a row, "4 peers · 2 working · 1 waits for you", the time and the summed spend. A peer that waits for the person floats its card out of the group, so a decision is never hidden.
- **The lead's `peer_wait`, `peer_read` and `peer_apply` calls draw as lines inside the run's card,** never as tool rows of their own: `summaryKind` reads them as part of the run. `peer_send` draws as "Opus → Astra: fix the timing asserts".
- **The header's status line counts peers:** "Opus · 3 peers working", or "2 peers wait for you".

### 7.3 Stop, delete, archive

- **Stop under the box** stops the lead's turn and every run it started in that turn. The toast says exactly that: "Stopped Opus and 3 peers" (the answer to #46329). Runs started in earlier turns keep going and are stopped from their cards.
- **⌥Stop on the desktops** (a long press on the phone) stops the lead only. The toast says "Peers keep going".
- **Deleting the lead** asks once: "Delete Mushroom game and its 4 peer chats?", with *Delete all* and *Keep peer chats*. Peer chats that are kept lose their back-link and become ordinary chats (the answer to #46843).
- **Archiving the lead archives its peer chats with it,** and unarchiving brings them back.
- **The chat menu gains Peers…:** the roster, each with its runs, Remove, and the grants this chat holds (§8.2).

## 8. Elsewhere

### 8.1 The peer's own chat (mock 5)

- **A peer chat is an ordinary chat on its server.** Under the title it has one line, "Asked by **Opus** in "Mushroom game"", which opens the lead's chat on any client that holds the lead's server.
- **The person can talk to a peer directly.** What they say is marked in the transcript `peer_read` gives the lead ("the person said: …"), and the placeholder line says "Opus sees what you say".
- **In the chat list, peer chats nest under their lead** behind a "2 peers" disclosure that stands open and counts the live ones: waiting, working, pending, or failed and not read yet (`HomeRow.earnsPeerLine`). **A peer that is over takes no room at all**, no row and no line that counts it. The lead's menu brings every peer back ("Show 3 peers") and puts them away ("Hide peers"), and a filter or a search shows every peer it matched. On a list that lacks the lead's server, a peer chat's second line says "for Mushroom game on macbook".
- **On Home, a lead's live peers stand under its card, a line each** (`HomePeers`, `PeerLines` in Core), and never as rows of their own. A line is the peer's avatar, its title, its state in a word ("waits for you", "failed", "working", "pending", "done", "offline"), and its machine when that is not the lead's and the title has room for it. A press opens the peer's chat.
  - **The avatar is the one the peer's own chat wears** (`PeerFace`), so a peer on GPT looks like GPT and a look the person chose follows it here. A dot in its corner says the state in its tone, and only the dot moves.
  - **Three lines at most** (`PeerLineLimit.lines`): failures nobody has read, then work, then what is pending, the oldest first within each so a line holds still. **A peer that waits for the person always has a line**, however many there are.
  - **The other live ones are one foot**: their avatars one over the next, seven at most, and what they come to in words, "2 working · 1 pending". A press draws every peer in place, the ones that are over among them. A foot never stands for a single peer: that one is drawn. Peers that are over are not counted in it, and the card's menu has the same "Show 3 peers" as the list.
  - **The lead stands where its peers need it.** One whose peer waits is filed under NEEDS YOU and one whose peer works under WORKING, neither of which hides a row behind a foot.
  - **How a run stands is asked of the lead's server** (`PeerRunDesk`), because a listing calls a peer that stopped for a permission working and one that failed at rest. Beside a chat list, where Home draws questions and no bands, a waiting peer has its question there.
- **The Agents board shows runs under the lead,** with the machine chip, and once only: not again under the peer's own server.
- **The Live Activity** gains a detail key, `peers`, for the count working. A small card reads "Opus · 3 peers".
- **Notifications:** the lead's ending notifies as any work ending does. A peer finishing does not notify. A peer approval does.
- **Usage:** each run is priced where it ran, as today. The lead's spend line adds "+ peers ~$0.41".
- **The demo world** gets a scripted swarm (three peers, one approval, one check with a concern) for the store pictures and the rehearsal. It never spends a Pro week day.

### 8.2 Between bridges

- **Peers on another server need a grant.** When the person sends with a peer on another server, the client first asks that server for one: `POST /peers/grant` with the lead's server identity and session, the peer entry, and the role. It answers `{grant, expires}`.
- **What a grant allows:** starting, sending to, stopping and reading runs that name that lead session. It lives for 24 hours after its last use, and it is revoked when the lead is deleted or the peer is removed from the roster.
- **The client hands grants to the lead's bridge** inside `SendRequest.peers[i].grant`. A bridge that asks for a password is reached this way too, without the lead's bridge ever holding the password.
- **A grant is never logged** (redacted as `PairingLink.redacted` is).
- **The lead's bridge reaches the peer's bridge** at the address the client gave, over the tailnet. The peer's bridge still applies its own tailnet rule (`TailnetAccess.swift`) on top of the grant.
- **The phone is out of the loop after send.** Locked, asleep or offline, it changes nothing: the bridges talk to each other.

### 8.3 Durability

- **The lead's bridge keeps a run ledger per session** (`peers/<session>.jsonl`): runs, states, results, patches (with a 5 MB cap per patch; past it, the patch stays on the peer's bridge and is fetched for `peer_apply`). It survives a restart.
- **After a restart, the lead's bridge resubscribes** to every live run on its peers' bridges (`GET /peers/runs/:id/events` with its cursor), so runs never vanish from the UI (the answer to #57873).
- **The peer's bridge keeps a settled result for seven days** or until the lead's bridge acknowledges it. A lead machine that was asleep collects it when it wakes.
- **The ledger is bounded:** 200 runs per session, oldest settled first. Patches are removed 30 days after they settle (the answer to #52497).
- **A bridge restart waits for runs** as it waits for turns (`MachineQuiet` counts live runs on either side).

## 9. Not in this

- Peers that call peers. Depth stays at 1.
- Spending caps per swarm. The spend shows; a cap is a later decision.
- `@` a chat to bring its brief in (t3code lists threads in the same list). Carry already does this from the chooser; it can join the `@` list later.
- Swarms on a schedule, or for Masters.
- Merging patches from two Work peers into each other. The lead applies them one at a time.
- Non-git folders on another machine for Work peers. They become Ask.

## 10. Wire contracts (each is added to, never renamed)

| Contract | Shape |
|---|---|
| `SendRequest.peers` | `[{handle, server: {id, address}, agent, model, door, level, role, copies, grant?}]` |
| `<peers …>` in a message | attributes `lead`, `machine`; one line per handle. Folded by `PeerMark.split`. |
| `<peer-task …>` in a peer's first message | attributes `lead`, `chat`, `machine`, `role`, `run` |
| `X-Client-Features` | `peers` (the client draws peer cards and folds the tags) |
| Bridge feature in `/health` | `peers` with a version number |
| Routes | `POST /peers/grant`, `GET /peers/folder`, `POST /peers/runs`, `GET /peers/runs/:id`, `GET /peers/runs/:id/events`, `POST /peers/runs/:id/message`, `POST /peers/runs/:id/stop`, `GET /peers/runs/:id/patch`, `GET /sessions/:id/peers` |
| `SubagentSummary.peer` | `{run, handle, server, sessionID, agent, model, level, role, machine, state, step, todosDone, todosTotal, waitsFor, headline, patch: {files, added, removed, applied}, checks: [{handle, verdict}], spend, ran}` |
| Session record | `askedBy: {server, sessionID, title, run}` |
| Live Activity detail | `peers` |
| MCP tool names | `peer_start`, `peer_wait`, `peer_read`, `peer_send`, `peer_stop`, `peer_apply` |

## 11. Where it lives

- **CodingAgentKit:**
  - `PeerRosterEntry` and `SendRequest.peers`
  - `SubagentSummary.peer` decoding into `PeerRun`
  - `askedBy` on `SessionSummary`
  - `PeerGrantClient`
- **TailscodeCore:**
  - `PeerMention`, a sibling of `MentionToken`: model matching for the `@` list, using `FuzzyRank` and the chooser's fold.
  - `PeerChip`: handle, copies, role, level, server.
  - `PeerMark`: `split`, `undraft`.
  - `PeerLine`: the §3.3 lines.
  - `PeerReading`: every word on a card, the group row, toasts and the delete question.
  - Two parity capabilities, `peerMentions` and `peerRuns`.
  - `SettingsFile.capturedPrefixes` gains nothing, because rosters live on the bridge.
- **tailscode-server:**
  - `PeerRoster`, `PeerLedger`, `PeerRoutes`, `PeersMCP` (the stdio mode)
  - `PeerTree`: worktree, bundle, diff, apply
  - `PeerCheck` (the Check pipeline), `PeerWake` (the notice turn), `PeerGrants`
  - The `--mcp-config` and `mcpServers` injection, made only when the session has a roster.
- **Clients (iOS, Mac, Linux):**
  - chips in the box and the chip menu
  - the `@` list sections and the lines
  - the peer card, the group row and the Peers… sheet
  - the nested list rows and the "Asked by" line
  - parity answers

## 12. Implement

The work goes in this order, and each step ends with its gate passing.

1. **The bridge alone.** Done when, with two bridges (mac and arch), one `curl` send whose roster names Codex on arch and opencode on the mac makes a Claude Code lead on the mac do three things: start both peers in one `peer_start`, receive the Check verdict on the Work patch, and apply it. The gate also requires:
   - `git worktree list` is clean on both machines afterwards
   - restarting the lead's bridge mid-run loses no run
   - Stop kills exactly the runs of that turn
   - `swift test --filter Peer`
2. **Kit and Core.** Done when the parity case compiles red in all three clients, and the Core tests pass for the `@` ranking (`@MainActor` against a 6,000-file tree finds no model in under 20 ms), the chip round trip through a draft, `PeerMark.split` on every tag shape, and the §3.3 lines from a fixture roster.
3. **The three clients in parallel.** Done when each passes these on its own harness (phone: iPhone XS and iPhone Air; iPad Pro landscape; Mac selftest; Linux `dev-linuxapp.sh`), with one picture of each against the mocks:
   - a scripted demo swarm draws every card state of §7.1
   - a real three-machine swarm shows each peer's first step on the lead's card within 3 s of its start
   - an approval from a peer is answered from the card
   - Stop's toast names every run it stopped
4. **Ship order.** The server is tagged first and both machines update. Then the Linux install, then iOS and Mac commits for the nightly TestFlight. A client never offers a model chip on a server without the `peers` feature, so the order cannot strand anyone.

## 13. Where it stands (2026-12-18)

Shipped: CodingAgentKit 0.98.0 to 0.100.0, tailscode-server 1.72.0 to 1.74.0, and the clients on master for the nightly TestFlight and the Linux install.

**Gates, over the wire against two dev bridges (mac lead, arch and mac peers):**

- First step on the lead's card: 0.00 to 0.06 s after the peer said it (a peer's live turn is read into its steps, so a step no longer waits for the turn to settle).
- An approval: an opencode peer's `uname -n` ask showed on the card as waiting for the person, was answered once there, and the peer settled with its answer. Asks are held only for agents that pass permissions on (opencode and the other ACP agents); Claude Code in `-p` refuses without asking.
- Stop: Stop ended the lead and both runs; `abort?peers=keep` left both working, and each card's ■ then stopped its own.
- Pictures: the demo swarm on the iOS simulator, the Mac selftest and the Linux harness; Linux selftests `party` (110 claims) and `model seam and carry` (15 claims) hold.
- Not run on the devices: the iPhone XS showed a system Apple Account sign-in request, the iPad Pro was locked and the iPhone Air was in use.

**Refusals and the selector (CodingAgentKit 0.99.0, tailscode-server 1.73.0):**

- A provider saying no is read into a `ModelRefusal` (balance, limit, key, signIn, model) with its reset. Live against a dev bridge on the mac: an exhausted OpenCode Go plan failed in 2.3 s as "OpenCode Go has no balance or plan left for this model. It takes requests again in 14 days."; Kimi Code and xAI as not signed in; DeepSeek with no key; an unknown model was refused at start (422, 0.0 s) instead of running opencode's default; free models still ran (3.3 s).
- `/agents/models` marks every model of a refused provider, so the `@` list ranks it below ready models, words the reason on its second line and warns above the box ("✕ X may fail: …", ◌ for a rate limit) without blocking the send; only a model no server offers blocks it. A successful turn clears the mark; a free model neither wears nor clears a balance one.
- One row per model, on its best server: with the mac's OpenCode Go exhausted, `@glm` and `@kimi` lead with the same models on arch.
- Recents break ties and `@` alone offers them when the party is empty; the list is built off the main thread and kept across mentions; other servers' catalogs refresh at most once a minute when an `@` opens.
- Speed, release build on the real 620-model fleet: build 11.6 ms to 9.4 ms, a keystroke 0.75 ms to 0.023 ms mean and 0.86 ms to 0.22 ms worst.
- Selftests: Mac `peers` 17 and `party` 75 claims; Linux `party` 110, `quickask` 48 and `carry` 15.

**On the devices and free models (CodingAgentKit 0.100.0, tailscode-server 1.74.0):**

- A lead on opencode's free Flint with three peers, two dev bridges: the free peers on arch and the mac answered in 4 to 5 s, the GLM peer on the exhausted Go plan failed in 2.1 s with its reason on the card, and the lead's answer was right.
- iPhone Air, a debug build run with `TAILSCODE_PEER_DRIVE` (Debug, `-O`): refused rows wear their reason in red, a pick warns above the box without blocking, and the send started real runs. The Time Profiler showed the list answered twice per keystroke (the caret's move, then the words); answering once took a key from 9 to 16 ms to 7 to 19 ms with the list painting, and a pick from 53 to 76 ms to 18 to 31 ms. Mac and Linux already answered once.
- iPad Pro in landscape: `@g` 32.5 ms (the list appearing), `@glm` 8.9 ms, a pick 20 to 46 ms, a 70-character sentence 102 ms in all with no key over 6.2 ms.
- Linux harness against both dev bridges (630 models): the readings match, a model lands on the server that can run it, and a refused Go model drops below a ready one once the minute's catalog refresh passes. Xvfb paints no popover, so the list there is read from the `PEER` line, not a picture.
- Testing spent opencode Zen's free allowance. "Free usage limit reached" read as an empty balance, which a free model never wears, so nothing was marked; it is now its own `free` refusal that only free rows wear ("Free models on OpenCode Zen are used up"), cleared by a free model's answer, beside a balance mark on the same provider, and lapsing after an hour. Live: all six Zen free rows marked within 3 s, and `@flint` put the ready local Flint above the spent one.
- A lead's own failed turn still shows the agent's words ("Internal error: Free usage limit reached. …"); only peer runs and catalog rows are worded.

**Beta (2026-12-18):** peers wear the BETA mark on the line above the box that names who leads, on iOS, Mac and Linux (`BetaFeature.peers`). It comes off once a DeepSeek Harness peer has finished a run, the lead's own failure is worded, and the Peers sheet ships.

**Not built yet:**

- the Live Activity `peers` key and the "Opus · 3 peers" small card
- the chat menu's Peers… sheet (roster, runs, grants)
- runs under the lead on the Agents board
- the Mac queue's edit keeps a queued message's words but drops its roster
- `@` in the Mac Quick Ask
- Linux: bulk delete does not ask about peer chats, keyboard navigation skips nested rows, and `peer_wait`, `peer_read` and `peer_apply` still draw as tool rows instead of lines inside the card
- iPhone: the Asked-by line sits above the box, since the header floats there
- the iOS Archived screen lists the lead alone; its peer chats come back with it
