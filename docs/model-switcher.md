# Model switcher: one model, the routes that run it

Asked for: "this model picker sucks, make the UX way better", and the bug under it: a model several servers offer was shown, and taken, on the wrong one (DeepSeek read as Oh My Pi's when it is used through opencode's OpenCode Go). Same order as the other design docs: **look** (§1), **design** (§2 to §4), **pictures** (§5, in `docs/model-switcher-mocks/`), **implement** (§6). It builds on `docs/model-party.md`, which stays the home of what a slot is; this is the home of where a slot runs and of the desk surfaces.

## 1. What I looked at

- **The wrong server.** `ModelPresetCycle.locate` read a slot on the first server that ran it through the provider the slot names, and the server in hand is always first. Oh My Pi lists `deepseek/deepseek-v4-pro` too, so from an Oh My Pi chat the slot was Oh My Pi's, on the card and on the take. Nothing recorded where the model was picked, or where it is used.
- **The desk popover** was six cards and two chips. No search, nothing that said what runs now or let its level be changed, no way to say which server a slot runs on, an Edit mode for everything else, and All models… as the only road to a seventh model.
- **All models** was a list only: what a row would do (its level, its server, what happens to the chat) was learned by picking it.

## 2. Design

**A model several servers run is one model with routes.** A route is a server and the door a request goes through there, with how much it has been used.

- **A slot has a home.** It runs on the server it was filed on (`PartySlot.home`, recorded by every placement as the server the model was picked on). A slot filed on none runs where the person uses that model most (`ModelRouteLedger`, counted from the chats this device holds and every pick after), then on the server in hand. A take stays in the chat in hand only when that chat's server is the same agent with the same door as the home (`ModelRoutes.choose`): Opus filed on one Claude Code server switches a chat on another in place; OpenCode Go's DeepSeek is never Oh My Pi's because the chat happens to be there.
- **The popover is the switcher** (desks). Top to bottom: a search field that has the keyboard when it opens; a bar that says what runs *now*, with that model's ladder, so a level is one press; the six cards, three across, each with the place a take runs on a line of its own and the level and the one thing in the way at the foot; the recent models as rows; a foot that says what Return would do.
- **Type to take.** Typing swaps the cards for a list in the same room, so the popover never resizes under a hand. A model is listed once however many servers run it, with the route a pick would take; Tab turns it to the next route, Return takes it, Shift-Return puts it in the party. A model the party holds is taken as its card is, level and all.
- **No Edit mode on a desk.** A card is dragged onto another to swap and renamed where its name stands. Everything else is on the card's own menu (right click, the Menu key on Linux, ⌃Return on the Mac): take it, New chat with it, Rename…, Level, **Runs on** (every route with its door and use, the filed one ticked, and *Wherever I use it most*), Move to slot, Replace…, Remove.
- **Questions are asked in place.** A hollow slot turns the popover into the list for that slot (*Pick a model for slot N*). A seventh model turns the six into *Which slot makes room for it?*; the recent models stand back, a press answers, Escape keeps the six.
- **All models reads a row before it is taken.** A pane beside the list (`ModelInspector`): name, id with a copy button, what the model is and reads, context, levels, the person's chats with it, the live ladder, every route, what a pick would do to the chat, the wall, the cost of switching, and the two verbs (take, add to party). It follows the cursor and a resting pointer. A level set there leaves with every pick from the sheet.
- **The phone and iPad** get the rule and the control, in the shape they already had: every placement records its home and the hold menu has Runs on. The card already named its server in the pill and its door under the title, so the sheet keeps its cards, its peek and All models… as they were.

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

Clients: Linux `PartyPopover`, `PartyCardView`, `PartyCardMenu`, `PartyLadder`, `ModelInspectorPane`; Mac `PartyPanelView` (in `PartyPopover.swift`, `PartyPanelView+Cards.swift`, `PartyPanelParts.swift`), `PartyCardView`, `ModelInspectorPane`, `ModelChooserSheet`; iOS `PartyViewController+Menu` (`routesMenu`), `PartyAdding`.

## 5. Pictures, and what looking at them changed

`linux-party.png`, `linux-search.png`, `linux-card-menu.png`, `linux-fill.png`, `linux-models.png`, `mac-party.png`, `mac-search.png`, `mac-fill.png`, `mac-room.png`, `mac-models.png`: the shipped surfaces over the demo fleet.

- The same model was two rows in a search, one per server. It became one row that says how many routes it has and turns between them.
- The place was cut at the card's edge ("Fable · studio ·"). It wraps between its parts and never inside one, and is measured at the width the label really draws at.
- The Mac card wore the global chord (⌃⌥1) and it crowded the name onto two lines. A card wears the key that takes it while the popover is open (⌘1 to ⌘6, 1 to 6 on Linux).
- The level could only be stepped on the ball in Edit, which nobody found. It is a ladder in the Now bar and a Level menu on the card.
- The popover grew and shrank as a search narrowed. The list has the room the cards had.
- "Added to slot 6" still stood at the foot while the six were being asked which makes room. A question clears the note, and the recent models dim and take no press until it is answered.
- A first sketch kept Edit on the desks beside the menu. Two ways to do each thing; Edit went.
- On the phone I put the door in the server pill too, and the card then said Anthropic twice, once under the title and once in the pill. The pill went back to the server alone.

Outside the app, the same surface is shown in two places and both are reshot when it changes: the Mac store set's fourth panel (`scripts/shots-mac-panels.py fl-party --locale <l>`, then `scripts/market-compose-mac.py --all` and the copy into `store/shots/mac/`), and the landing page's `mac-switcher` figure (`--open party` on a 1512x982 display in Outer Rim, night and day, then `scripts/landing-figures.py`). The first reshoot found the ladder folding into two rows in Finnish, whose word for the server's choice is long; the bar now gives the ladder the line whenever the name still reads whole beside it.

## 6. Implement

1. Core: routes, the ledger, `home` on a slot, the switcher, the inspector, tests (`ModelRouteTests`, `ModelPartyTests`); parity cases `modelRoutes` and `chooserInspector` first.
2. Linux, then Mac: the popover, the card menu, fill and room in place, the inspector pane; self-test stages `party`, `quickask`, `carry` (Linux) and `party`, `quickask` (Mac, with `TAILSCODE_PARTY_OUT` for the pictures).
3. iOS: `home` on every placement, Runs on.
