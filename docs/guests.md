# Guests: @ a model and it answers you in the chat

Built on 29 December 2026: CodingAgentKit 0.121.0, tailscode-server 1.103.0, and the three clients.

## 1. What was there

`@opus check why optimus crime is spitting out this nonsense`, sent in a chat run by a local model, gave Opus to that local model as a peer to lead (`docs/model-swarm.md`). The model that could not do the work was asked to hand it out, and Opus' answer reached the person as a card and a retelling. Someone who writes a name first is talking to that model.

## 2. What it is

- **A message that opens with a model's chip is for that model.** It joins the chat as a **guest** and answers the person itself, under its own name and avatar. Several chips in a row at the start call several, and they answer in that order.
- **A chip further into the sentence is work to hand out**, as before: "build this and have @opus check it" goes to the chat's own model, with Opus as its peer.
- **An `@` is for the message it stands in.** The next message goes to the chat's own model unless somebody is called again, and that model hands nothing to a peer named earlier: the server refuses a new run for one (`PeerRoster.named`), and a guest is never offered to it as a peer. A guest never takes the chat over.
- **The models can talk to each other in front of the person.** One that has something to put to the other opens a paragraph with its handle, and the word goes there.

`PeerChip.speaking` tells the two kinds of chip apart, in Core, once for the three clients, and the line above the box says which it is before anything is sent: "Opus answers you here".

## 3. The floor

One model speaks at a time. `Floor` in the server keeps whose turn it is:

- The guests the person called speak first, in the order they were called.
- `@handle` at the start of a paragraph, outside code, passes the floor. A handle inside a sentence only speaks of somebody.
- It passes at most eight times (`Floor.handoverLimit`) to one message of the person's.
- A message in the queue and Stop always win: the floor goes back to the person.
- Each model hears what was said since it last spoke, as a script with every line under who said it, at most 24,000 characters.
- A guest on the chat's own machine works in the chat's folder and may change files there, because nobody else works in it while it speaks. A guest on another machine reads and answers and changes nothing.

## 4. How it looks

- **A line stands over a guest's words** (`ChatVoice`): its living face, its name, and its machine when that is another one. The chat's own model gets one only where it follows somebody else, so a chat nobody was brought into reads as it always did.
- **The mark in the face's corner says what it is doing** (`VoiceAct`): thinking, reading, searching, editing, running, answering, a raised hand while it waits for the person. Once it is done the mark says what the turn came to: it answered, looked something up, changed files, or asked back.
- **A model that answers another one** has that one's face beside its own, joined by a thread. A light runs along it while the model speaks. It is still afterwards, and with Reduce Motion on.
- **A press on a guest's line** puts its chip into the box, so the next words go to it. Another copy of the chat's own model comes back as the same guest, never as a new one.
- **A chip stays a chip while it waits to be sent** (`ChipSeats`): dictation, the box's ink, Enhance and editing a message that has not been sent all keep it. A box never sends the bare character a chip stands on.
- **What the models say to each other never folds.** A short line of an agent's gives way to its next one (`CleanUpdates`), but only within one model's turn: the run ends where the floor passes on.
- **A guest has no card**, except while it waits for the person or its machine is away: the approval and the reason have to be somewhere (`PeerSeat.carded`).

## 5. Wire contracts (each is added to, never renamed)

| Contract | Shape |
|---|---|
| `/status` `peers` | `3` when the bridge seats guests |
| `SendRequest.peers[].speaks` | `true` gives that model the floor; left out, it is a peer the lead may use |
| `Message.speaker` | `{handle, name, model, level, machine, server, run}`: whose words these are; left out, the chat's own model |
| `Message.addressed` | `[speaker]` on the person's message: whom it was put to |
| a user message with `notice` and `speaker` | the floor passed to that speaker; older clients read its sentence, new ones hide it (`ChatMessage.handsFloorOver`) |
| `<peer-task … role="guest">` | opens the guest's own conversation |
| `SubagentSummary.peer.speaks` | the run is a guest's |

An older client shows a guest's words as answers of the chat, without the name. An older server never sees `speaks` from a new client, because `AgentCapabilities.supportsGuests` is false there, and every chip is a peer.

## 6. Seeing it without a server

`TAILSCODE_DEMO_GUESTS=1` puts the chat "Why does the upscaler stall?" into the demo world (`demo-guests`), and any message that opens with a model there is answered by it.

`TAILSCODE_FILM=guests` (a debug build of the iPhone app) plays a whole talk by itself, for a camera: Gemma is wrong, Opus is called in, they settle it, and Opus is picked from the `@` list and asked once more (`FilmGuests`).
