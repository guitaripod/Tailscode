# Model switcher: one model, the routes that run it

Asked for: "this model picker sucks, make the UX way better", and the bug under it: a model several servers offer was shown, and taken, on the wrong one (DeepSeek read as Oh My Pi's when it is used through opencode's OpenCode Go). Same order as the other design docs: **look** (§1), **design** (§2 to §4), **pictures** (§5, in `docs/model-switcher-mocks/`), **implement** (§6). It builds on `docs/model-party.md`, which stays the home of what a slot is; this is the home of where a slot runs and of the desk surfaces.

## 1. What I looked at

- **The wrong server.** `ModelPresetCycle.locate` read a slot on the first server that ran it through the provider the slot names, and the server in hand is always first. Oh My Pi lists `deepseek/deepseek-v4-pro` too, so from an Oh My Pi chat the slot was Oh My Pi's, on the card and on the take. Nothing recorded where the model was picked, or where it is used.
- **The desk popover** was six cards and two chips. No search, nothing that said what runs now or let its level be changed, no way to say which server a slot runs on, an Edit mode for everything else, and All models… as the only road to a seventh model.
- **All models** was a list only: what a row would do (its level, its server, what happens to the chat) was learned by picking it.

## 2. Design

**A model several servers run is one model with routes.** A route is a server and the door a request goes through there, with how much it has been used.

- **A slot has a home.** It runs on the server it was filed on (`PartySlot.home`, recorded by every placement as the server the model was picked on). A slot filed on none runs where the person uses that model most (`ModelRouteLedger`, counted from the chats this device holds and every pick after), then on the server in hand. A take stays in the chat in hand only when that chat's server is the same agent with the same door as the home (`ModelRoutes.choose`): Opus filed on one Claude Code server switches a chat on another in place; OpenCode Go's DeepSeek is never Oh My Pi's because the chat happens to be there. A card names the server it is filed on, not the chat's server a take merely stays on, so filing it elsewhere is something the person can see; that in-hand take is said with *now* beside its route in **Runs on**.
- **The popover is the switcher** (desks). Top to bottom: a search field that has the keyboard when it opens; a bar that says what runs *now*, with that model's ladder, so a level is one press; the six cards, three across, each with the place a take runs on a line of its own and the level and the one thing in the way at the foot; the recent models as rows; a foot that says what Return would do.
- **Type to take.** Typing swaps the cards for a list in the same room, so the popover never resizes under a hand. A model is listed once however many servers run it, with the route a pick would take; Tab turns it to the next route, Return takes it, Shift-Return puts it in the party. A model the party holds is taken as its card is, level and all.
- **No Edit mode on a desk.** A card is dragged onto another to swap and renamed where its name stands. Everything else is on the card's own menu (right click, the Menu key on Linux, ⌃Return on the Mac): take it, New chat with it, Rename…, Level, **Runs on** (every route with its door and use, the filed one ticked, and *Wherever I use it most*), Move to slot, Replace…, Remove.
- **Questions are asked in place.** A hollow slot turns the popover into the list for that slot (*Pick a model for slot N*). A seventh model turns the six into *Which slot makes room for it?*; the recent models stand back, a press answers, Escape keeps the six.
- **All models reads a row before it is taken.** A pane beside the list (`ModelInspector`): name, id with a copy button, what the model is and reads, context, levels, the person's chats with it, the live ladder, every route, what a pick would do to the chat, the wall, the cost of switching, and the two verbs (take, add to party). It follows the cursor and a resting pointer. A level set there leaves with every pick from the sheet.
- **The phone and iPad** (one list with the party at its head since 2026-12-23, `docs/model-chip.md`) get the rule and the control, in the shape they already had: every placement records its home and the hold menu has Runs on. The card already named its server in the pill and its door under the title, so the sheet keeps its cards, its peek and All models… as they were.

| | Linux | Mac |
|---|---|---|
| Take slot n in the popover | Alt+n | ⌘n |
| Every model | Ctrl+K | ⌘K |
| Rename, remove, move a card | F2, Delete, Ctrl+←/→ | F2, Delete, ⌘←/→ |
| Card menu from the keyboard | Menu | ⌃Return |
| Inspector: level, next route, add to party | Ctrl+↑/↓, Ctrl+R, Ctrl+Enter | ⌥↑/↓, ⌘R, ⌘P |

Control with an arrow is Mission Control on a Mac, which is why its level keys are Option.

## 3. Not in this

Search inside the phone's sheet (All models… is one tap away and has it), a home per chat rather than per slot, homes shared between devices, dragging a recent model onto a slot on a desk (its menu adds it), the inspector as a pane on the iPad.

## 4. Where it lives

Core, toolkit-free, so the clients agree:
- `ModelRoutes`, `ModelRoute`, `ModelRouteLedger`: the routes of a pair, the home rule, the use counts.
- `ModelParty`: `place`, `replace` and `setHome` carry `home`; `PartySlot.home`.
- `PartyReading`: `PartyCard.place`, `level`, `note`, `home`, `routes`; `PartyNow`; `PartyRecent.pick`.
- `PartyInputs`: one reading a desk surface makes of the place it was opened from (cards, recents, now, the switcher, a slot's level choices, the preset a pick becomes).
- `PartySwitcher`: the list a search draws, the cursor, a row's routes and the sentence for what Return does.
- `ModelInspector` over `ModelChooser.inspector`, with `reveal`, `nextRoute` and `inspectorHint`.

Clients: Linux `PartyPopover`, `PartyCardView`, `PartyCardMenu`, `PartyLadder`, `ModelInspectorPane`; Mac `PartyPanelView` (in `PartyPopover.swift`, `PartyPanelView+Cards.swift`, `PartyPanelParts.swift`), `PartyCardView`, `ModelInspectorPane`, `ModelChooserSheet`; iOS `ModelPickerViewController+PartyMenu` (`routesMenu`), `PartyAdding`.

## 5. Pictures, and what looking at them changed

`linux-party.png`, `linux-search.png`, `linux-fill.png`, `mac-party.png`, `mac-search.png`, `mac-fill.png`: the shipped surfaces over the demo fleet.

- The same model was two rows in a search, one per server. It became one row that says how many routes it has and turns between them.
- The place was cut at the card's edge ("Fable · studio ·"). It wraps between its parts and never inside one, and is measured at the width the label really draws at.
- The Mac card wore the global chord (⌃⌥1) and it crowded the name onto two lines. A card wears the key that takes it while the popover is open (⌘1 to ⌘6, 1 to 6 on Linux).
- The level could only be stepped on the picture in Edit, which nobody found. It is a ladder in the Now bar and a Level menu on the card.
- The popover grew and shrank as a search narrowed. The list has the room the cards had.
- "Added to slot 6" still stood at the foot while the six were being asked which makes room. A question clears the note, and the recent models dim and take no press until it is answered.
- A first sketch kept Edit on the desks beside the menu. Two ways to do each thing; Edit went.
- On the phone I put the door in the server pill too, and the card then said Anthropic twice, once under the title and once in the pill. The pill went back to the server alone.

Outside the app, the same surface is shown in two places and both are reshot when it changes: the Mac store set's fourth panel (`scripts/shots-mac-panels.py fl-party --locale <l>`, then `scripts/market-compose-mac.py --all` and the copy into `store/shots/mac/`), and the landing page's `mac-switcher` figure (`--open party` on a 1512x982 display in Far Reach, night and day, then `scripts/landing-figures.py`). The first reshoot found the ladder folding into two rows in Finnish, whose word for the server's choice is long; the bar now gives the ladder the line whenever the name still reads whole beside it.

## 6. Implement

1. Core: routes, the ledger, `home` on a slot, the switcher, the inspector, tests (`ModelRouteTests`, `ModelPartyTests`); parity cases `modelRoutes` and `chooserInspector` first.
2. Linux, then Mac: the popover, the card menu, fill and room in place, the inspector pane; self-test stages `party`, `quickask`, `carry` (Linux) and `party`, `quickask` (Mac, with `TAILSCODE_PARTY_OUT` for the pictures).
3. iOS: `home` on every placement, Runs on.

## 7. An agent's long catalog (2026-12-05)

Asked for: "the full model picker lists models with their provider in the name and it's a lotta scrolling. think more about these ux paths to make them easy and fun to use in the model picker."

**Looked at** the catalog the desk's server really lists: 582 models, 434 of them opencode's and 144 Oh My Pi's. Each agent was one heading. opencode names a model `gate/Name` (`deepseek/DeepSeek V4 Pro`, `opencode-go/DeepSeek V4 Pro`, `openrouter/DeepSeek V4 Pro`), so the gate was in every title and one model was up to six rows; OpenRouter alone lists 357, every release of every line it ever served (eight Opus, eleven GPT-5).

**The paths, and what each one is now.**

| Path | Before | Now |
|---|---|---|
| The model I use | Yours, at the top | The same; its second line says the agent and the gate (`opencode · OpenCode Go +3`) |
| A model by name | Type; six rows a model, the oldest release first | Type; one row a model, the newest first, scattered-letter guesses only when nothing answers outright |
| A model through a door I pay for | Find the row with that prefix | Type the door beside the name (`grok go`), or open the row (⌃→) onto its doors |
| What a service I pay for runs | Scroll every agent's list for its prefix | Its chip after the agents' (OpenRouter 353, Ollama Cloud 89, OpenCode Go 68): one list across opencode and Oh My Pi, each row named by its agent, a pick goes through that service |
| What an agent has | Open its heading: 434 rows | Its headings by house (`opencode · DeepSeek`, 14); the chip narrows to the agent and the headings drop its name |
| An old release | In the alphabet with the rest | Earlier versions, one heading at the foot, shut; found by name like anything else |

**Rules** (all in Core, so the three clients agree; nothing in a client changed).

- **The gate is not the name.** `ModelGate` reads the provider inside an agent off the id. The row is the model's name; the gate is its second line, said only where the agent has more than one.
- **One model, one row, per agent.** Gates fold as doors of one candidate, and a dated snapshot is one more door (`deepseek-v4-pro:0813` under DeepSeek V4 Pro). A plus is a word, so Command A+ is not Command A. Agents never fold into each other: a pick with another agent moves the chat.
- **The door a folded row picks:** the one the chat is on, then the one the person picked this model through before, then the model's own key, a plan, a free tier, a gateway. A gate typed in the query goes first for that search.
- **A long agent is a heading per house** past `ModelFamily.divideFrom` (12) models; a short one stays one heading. The agent the chat is with is listed first.
- **Earlier versions.** In a catalog past `foldFrom`, a release that another on the same line surely replaces (`ModelLineage`, per agent) is listed under one heading at the foot. Never the model in use, a star or a pinned pair. `4.20` against `4.7` settles nothing and retires nobody. Show all leaves the heading shut.
- **The machine's own models fold** past eight, unless the chat is on one.
- **Routes** in the inspector name the gate, so the doors of a folded model can be told apart there.

**Measured** on that catalog (`ModelChooserAgentCatalogTests` holds the shape; the numbers are from the real list):

| | Before | Now |
|---|---|---|
| Rows for 582 catalog entries | 582 | 498 models: 387 under their houses, 111 put away |
| Longest heading | 434 | 113 (opencode · Other), median 7 |
| Rows on arrival | Yours and three shut headings | Yours, the house in use open, 29 shut headings |
| Rows named with a gate | 434 | 0 |

**Not done, on purpose.** llama-swap is not read as the machine's own hardware (it is where it runs on the desk, and is not on a laptop pointed at the desk), so Oh My Pi's local models stay under their houses. opencode · Other is the long tail a gateway brings and is found by name.

## 8. Fewer rows still, and whose model it is at a glance (2026-12-05)

Asked for: "see if you can do pre-emptive dedup in the model picker as well to further streamline it. add iconography for the companies mentioned using their official assets and add neat coloring too."

**Dedup.** What §7 left was one model listed again for how it is served. All of it is decided in `ModelChooser+Folding.swift` before a row exists, so the three clients agree.

| A catalog lists | Was | Now |
|---|---|---|
| `…:free`, `(TEE)`, `Preview`, `Latest`, `Exp` beside the plain release | a row each | doors of the plain release, which leads and names the row (`servingWords`) |
| A gateway's shortened name for a tagged id (`Nemotron 3 Ultra (free)` for `…-550b-a55b:free`) | a row of its own | the row its id says it is |
| A model without its size (`ollama-cloud/nemotron-3-ultra`, `mistral-large-3:675b`) | a row of its own | the one sized release that agent lists; a line with a 27B and a 35B keeps a bare name apart |
| Several releases through one service on one server, in the inspector | a route each | one route: the release in hand, else the one used most |
| opencode's own provider | the chip "OpenCode" beside the agent "opencode" | OpenCode Zen |
| Tencent's `hy4` | under Other | Hunyuan |

A lone free or preview listing keeps its word, because that word is then the only way to say what it is. Agents still never fold into each other.

Measured on the desk's catalog of 578 listings: 494 rows before, 468 now, and the inspector lists 546 routes for them where every listing used to be one. The fold is 26 rows because §7 already took the 84 that were gates.

**Marks.** `BrandMark` is 64 companies, each with its own mark as an outline in Core (`BrandMark+Outlines.swift`), so one drawing serves cairo, UIKit and AppKit.

- **Where.** A row leads with its maker's mark. A door under an opened model leads with the service's, because there every line is the same model and the door is what differs. A chip wears its service's or agent's, a heading its house's.
- **Whose.** `BrandMark.maker` reads the house (`ModelNeedles`), then the maker a gateway files the id under (`openrouter/nvidia/…`), then the line's own word (Nemotron, MiMo, Muse).
- **Colour.** A character wears the hue the app gave its maker (`ModelTint`: a moth's orchid, a snail's green), else its own (`BrandMark.ownHex`) held to the canvas's contrast, else the page's ink (the kettle, the diver, the chest). None is a company's colour. On a chosen chip it is the chip's ink.
- **No character is better than a wrong one.** 410 of the desk's 468 rows have one. The rest are makers this app has drawn nobody for (fine-tunes, stealth releases, the desk's own models); their rows keep the room so names stay in one column.

**Source.** Every one is drawn in `scripts/cast` (`creatures.py`, `workers.py`, `places.py`) and written into Core by `scripts/cast/write.py`. Makers are creatures, the programs that run models are workers and the services are places, so the shape says which of the three a row names. A new one is chosen so that it recalls neither the logo, the name nor the nickname of the company it stands beside, is one ink in a 24-unit box, reads at 14 points and has its eyes as the last runs of its outline.

**Looked at** on Linux in three passes: the heading's mark sat four points above its words (the words keep ten points above themselves) and stood a full gap away from them; both fixed. Rows, chips, a search across makers and an opened model's doors read as intended.

## 9. One name on the pill (2026-12-05)

Since every agent moved under one server, a model an agent runs was worn as *Agent · Model* everywhere: the pill read `OpenCode · Kimi K3`, the agent first and the one word that differs cut off at the end. The agent is the same word on every chat with that agent, so it is the wrong word to spend the pill on.

- **The pill wears one name** (`ModelPill`): the name I gave the slot the chat is running, and otherwise the model's own word. Never the agent, never the provider.
- **A name follows its model.** A slot named once keeps naming that model as the level is stepped; where two slots of one model are named apart (Quick at low, Deep at max), or one of them is unnamed, each name stays with its own level (`ModelParty.name`).
- **Nothing is lost.** Hover and a screen reader say the model behind a given name and the door it goes through. The picker's headings and chips say the agent, a party card says the server and the door.
- **Rows.** A chat's chip is the model alone too. A chat with an agent its server hosts says that agent in the row's dim origin, and only in a list that also holds another agent's chats on that server; the server's own agent goes unsaid, and a list where every chat is with the same agent says it nowhere (`ChatListVocabulary.namesAgent`).
- **One switch.** *Agent before the model* under the prompt box's settings (`ModelNaming`, one key on every client, off) puts the agent back in front of every model, pill and rows alike, for someone who runs one model through several agents.

## 10. Only the providers in use (2026-12-25)

Asked for: "further polish the model picker by debloating what is actually not relevant like providers if you don't even use it like i don't ollama rn."

**Looked at** the desk's catalog that day: 474 models, most of them reachable only through OpenRouter and Ollama Cloud, which no chat on the machine had run through.

**The rule** (`ModelReach`, `ModelChooser+Reach.swift`; nothing to set up and no new control in a client).

- **In use** is a provider some chat of the last thirty days ran through, on any server, or a pick, star, pair, party slot or recent. The provider is the one behind an agent: xAI by key and by sign-in is one.
- **Not in use** is put away. Its chip goes, a model a used provider also runs is listed through that one alone, and what only it brings is one shut heading per provider at the foot. Show all leaves them shut. A search asks the whole catalog.
- **It comes back by being used.** Open the heading, take a model, and the provider is in the list again.
- **Never a dead end.** Where every used way into a model is at a wall, the other ways stay on the row. A server's own single provider is never put away, and a server none of whose providers is in use is listed whole, so a new install reads as before.

**Measured** on that catalog:

| | Before | Now |
|---|---|---|
| Models listed | 474 | 130 |
| Chips | 11 | 7 |
| Rows with every heading opened | 369 | 112 |
| At the foot | nothing | OpenRouter 293, Ollama Cloud 65, OpenCode Zen 2 |

## 11. What costs nothing (2026-12-25)

Asked for: "would be useful if the model picker automatically gathered all the currently free to use cloud models are and make them in a nice list with their scores etc. make it easy to discover".

**What free means** (`FreeModel`). Two services publish their prices to anyone who asks: OpenRouter (`/api/v1/models`) and OpenCode Zen (`/zen/v1/models`). A model priced at zero both ways there, that answers in words and can call tools, is free. Nothing else is ever called that:

- a price of zero in opencode's own catalog is not enough: it also gives zero to a plan already paid for (OpenCode Go) and to OpenRouter's routers, which bill for whatever they pick;
- a price list older than three days calls nothing free, because offers end without notice.

**Where it is seen**, with nothing to set up:

- **Free now**, a section after Yours: the best three, and the rest at a press on its heading. A row says its scores, what it holds and who gives it away, and goes through its free door only. A provider put away for not being used (section 10) is still looked in, since what has not been tried is what this is for.
- **Typing "free"** is that list; "glm free" is the free way into GLM.
- **The Free now tab** on This week: every machine's, then what no server runs yet and what it would take. The limits of a free offer stand under it.

**The order** is Artificial Analysis's coding agent index, as OpenRouter carries it, else its intelligence index; then the unscored, the most used first. On the day it was built most free models had no score, and a row says so rather than guessing one.

**A name is believed over an id.** Zen's `hy4-flash-free` answers as Hy4.1 flash, and must not wear Hy4 flash's score.
