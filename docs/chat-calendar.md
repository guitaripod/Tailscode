# The calendar

The chat list filed by day, on all three clients: a month of days tinted by how much moved on each, a year of months, and under them the very rows the list draws. Written 2026-12-07 from a concept video of a chat app's Recents with List, Week, Month and Year tabs ("Looking for that one chat from October…").

Mocks: `docs/chat-calendar-mocks/` (`SCALE=2 WIDTH=1280 HEIGHT=980 ./render.sh phone.html 'phone.html#light' menus.html`, `SCALE=2 WIDTH=1100 HEIGHT=1040 ./render.sh desktop.html`).

## What the list already does, and what it cannot

The list files RECENT under landmarks in time (`RecentBucket`: Today, Yesterday, Previous 7 days, Previous 30 days, this year's months by name, then years) and narrows by words, scope and state. That answers "the chat from yesterday" and "the chat about the auth middleware". It does not answer:

1. **"What was I doing on the 23rd?"** A month heading holds a month in one run of rows. Nothing says which day a row was, and the age column says "14d".
2. **"When did I work on this project?"** A scope narrows the list to a project, and nothing shows its shape in time.
3. **"When did I last talk about X?"** Typed words narrow the rows; nothing shows where in time they fall.
4. **The October chat a person cannot name.** Scrolling OCTOBER's two hundred rows is slower than picking the day it was.

So the calendar is not a second list. It is the same list, with the same scope, facets, typed words, rows, menus and swipe actions, filed by day instead of by section, under a picture of when.

## Principles

- **One list, filed two ways.** List and Calendar are two arrangements of the one narrowed set (`ChatListNarrowing`): scope, facets and words narrow both, and the rows under a day are the rows the list draws, with every verb they have there. Nothing about a chat is decided twice.
- **A tint is a count, against the person's own days.** A day's tint is how many chats moved that day, in four steps cut at the quartiles of the year's days that had any (`ChatCalendarTally.level`), so a light month still reads and a heavy one does not saturate. Colour is spent once: the tint is the accent, the marks are the list's own (amber waiting, accent unread).
- **A day says what the rows would.** A dot under the date is the left column's mark rolled up: amber when a chat of that day is waiting on the person, else the accent when one is unread, else nothing. A day never claims more than its rows say.
- **Honest about what a day is.** A chat is on the day it began and the day it last moved (`createdAt`, `updatedAt`). A server that reports the hours a chat had turns adds every day in between (`GET /activity`, phase 4); until then a chat worked on Monday to Friday shows on Monday and Friday, and the doc and the spec say so rather than fill the middle in.
- **The platform's own pieces.** The phone pushes, holds a day for a preview, pages months with a swipe and taps a selection haptic; the Mac hovers, right-clicks and steps with arrow keys; Linux does the same in its own popover and keys. One grammar, three dialects.
- **Nothing remembered across launches.** The calendar opens on today (or where it was opened from) every time, like the filter: a relaunch into November 2025 reads as a list that lost its chats.

## What a day holds

| Fact | Where it comes from | Shown as |
|---|---|---|
| Chats | distinct chats whose `createdAt` or `updatedAt` falls on the day, on the device's calendar | tint, five steps (none, 1–4) |
| Waiting | any of them `state.needsYou` | amber dot |
| Unread | any of them `columnMark == .unread` | accent dot (white on the two darkest tints and on the selected day) |
| Stamp | for each row, the clock time of the event that put it on the day | the row's age column says `17:42`; a row that is there because it began that day and moved on later says `began 10:16` |

A month heading counts its chats and its new ones; a year says its chats, the days that had any, the busiest day and the longest run of consecutive days (`ChatCalendarTally.yearFacts`).

## Paths

1. **Find the October chat.** Chats → the OCTOBER heading's calendar button → October, all of it listed by day → tap the tinted 14th → its chats → tap the row → the chat opens (pushed on the phone, beside the list on iPad and the desktops). Back returns to the calendar exactly as it was.
2. **What did I do on Monday?** Calendar → Monday → its rows; hold Monday → Copy as List gives a dated list of titles with project and machine, ready for a stand-up.
3. **Where is this chat in time?** A row's menu → Show in Calendar → the day it last moved, the row selected there.
4. **When did I work on this project?** Scope the list to the project (title menu) → Calendar: the tint is that project alone. Year shows its months.
5. **When did I last talk about auth?** In the calendar, type "auth": the tint and the rows narrow to chats whose words match, so the days light up where the words are.
6. **Catch up on a day.** Hold a day with a dot → Mark 2 as Read, or Select These Chats → the list's own bulk bar (archive, pin, read, delete).
7. **Jump far.** The month title's menu lists every year that had chats, each opening onto its months with their counts; a month with none is disabled. Today returns.
8. **Keys.** `C` opens or leaves the calendar; `h` and `l` step a day, `H` and `L` a month (a year in Year), `t` goes to today, `M` switches Month and Year. On the Mac and Linux the arrows move inside a focused grid and Return shows the day.

## Surfaces

### iPhone

- **Entry.** Every time heading in the list (TODAY, YESTERDAY, PREVIOUS 7 DAYS, PREVIOUS 30 DAYS, a month, a year) carries a small calendar button that opens the calendar there: a day for Today and Yesterday, all of the month for the others, Year for a year. The funnel's menu leads with **List** and **Calendar**, the way Notes and Files offer their views. A row's menu has **Show in Calendar** with the day as its subtitle. `C` on a keyboard. The nav bar gains no button: it already holds four.
- **The screen** is the list controller pushed in its calendar arrangement (`SessionListViewController(calendar:)`), as a project board is pushed today: Back returns to the list. Its title is **Calendar** and keeps the scope menu; its bar keeps Select and the funnel and drops New chat and Saved.
- **The panel** stands above the rows and does not scroll with them: a Month | Year segmented control, the month's title (a menu, see path 7) with Today and the two chevrons, the weekday initials in the locale's order from its first weekday, then six weeks of round day cells. A horizontal swipe pages months with the system's paging, a selection haptic marks each new day and month. Days after today are drawn and disabled; days of other months are blank.
- **Rows** under it are the day's, under its heading (`MONDAY 23 NOVEMBER 2 new`, trailing **All of November**), or the whole month under a heading per day. An empty day says so: "No chats on Sunday 29 November".
- **Year** replaces the panel and the rows with twelve months of small squares, three across, the year's facts above and a Fewer…More legend below. Tapping a month opens it in Month with all of it listed. A swipe pages years.
- **Sideways and wide.** Where the screen is wider than it is tall and at least 600 points across (a phone held sideways, a full-width iPad list), the panel stands at the leading side, 360 points wide, and the rows fill the rest.

### iPad

The column beside a conversation is the phone's screen at the column's width and pushes inside the column's own navigation, so a chosen row opens beside it as from the list and the open chat stays marked. Day cells take the pointer's lift effect. A held day offers **Open All in Splits** when the window can split.

### Mac

- **Entry.** List | Calendar under the sidebar's search, a View menu item (Show Calendar), a time heading's right-click, a row's **Show in Calendar**, and the keys.
- **The sidebar** keeps its search, its funnel and its bulk bar; between them and the table sits the panel (Month | Year at the right of the toggle row, the month's title, Today and chevrons, the grid in rounded squares sized to the sidebar), and the table lists the day's rows with the cells, hover verbs and menus it always has. A row opens in the focused pane.
- A hovered day says itself in a tooltip ("Thursday 26 November · 5 chats · 1 unread"); a right-click opens the day's menu; with the grid focused the arrows step days and weeks, Page Up and Down step months, Return shows the day, Tab moves to the table.
- **Year** fills the sidebar, two or three months across by its width; with a pointer every square is a target, so a click shows that day.

### Linux

The Mac's sidebar in GTK: a List | Calendar pair of toggle buttons beside **Filter ⌄** in the column row, the panel as a `GtkGrid` of buttons with heat classes in `gtk.css` drawn from the theme's accent, a secondary click opening a popover menu whose items name their keys, the same arrows and Return. The house skin decides type and corners; the grammar is the Mac's.

## Menus

| Where | Preview | Verbs |
|---|---|---|
| A day (hold; right-click) | the day's chats, four rows and "and N more" (phone and iPad) | Show Day · Mark N as Read (when any are unread) · Select These Chats · Copy as List · Open All in Splits (iPad and desktops, two to four chats, when the window splits) |
| A month in Year | the month's grid, larger (phone and iPad) | Show *Month* · Mark N as Read · Select These Chats · Copy as List |
| A row, in the list | — | everything it has, plus Show in Calendar |
| A time heading, in the list | — | Show in Calendar (the heading's button does the same on the phone) |

Copy as List writes plain text a chat app or a stand-up note takes as it is:

```
Monday 23 November 2026
• Storyboard for the 30s ad — pulse-ios · studio
• Pitch deck for the seed round — acme-web · workshop
```

## Accessibility, motion and words

- A day cell is one element: "Monday 23 November, 6 chats, 2 unread, 1 waiting", the selected trait when shown, a hint "Shows the day's chats". A month square in Year is "November, 135 chats on 21 days". Today's cell adds "Today". The grid is a semantic group so a reader moves by day; the segmented control and the chevrons are ordinary controls.
- Reduce Motion turns month paging and the Year ↔ Month change into a cross-fade.
- Day numbers and headings take Dynamic Type; the cells grow to the label's size and the panel's six weeks scroll at accessibility sizes rather than clip.
- Every word is `Localized.text` in Core or the client's catalog, in all shipped languages; dates use the locale's own formats (`setLocalizedDateFormatFromTemplate`) and its first weekday.

## Core

All of it in `TailscodeCore/Sources/TailscodeCore/ChatCalendar.swift`, toolkit-free and `Sendable`:

- `ChatDay` and `ChatMonth`: a calendar date and month on the device's calendar, `Comparable`, with `ChatMonth.layout(calendar:)` giving the leading blanks and the six weeks.
- `ChatCalendarFocus`: `mode` (month, year), `month`, and `day` (nil: all of the month), with the steps the keys take (`stepped(_:)`, clamped to the months that have chats and never past today).
- `ChatCalendarFiling.days(of:calendar:activity:)`: the days a row is on; `tally(_:calendar:activity:)` builds `ChatCalendarTally` (each day's chats, waiting and unread, the quartile cuts, the first day, `monthTotals`, `yearFacts`); `sections(_:focus:calendar:order:)` gives `[(ChatListSection.day, [SessionRowModel])]` with each row stamped (`SessionRowModel.stamped(_:)`).
- `ChatListSection.day(ChatDay)`: its title is the date in words, its key `d-2026-11-23`, its heading counts new rows like every other filed heading.
- `ChatCalendarWords`: the day's spoken label, the month and year facts, the empty-day line and Copy as List's text.
- `KeyAction.toggleCalendar` and `.calendarStep(ChatCalendarStep)`, with `chat.calendar`, `calendar.previousDay`, `calendar.nextDay`, `calendar.previousPage`, `calendar.nextPage`, `calendar.today` and `calendar.mode` in the registry.

Each client's walk takes an optional focus; with one it files the narrowed rows with `ChatCalendarFiling` instead of `groupIntoListSections` and hands the tally to the panel. The tally walks the narrowed rows once (1,800 chats: well under a millisecond on the walk thread) and is made only while a calendar is showing.

## Parity

`.chatCalendar` ("The list filed by day in a month and a year") answered by all three manifests. The spec names the membership rule, the tint's quartiles, the marks, the entry points, the menus, the keys and the absence of launch restore.

## Phases

| Phase | Ships | Validation |
|---|---|---|
| 1. Core | `ChatCalendar.swift`, `.day` section, stamped rows, keys, parity case, tests | `swift test --package-path TailscodeCore --filter ChatCalendar`; `scripts/parity.sh` |
| 2. iOS | calendar arrangement of the list, panel, Year, headings' buttons, funnel entry, row and day menus with previews, keys, fixture | build on the Mac, simulator shots of `TAILSCODE_CALENDAR_FIXTURE=1`, iPhone Air and XS on device |
| 3. Desktops | Mac panel in the sidebar, Linux panel in the sidebar, menus, keys | `scripts/build-macapp-isolated.sh --selftest` with `--open calendar --shot`; `scripts/dev-linuxapp.sh do calendar` then `shot`; `scripts/install-linuxapp.sh` |
| 4. Activity | `GET /activity?days=` on tailscode-server (each chat's turn hours from the analytics ledger), `ChatActivity` in the Kit, the filing reads it | server and Kit tests; the calendar shows a chat on every day it had a turn |

## What is not built

Week view: Month with a day chosen is the week strip and its list in one, and Previous 7 days is already a heading. A launch restore. A per-day note or colour. Dragging a chat to a day. Any count but chats (tokens and spend live in Usage). A calendar on Home.

## Mocks, and what looking at them changed

- **Round days, not tiles.** The first pass drew each day as a filled rounded square and read as a wall of buttons, half the month at the darkest steps. Circles at lower strengths read as the system's own calendar and leave the number legible at every step.
- **Other months' days are blank.** Greyed 26–31 and 1–6 doubled the noise in the first row and the last.
- **No Open All in Splits on the phone.** A phone has no splits; the verb is iPad's and the desktops'.
- **The nav bar gets no button.** The phone's bar already holds Select, Saved, the funnel and New chat; the headings carry the calendar instead, which also says where it will open.
