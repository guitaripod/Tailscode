# A chat with the model inside the device

Apple ships a language model inside every iPhone, iPad and Mac that has Apple Intelligence. Tailscode
lets you talk to it like to any agent, and lets the system talk to your agents. Asked for on 2026-12-25,
together with a rule that goes further than this feature: **the app says what each part of it is for and
what it cannot do**, always, in the part itself.

## 1. What it is for

A quick ask, never a coder. It answers a question about anything, sums up, rewords and helps word a
task, privately, offline and without spending any of a plan. What it cannot do it hands to an agent, with
the conversation. Everything below follows from that.

| It can | It cannot |
|---|---|
| answer, summarise, reword, in the languages the system's model speaks | run commands, open files, change code, search the web |
| know which chats are running, finished or waiting, and read one (`DeviceChatReach`) | send anything to an agent by itself |
| look at a picture where the system's model does | hold more than its window, 4,096 tokens at the least |
| work with no server, no account and no network | answer on a phone or a tablet once the app has left the screen |

Private Cloud Compute, Apple's larger model, is not used: it needs an entitlement on the developer
account, and "nothing leaves this device" is worth more here than a larger model.

## 2. The limits are on the screen

- A bar stands over the box of every such chat (`ChatNoticeBar` seated by `seatDeviceNotice` on iOS,
  `DeviceStandingView` on the Mac): the small model it is, no commands, files or web, and how much of its
  memory the chat has used. It has no close button and must never get one. A press on it opens the page of
  the guide, and its button takes the chat to an agent.
- A line in the transcript stands where the model stops reading (`DeviceChat.seamID`), because a chat
  longer than the window is read from its end, whole turns only (`DeviceChatWindow`).
- Why it cannot answer is said in words the person can act on (`DeviceChatWords.said(of:)`): switched off,
  still being fetched, a language it does not speak, the app not in front.
- A device that can never have it is told nothing: it is neither listed nor in the guide
  (`DeviceChatDesk.isOffered`, `isExplained`).

## 3. How it is built

`TailscodeCore/DeviceChat`, with the one file that links FoundationModels in `TailscodeOnDevice`
(`AppleChatModel`).

- **One more machine, never a server.** `DeviceChat.profile` is a `ConnectionProfile` whose address has the
  scheme `on-device`. Lists, search, pins, marks, the Colosseum and the carry read it like any machine.
  What asks, counts, sells or updates servers reads `isServer`, `isOwnServer` or the client's own list of
  servers.
- `DeviceChatDesk` is the actor that holds the chats and asks the model, one answer at a time;
  `DeviceChatBackend` is the Kit's `CodingAgentBackend` over it, so the chat screen knows nothing new.
- **It is told nothing of the chats** (`DeviceChatBrief`). Until 2026-12-27 the ten newest stood in its
  instructions and it was introduced as an assistant for people who write software: it turned away baking and
  music, and searched the chats for a television series. Now it is somebody to ask anything, with a few
  everyday examples, and `list_chats` and `read_chat` are there for a question about the chats. Told "a name you
  do not recognize is one you do not know" it stopped knowing who wrote well-known music, so it is not told that. An example with
  numbers comes back in other answers: cooking times for rice were given for eggs.
  A change to these words is tried on Apple's model with real quick asks before it lands.
- **Three lookups for one answer** (`DeviceChatRoom`), and then the tools are gone. A small model that is
  let reads one chat after another, and one that is told "no more" asks on: 20 reads and 14 seconds for one
  question, and once 113 seconds and an error when its window was full. So nothing is read twice, and the call
  after the third ends the turn and begins the answer anew from what was found (`DeviceChatAsk.closing`).
- Only the list waits for the servers (`DeviceChatOverview.patience`); any other question is asked at once.
- Who is working comes from the servers' own listing in this launch (`DeviceChatListing.held`,
  `SessionListCache.live`), never from the list on disk, which leaves it out: told of that one, the model
  said nobody was working. Until a listing has come the model is told that nobody knows.
- It is given less than an agent is: no way to ask a question back (`CleanBrief.withoutQuestions`), and no
  tool's name once the tools are gone. It repeats whatever example it is shown.
- The version of the model in an older iPad writes `<ctrl46>` for a quotation mark (`DeviceChatMarks`), so
  its answers are looked at on one, not on a Mac alone.
- What a chat takes of the model's memory is what the model will be given again: what it is told of itself,
  the turns it still reads and the answer. What was looked up for an answer is not part of it.
- `DeviceChatShelf` keeps the chats in Application Support, a file each. They are the person's own words
  and kept nowhere else, so they are not a cache: they go when the person deletes them. The shelf is read
  at first use and never while the launch is held (`LockedBoot`).
- `ModelCatalogStore.cached` asks the desk for this one and remembers nothing, so a chooser never offers a
  model that was switched off.
- **It stays here** (`DeviceChat.staysHere`): no model on another machine reads such a chat by itself, and
  nothing it names is fetched from the web by itself. In short, Clean, link cards and web pictures all ask.
- A send goes through the client's `SteerGate` like any other.
- Its character is a joey in a pocket (`BrandMark.appleIntelligence`), the app's own drawing.

## 4. The other direction: Siri, Spotlight and Shortcuts

`Shared/Intents/ChatIntents.swift`, offered by `TailscodeShortcuts` on iOS and `MacShortcuts` on the Mac:
open a chat, send a message to one, and ask the model inside the device with no chat kept. A send is read
back and confirmed first, because a misheard title would put an agent to work in the wrong project, needs
the device unlocked, and goes through the gate. What an intent does is the app's own code, handed over at
launch (`ChatIntentHost`).

## 5. The guide

`FeatureArea` names the parts of the app, `FeatureGuide` says what each is for and its limits, and
`AppCapability.guideArea` files every capability under one of them. That switch is exhaustive, so a new
capability does not compile until somebody has said where it is explained. A client shows the parts its own
parity manifest says it has.

It is on every client: a page with all of it (Settings, Guide), and the help button of the part's own
window or menu (`FeatureGuideViewController`, `MacGuide`, `FeatureGuideView`).

How a limit is written:

- what the person will run into, in their words, the one met first said first;
- never softened, and never a promise about later;
- changed in the same commit as what it describes. A limit that no longer holds is as wrong as one left out.

`FeatureGuideTests` holds every part to a purpose and at least one limit; the Linux self-test holds the
page and the help buttons to the same words.

## 6. Trying it

- `TAILSCODE_DEVICE_CHAT=scripted` (DEBUG) puts a scripted model in place of Apple's, for a simulator whose
  model was never fetched. `TAILSCODE_DEVICE_ASK=<words>` asks a question and opens the chat, and
  `TAILSCODE_DEVICE_ASK_FOR=<seconds>` deletes it again, for a test on a device that is somebody's own.
- `swift test --filter "DeviceChat|FeatureGuide|ChatIntent"` in `TailscodeCore`.
