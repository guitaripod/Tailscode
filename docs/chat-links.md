# Chat links: @ another chat

Asked for: telling one chat about another so the two work together, as the simplest thing in the app and the most powerful. Until now a person copied a session ID, pasted it as words, and the agent went looking through the server's own files for that conversation. The order is the other design docs': **look** (§1), **design** (§2 to §4, mock in `docs/chat-links-mocks/`), **contracts** (§5), **where it stands** (§6).

A chat link is built on model peers (`docs/model-swarm.md`): a chip in the box, an entry in the roster, a run the lead's server follows, a card in the lead's chat. What differs is that a peer is a new conversation made for one task, and a linked chat is one that is already there and knows what it did.

## 1. What was there

- `@` found models and files. "`@` a chat" was left for later (`model-swarm.md` §9).
- "Copy Session ID" is in every client's chat menu, so the ID on the clipboard is what a person already has in hand.
- An agent given an ID had no tool for it. It read `~/.tailscode-server/conversations/<id>` by hand on the same machine, and could do nothing at all for a chat on another one.
- Nothing let one chat ask another. The person carried words between them.

## 2. Principles

1. **One gesture, no new place.** A chat comes in through the box, where the sentence about it is being written. No sheet, no mode, no setting.
2. **What a person already does works.** A pasted session ID becomes the chat it names.
3. **Named is allowed, and nothing else is.** An agent reads and asks the chats the person put in the box, on the servers that hold them, and no others.
4. **The other chat stays itself.** It keeps its folder, its model, its permissions and its place in line. It is never copied, moved, nested or interrupted.
5. **Both sides show it.** The chat that asks shows the question and the answer; the chat that was asked shows who asked and opens it.

## 3. The box

- **`@` and letters** find chats by the start of any word in their title, up to four, above the files. **`@` alone** offers the three that are at work or moved last. A row is the face of the chat's model, the title, and a second line: working or how long ago, the model, the machine.
- **A pasted ID** becomes the chip at once: a session ID on its own, one after the word *session* or *chat*, or a `tailscode://session/<id>` link. An ID no server here lists stays words, and so does one inside a path or a longer word.
- **The chip** is the chat's face, its title cut at 28 characters, and its machine when it is another one. Its lower left corner is a speech bubble's, so a chat never reads as a model. A ring stands round the face while the chat works. Its menu is Open chat and Remove; there is no role, level or copies to choose.
- **One line** stands over the box: "⇄ **Opus** can read and ask **Pixie marketing film**". While that chat works it adds that a question waits for its turn.
- **A chat cannot be linked to itself**, and the row is not offered. Chats that promise to stay on this device (`docs/local-chats.md`, `docs/device-chat.md`) are never offered.
- **A server before 1.96** cannot do it. Its chats are dimmed and say so.

## 4. What happens

### 4.1 What the agent gets

The roster line names the chat, its machine, folder and session, and two tools come with it:

| Tool | Arguments | Answer |
|---|---|---|
| `chat_read` | `chat`, `before?` | what the chat is doing now, the files it changed, and its last thirty messages; `before` goes further back |
| `chat_ask` | `chat`, `message` | the ask is on its way; the answer comes back by itself as a notice, or through `peer_wait` |

Reading disturbs nobody and costs the other chat nothing. The agent is told to read first, and to ask when it needs something explained or done.

### 4.2 An ask

- It goes into the other chat as a message of its own, in that chat's line: at once when it is idle, after the running turn and whatever the person queued when it is not. A person sees it in the queue and can take it out, and the asker is told.
- That chat answers with everything it knows, under its own permissions. An approval it needs is the person's, on either chat.
- The answer is the turn that carried the ask, never the turn before it or the one after.
- **A chat that was stopped with messages waiting** is not started by an agent. The ask is refused with that reason.
- **A chat does not ask back the one that is asking it.** Its answer goes back by itself, so two chats cannot talk in circles.
- Stop under the box that asked withdraws an ask still waiting in line and stops the turn that is answering it. It never stops a turn the person started.

### 4.3 What is drawn

- **The card** stands at the `chat_ask` call: the asking model's face and the other chat's, joined by a thread, the title, the time. Below them the question, then the step it is on, then the answer. A light runs along the thread while the ask is out, and the thread is still once it is settled or with Reduce Motion on.
- **In the other chat** the message is grey, not the person's colour, under "Opus asks from “Pixie store page”", which opens that chat.
- **The other chat never moves** under the asking one in the list.

## 5. Wire contracts (each is added to, never renamed)

| Contract | Shape |
|---|---|
| `/status` `peers` | `2` when the bridge links chats |
| `SendRequest.peers[].chat` | `{sessionID, title}`; `model` is the chat's own, `role` is `ask` |
| `POST /peers/grant` | `chats: [sessionID]`, signed into the grant; a grant without them reads and asks no chat |
| `GET /peers/chats/:id?before=` | the chat as text, for a lead's bridge holding a grant |
| `POST /peers/runs` | `chat: sessionID` asks that chat instead of making a conversation |
| `SubagentSummary.peer` | `chat: {sessionID, title}`, `question`, and the state `waitingForTurn` |
| `<peer-task …>` | `kind="chat"`, `session` (the asking chat) |
| MCP tool names | `chat_read`, `chat_ask` |

## 6. Where it stands

Built on 27 December 2026: CodingAgentKit 0.117.0, tailscode-server 1.96.0, and the three clients.

- **Tried for real** on two servers with Claude at work on both: a chat read another, asked it, and passed on its answer in seven seconds, on one machine and across two. A chat that was not named stayed shut, with a pass and without one.
- **The tools stand in Claude's prompt from the first turn** (`alwaysLoad`). Behind its tool search it knew them by name from the roster's words, guessed at the arguments and got them wrong once before it got them right.
- **The demo world** shows both sides with `TAILSCODE_DEMO_LINKS=1`: `demo-link-store` asks, `demo-link-film` is asked. Without the variable the store's screenshots do not know them.
- **A chip's menu on Linux hangs from the box and points at the chip.** Hung from the chip itself it was never given a place to draw in, and a chip removed while its menu was open took the app down with it.

Left for later:

- A chat of opencode's own server cannot be asked, only one that tailscode-server holds.
- A link names the chat, not a place in it. "What you said at noon" is for the agent to find with `before`.
- Dragging a chat from the list into the box, which would be the third way in.
