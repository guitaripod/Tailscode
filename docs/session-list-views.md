# The list: rows, filters, views

How the session list presents its data and lets a person narrow it, on all three clients. Written 2026-12-06 as the follow-up to `docs/session-list.md`: that doc fixed what a row means, this one gives the row a budget and gives the list a filter that does not lie. Read the bible first; nothing here reverses its grammar.

Mocks: `docs/session-list-mocks/`. The row fixture is `ChatListFixture`, one of every row, drawn by all three clients (`--demo --open chat-list --shot`, `scripts/dev-linuxapp.sh do chatlist` then `shot`, `TAILSCODE_CHATLIST_FIXTURE=1 TAILSCODE_OPEN_CHATS=1`).

## 1. What the list shows

The row keeps the bible's five slots and gains a budget. Four looks since 2027-01-02, each with a shape of its own (`ChatRowShape`), because the first two, Standard and Compact, differed by one line of small type and could not be told apart in their own preview. No Auto: it draws two grammars in one list, so the chip appears and disappears with the news. No per-fact switches: hiding the answer excerpt can leave an unread idle row with no news once `Finished` goes, and a list that can lie is worse than one that is too loud.

| Slot | One line (`line`) | Two lines (`compact`) | Detailed (`standard`, default) | Roomy (`roomy`) |
|---|---|---|---|---|
| Column | face at 0.6 | face at 0.84 | face | face at 1.28 |
| L1 | title, marks, the project while it fits whole, one time | title, marks, one time | title, marks | title 1.1 times as large on up to two lines, marks |
| L2 | a question or a failure only | any news on one line, else project · machine | every voice; quote and asking up to two lines | every voice; quote up to five lines, asking three |
| L3 | none | none | project · machine · agent, when it moved, chip + effort, time worked right | as Detailed |

The raw values `standard` and `compact` are the ones saved before there were four, so nobody's list changed under them. The one time of the first two looks is when the chat last moved, or how long its turn has run while it works. A look empties ink; it never empties a decision: work, a silent machine and an unread answer are in the face's corner on a row of one line.

They are chosen from four small lists of the same chats, drawn by the client's own row at a smaller scale and captioned with how many chats each shows at a time, which is measured from those rows. A newcomer is asked once, as their first machine connects (`ChatLookOffer`).

At 240 pt, drop whole facts in this order: master, saved, scheduled, effort, chip, agent, machine, then truncate project. The age never drops. The title keeps a 90 pt floor; below it, drop the project whole rather than print two letters. At largest type, numbers and chrome go first, the age joins the meta, the quote caps at four lines, asking at two, everything else at one.

### Cuts that come with it

- **`Finished` goes**, in both producers: `ChatRowNews.reading` (`HomeBoard.swift:495`) and the saved row (`ChatRowView.swift:85`). Delete `.settled` and update the three voice switches. An unread idle row is then dot plus weight, two lines — the bible's height signal, said once.
- **Offline last-heard uses `observedAt`**, not `row.age`. Add `lastHeard` to `SessionRowModel`, join `SessionRowModelCache.holds` and Mac `RowMemo.matches`, or "Last heard 5m ago" freezes at its first value. The Mac also needs the silent-machine merge in `ServerDirectory.entries`; today it drops those rows, so offline is mostly an iOS and Linux state.
- **Delete the 0.62 alpha** at `ChatRowView.swift:411`, `SidebarSessionCell.swift:284` and `MatrixStylesheetTranscript.swift:47`. `ChatRowInk` already calls offline plain; dimming the badge hides the state.
- **One marks run.** Replace `ChatRowFacts.pinned` with `[ChatRowInk.TitleMark]` plus `MasterRow`; iOS gains saved, scheduled and the master mark and loses its duplicate words in the meta line. Linux keeps words (`SidebarRow.flag`): share the mark set and its order, not the glyphs.
- **Split the origin** into `server` and `agent` so the fit ladder drops the agent first and keeps the machine.
- **Vocabulary over the matched set**, before the 60-row cap, not over drawn rows and not over the whole fleet. `namesModel` and `namesEffort` are per row against the fleet's dominant model, not one global boolean: one chat on another model must not bring the chip back on 1,800 rows.
- **iOS gets the whole-fact ladder**: Core-built variants, longest that fits, replacing `byTruncatingTail` at `ChatRowView.swift:268,398`. The tile side becomes `max(30, min(44, scaled 30))`; both `textInset` uses become functions or headers and dividers misalign at accessibility sizes.
- **No text match on the age.** Mac and Linux match the needle against `detail`, which contains the age, so `5m` matches every row five minutes old.

## 2. Filtering and pickers

Scope is a place; a filter is a predicate. They are separate types and separate surfaces.

- `ChatListScope`: `.all`, `.machine(profileID)`, `.project(ProjectScope)`. Reuse `ProjectScope` (`ProjectScope.swift:8`); delete `ProjectKey`, `.noProject` and `ViewScope`. `ProjectScope` alone cannot express a machine.
- `ChatListFilter`: `states: Set<ChatStateBucket>` (needsYou, working), `unreadOnly: Bool`, `text: String`. That is the whole type: no `must`/`not`, no nine facets.

Every facet carries what it would show in the place with the words typed (`ChatListFacetCounts`, counted in the same pass that narrows), and every place what the filter would keep there (`ChatListPlaces`: every chat, each machine, and the six projects of the machine in scope most recently busy, read only while the control is open). A facet or place is never pressed blind.

Cut on purpose: **failed** (an idle row can say "Last turn failed" via `MissedActivity.Reason`, and a state facet would miss it), **age** (duplicates `RecentBucket`), **machine and project** (they are scope), **marks** (PINNED and SAVED sections exist), **agent** (vocabulary already suppresses it). Model and effort were cut for the same reason and came back on 12-07: a row only names them where they differ from the list, so a list could not be asked for its Opus chats at max. Unread means the dot (`columnMark == .unread`), so every matched row is countable on screen. Text matches title, project, machine, agent and snippet through one folded matcher — never age, `lastWords` (it disappears when the chat is read) or directory (it matches every path).

Apply after scope and before grouping, on the `SessionRowModel`s the walk already built. Do not filter before model construction: `resolvedState` needs presence and `observedAt`, and on Mac and Linux the same models feed MISSED, the orb and the Agents entry (`SidebarWalk.swift:76-81`). The fleet-facts split is a bench-driven optimisation, not a v1 requirement.

| Platform | Daily path | Deep path | Scope control | Active state |
|---|---|---|---|---|
| iOS | Title menu; one funnel in the foot bar when footed, navigation bar otherwise; one tap to Unread | Inset-grouped sheet, medium/large detents | `navigationItem.titleMenuProvider`, disabled in a split column | 44 pt line under search, or the foot button's title on iPhone |
| Mac | `SidebarFilterButton` beside the search field and the List/Calendar icons, opening `SidebarFilterPanel` in a popover (the Linux panel's sections, chips and rows); ⌥⌘U | Filter & View sheet on the main window's `SheetView` | `scopeLink` beside search | 24 pt view between search and table |
| Linux | `GtkMenuButton` beside `searchEntry`; its panel stays open while facets and places are pressed (chips, then views keyed 1-6, then places with projects, then rows); `n w u 0 1-6` inside it; `g u` | the same panel | Banner chip and the panel's Where | One summary tag in `sidebarBanner` |

Do not put the funnel inside a `GtkSearchBar`: it hides its child when search mode is off. Do not use `AdwDialog`: it is not bound in `CGtkShim`, and `Dialogs` is the house modal.

### Saved views

Menu entries plus a manager, not sidebar rows. Six, named, sorted; each stores name, states, unread, the typed words and optional scope: one `ChatListLens`. Create from **Save View…**, offered only while the list narrows and is not already a view, prefilled with `suggestedName` ("crucible", "Needs you · arch"); rename and delete in the manager, disabled with the reason when a machine or directory is gone. One view to a list: saving a list another view shows renames that view (`ChatListLens.reads(like:)`, words folded), so two views never both read as on, and a list of every chat is never saved. Pressing the view on goes back to every chat (`ChatListViews.pressing`). The control is named after the view on (`controlTitle`), and the status line says the view's name in place of its parts. No pin, custom order, drag, icons, colours, tabs, or launch restore — a relaunch into Unread reads as vanished chats. The transient filter opens off every time.

Words were first cut from views; 12-07 reversed that. A person who typed "crucible" and saved it got a view of every chat, because the words were dropped and the place could not name a project. A view is now exactly what the list showed.

### The status line

Fixed, never a setting: `Unread · work-mac · 42 of 1,204 ✕`. Counts are matched-of-candidates, never drawn rows, so the 60-row cap and the more-chats row stay honest. ✕ clears filter and text in one action. A waiting chat outside the filter says "2 need you outside this filter" and offers inclusion. Empty states name the filter.

Delete the iOS chip rail and migrate every `.profile` caller (`WorkspaceSplitViewController.showChats`, Home, the iPad sidebar, the `SessionListViewController+Rows` reset). `scope` becomes mutable. The iPad sidebar owns scope, so a column hides the title menu — one scope per screen.

## 3. Settings

One Core store, `ChatListSettings`, at `tailscode.chatList`, field-wise `init(from:)`, one `didChange`, added to Linux `SettingsFile.capturedPrefixes`. It holds the preset, Recent order, time landmarks, keep-filter-while-reading, hover actions and saved views. Not `lastSelection`, not per-fact caps.

Settings live in a **Chat list** group on Appearance everywhere: iOS `Section.chatList` beside `Item.chatDensity`; Mac `appearancePane()` after the `ChatDensitySetting` row; Linux in **Reading** beside `ChatDensity` — not Layout, where "Chat list" already means pane visibility. The funnel reaches the preset in one tap, so the page is not the daily path.

The preview is the real cell with two rows, a waiting turn and one at rest, forced to full vocabulary and a two-machine fixture. Copy: **Chat list rows**, footer "A waiting turn, a failure and a stuck job always say so, whatever I choose. Pinned, saved and scheduled marks always show."

**Advanced** holds only behaviour: keep the filter while I read (on), row actions on hover (on; Mac and Linux), Reset chat list settings. No Facts group. Rich is absent until its rollup lands.

Nothing syncs. Row presentation describes an eye and a screen; saved views name local profile IDs and paths; the bridge holds conversation marks, not settings.

Parity adds `.listFacets`, `.listViews` and `.listRowDensity`, amends `.listFilter`, and answers them in all three manifests. The layout joins `RowMemo.matches`, `SessionRowModelCache.holds`, `ChatRowFacts.LayoutKey`, `NewsKey` and the `lastSidebar` tuple. The width-dependent `SessionRowPlan` stays in the dress and facts, never on the cached model: `eligible` runs where the news is built, `fitted(contentWidth:largeType:)` per layout pass.

## 4. What is not built

Auto. Per-fact switches. A Facts group. `must`/`not` negation. Nine filter facets. Machine, project, agent, age or marks as filters. The nine-section sheet. A VIEWS sidebar section. Per-view pinning, ordering, drag, colours or icons. Last-filter restore. The iOS chip rail. Tabs for views. Group by machine or project. Any sort except Recent newest/oldest. Tags. Message or unread counts. Latency, host URL, session id, draft or queued sends. Spend, tokens or context outside Rich. iCloud, CloudKit, KVS or bridge sync. `AdwDialog`. `GtkListView` virtualisation. A `GtkSearchBar` wrapper. A row-height or font-size slider. Per-section density. A hideable status line. A `.never` news budget. Any switch that hides state, unread, title, project, pin, save or schedule. Custom swipe actions.

## 5. Phases

| Phase | Ships | Validation | Risk |
|---|---|---|---|
| 0. Row stops lying | `Finished` cut in both producers, `lastHeard`, alpha deletion, one marks run, origin split, haystack, matched-set vocabulary, iOS ladder and tile | `swift test --package-path TailscodeCore`; `TAILSCODE_SELFTEST_ONLY=sidebar … --selftest` on Mac and Linux; `scripts/parity.sh` | An old bridge with no `lastWords` loses its only signal; gate the cut on bridge ≥ 1.26 coverage on every configured machine |
| 1. Core filter | `ChatListFilter`, `ChatListScope`, one matcher, filter after models before grouping, walk bench | Core filter tests; Core walk bench; Mac `--bench sidebar` | Models are still built for every entry, so the walk does not get cheaper; a keystroke over 16 ms forces the fleet-facts split before UI ships |
| 2. iOS | Title scope menu, funnel in `ChromeSpec` and foot, status line, sheet, chip-rail removal, mutable `scope` | `xcodebuild test` on the iPhone Air simulator; fixture shots at 375 pt and accessibility sizes | `updateComposeButton` rebuilds the nav bar and `show(filter:)` never calls it; an iPad column can end up with two scopes |
| 3. Desktops | Mac funnel, status view, `filter` in `SidebarWalk.Input`, `renderAway`, silent-machine merge; Linux filter row, banner tag, dialog, snapshot signature | Mac and Linux `TAILSCODE_SELFTEST_ONLY=sidebar --selftest`; `scripts/dev-linuxapp.sh do chatlist` then `shot`; `scripts/parity.sh` | Mac `reselect()` fights view selection; a filter change must not set `listNeedsRebuild`; `SelfTestAgentsCard` breaks if the search entry moves |
| 4. Settings and views | One store, three presets, Appearance group, live preview, manager | Core store tests; both selftests; `docs/session-list-mocks/render.sh`; `scripts/parity.sh` | One missing cache key leaves rows drawing the old budget until an unrelated input moves |
| 5. Rich | Ledger from `spendUSD`, `spendEstimated`, `tokens`, `contextUsed`, `contextWindow` on `AgentSession` | CodingAgentKit and bridge tests; Rich fixture shots; `scripts/parity.sh` | A per-row fetch is O(transcripts); without the rollup Rich reads as Standard |
| 6. Spoken and docs | Core `SessionRowSpoken` and relative-date formatter, custom actions on iOS and Mac, announcements, bible and mocks | VoiceOver pass on iPhone, iPad and Mac; the three selftests | `RelativeDateFormat` is iOS-only; GTK has no custom-action equivalent |

## 6. What changed in the thinking

- Two designs were merged into one feature. A separate row-density store and a filter store at two keys would have shipped two enums, two notifications and two Appearance controls that disagree.
- Auto was cut after the audit: it is two grammars in one list, not a budget.
- Compact was corrected after the challenge: it had deleted the working step and the quote, which is the news the bible exists to protect.
- The iOS chip rail is removed, not extended. Three chips that only toggle themselves are a filter system that cannot say "unread".
- `namesModel` is per row, not global. The global boolean misses the two-model fleet and fixes nothing.
- The status line is part of the grammar, not a preference. A filter nobody can see is the failure mode this design exists to prevent.

## 7. Where it stands

Built 2026-12-06: phases 0 to 4 and 6 on all three clients. Phase 5 (Rich) waits for a bridge rollup of `spendUSD`, `tokens`, `contextUsed` and `contextWindow` on the listing row; until then the preset is not offered, as section 3 says. Four looks took the place of the two presets on 2027-01-02.

- **Gate, measured.** A keystroke over 1,800 chats narrows and files them in 1.4 ms median and 3.8 ms worst (a release build on the MacBook; `CHAT_LIST_BENCH=1 swift test -c release --filter ChatListNarrowingBench` repeats it), against a 16 ms frame. The walk that makes, narrows and files 1,800 rows takes 2.39 ms against master's 2.28 ms (+5%, medians of five alternating release runs against the same Core API on the MacBook), so the fleet-facts split was not needed. Two things held it there: the typed words are folded only while words are typed, and the model and effort a device picked for each chat (`ChatPicks`) are read from the defaults once per chat until a pick is written rather than twice per row per walk, which on its own had made the walk 66% slower. The same words, typed two ways, find the same 86 chats, through the one Core matcher every client calls.
- **The `Finished` cut ships unconditionally.** `lastWords` has been on every listing row that may be unread since tailscode-server 1.26.0 (2026-11-14), and bridges update themselves. A machine still on an older bridge, or an opencode server, loses only the word: the dot and the weight still say unread.
- **Spoken.** `SessionRowSpoken` is the one sentence on every client, with the age in words from `Date.RelativeFormatStyle`, which Linux's Foundation has. iOS swipe actions reach VoiceOver as custom actions through UIKit. The Mac row offers its pin, save, archive and more verbs as accessibility actions whether or not they show on hover. GTK has no custom-action equivalent, so the Linux row's verbs stay in its menu. A facet, a view or a clear is announced once the list has been drawn with its new counts; a typed word is not.


### 12-07: one lens

Every client held the scope, the facets and the words in three variables and wrote its own `applies`, `applyView` and save rules, so a view could be checked twice, could not keep words or a project, and a Linux facet press closed the menu. `ChatListLens` (Core) is now the one value a list is moved by: `setLens` on Linux and Mac, `show(lens:)` on iOS, with `ChatListViews` deciding which view is on and what a press does. `scripts/dev-linuxapp.sh do 'lens=panel'` opens the Linux panel; `lens=u`, `lens=1`, `lens=words:crucible`, `lens=save:Name` drive it and print `LENS … button=… status=…` and `FILTERPANEL …`. `lens=window` draws the panel into a plain window, since popovers come out 1×1 in the harness Xvfb. The panel's foot carries the List | Calendar switch, the arrangement the chat calendar added to the old menu.

A press in the panel used to walk all 2,452 chats again and build every row again. The Linux list now keeps the last walk's rows (`SidebarWalk.Fleet`) and only narrows them when the fleet, the stores and the presence are unchanged and the walk is under 30 s old, and a full redraw puts back any row whose face is unchanged, including the rows the redraw before took off (`SidebarRowPool` shelf). `do 'sidebarbench=30'` in a release build, 2,452 chats: a facet press 157 → 73 ms median, a forced redraw 172 → 108 ms, a press right after a fleet change 102 ms.

### 12-07: model and effort

Every chat on arch's server records both (919 of 919: Opus 469, Sonnet 245, Fable 81; high 292, xhigh 207, ultracode 140), so they are facets of the lens: `ChatListFilter.models` and `.efforts`, filed by `ChatModelFacet` (a model by its family, so `opus`, `opus[1m]` and `claude-opus-4-8` are one Opus; an effort by its level, `default` filed nowhere), read once per row into `SessionRowModel.modelFacet` and `.effortFacet`. Unlike the state facets, which admit a row that is any of them, a model and an effort narrow what the states admitted: Working + Opus + max is the working Opus chats at max. Each is counted in the place with the words typed (`ChatListFacetCounts.models`, `.efforts`; the busiest eight models offered, efforts lowest first) and kept by a saved view. Linux: Model and Effort chip rows in the panel (`lens=model:Opus`, `lens=effort:max`); Mac and iOS: Model and Effort submenus with counts.

### 12-07: the Mac lays the filter out like Linux

The Mac's toolbar funnel and its menu are gone. The sidebar's top row is the search field, a Filter button named after the view or facets on, and List/Calendar as two icons; Month and Year fold away under it while the list shows. The button opens `SidebarFilterPanel` in a transient popover: the three state chips on one line, Model two to a line with each maker's mark, Effort three to a line with the dial's bars, Where with each machine's busiest projects, Views with keys 1–6, and the View and Rows settings at the foot. It stays open while chips and places are pressed and redraws from `FilterPanelReading` after each draw; n, w, u, 0 and 1–6 work inside it. `--open filter-window[:model=Opus,w]` draws it in a window of its own for `--shot`, since a popover is never drawn offscreen.
