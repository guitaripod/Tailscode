# The Journal

A page for a day or seven days of everything the person's agents did, on every computer: what it came to, when,
in which project and in which chat. Asked for on 2026-12-27: "some kinda data aggregating feature you can open
and see", then "make it rich and awesome and utilize the foundationmodels api fully to make it appear nicely
and look cool etc in all states". It is read like a small newspaper and it opens by itself nowhere.

## 1. Who says what

| The app counts | The model in the device writes |
|---|---|
| changes, chats, projects, files, turns, the estimate | one line for a chat, with the sort of work it was |
| which hours, which machine did not answer, what is not pushed | the headline, from the largest piece of work |
| who waits for an answer, in the question's own words | the sentence under it, from the next three |
| a stand-in for every sentence, out of the largest change | the names of what the page is about |

**The model is never asked how many, how long or whether.** What it writes is proved before it stands
(`JournalText.proven`): a number that was not in what it read, two lines where one was asked for, or no words at
all, and the sentence is dropped whole, never kept up to where it went wrong. The names are only words the titles
hold. A page without one written word is a whole page.

It costs nothing of anybody's plan and nothing leaves the device. No model on another machine is asked, not even
the person's own: a day has every project they work on in it.

## 2. How a page comes about

`TailscodeCore/Journal`, with the one file that links FoundationModels in `TailscodeOnDevice`
(`AppleJournalWriter`).

1. `JournalSource` asks every server at once for its commits (`ShippedSearch`, which the search for what was
   shipped already holds) and its chats. One that is silent for 12 seconds is named on the page. The long answer an
   older page needs is kept for ten minutes (`JournalTail`), so turning back a week does not ask for it again; one
   that a server is missing from is not kept.
2. `JournalGather` counts the page out of the answers and asks nobody anything: the same answers always make the
   same page. The ledgers' turns and figures arrive after it and are laid over the hours.
3. `JournalPlan` says who gets a sentence: at most twelve, at most four in one project, the top story first, then
   one from each other project. A chat with one change gets none, because the change says itself better, and
   neither does one the page folds away.
4. `JournalDesk` has them written one at a time and keeps them (`JournalShelf`, 120 days and 2 MB). A day that is
   over is written once. Today is written on from where it was: a chat is told again once a fifth more has
   happened in it. Seven days borrow the lines their days already have, and a day borrows them from its seven, as
   long as they still tell it.
5. `JournalBoard` lays all of it out for every client: which block, in which order, in which words, and which of
   them are written, being written, a stand-in or still to come.

**One ask a sentence.** Asked for four lines at once, Apple's model wrote each under its neighbour's name. Every ask
is a session of its own with a few hundred tokens in it, so no window of any device is ever full.

What of the framework is used, and why:

- **Guided generation** (`@Generable`): a piece is one of eight sorts of work and then a sentence, in that order,
  so a row has its sign before its first word.
- **Streaming**: every snapshot is shown, which is what the ink below is for.
- **The content tagging model** for the names, which is what Apple trained it for.
- **`prewarm`** with the rules of the first ask while the servers are still being asked.
- **Permissive guardrails**, as plain text and for one sentence only, where the guided model would not say again
  what a commit says ("exploit", "kill"). Refused twice, that chat keeps its stand-in.
- **Token usage** of each session on 27, for the log. The log has numbers and never a word of what was written.

Measured on 2026-12-27 on real days: 15 to 20 seconds for a page of a dozen sentences, the headline after 3 to 5.

It is written only while the page is open, the app in front, and the device neither hot nor saving power
(`JournalSilence`). Each reason is said on the page in words, with a button where one helps, and what passes by
itself is written on by itself.

### Seven days

**Weeks counts back from today in sevens.** The newest page is the last seven days, whatever day a calendar's week
begins on: on a Sunday a calendar week that starts on Sunday was one lived day and six empty rows, with the whole
lake pushed against its left edge. The day after, the same page is another one (`JournalSpan.renewed`).

**A page is as long as it is read, not as long as the week was.** A real week is two hundred chats in seventeen
projects. `JournalBoard` lays out the first three chats of the four largest projects and says how many more there
are; the rest of the projects are one card with a line each ("Other projects"), and a press makes one a chapter of
its own. The questions that wait fold the same way, and a long question is cut at 150 characters. It never says
"1 more" where that one would fit. A day page shows four chats in each of five projects.

The days are listed newest first with their bars on one scale and one left edge. The pill over the lake, the
haptic and VoiceOver's step go a day at a time there, not one of 168 hours.

A page is laid out, and its land drawn, away from the interface's thread, and however many blocks arrive at once they
cost one layout of the page. Measured on 2026-12-27 on an iPhone XS in an optimized build with the `busy` week, in
time of the interface's own thread: a page arriving on an open Journal went from 2,592 ms to 142, opening one that is
already counted from 515 ms to 185, and the page from 3,524 layers to 617.

A row that is pressed is a plain `UIControl`, which says `touchUpInside` and never `primaryActionTriggered`: only a
button says that. `JournalPressTests` presses one of each kind.

## 3. The lake

Over the page is a lake made of the page (`JournalLake`, `TailscodeMetal/Lake`): a ridge as high at every hour as
that hour's work, a light on it for each change (red for one that is on its machine alone), and the sky of the hour
the sun stands at. Two days never look alike and one day always looks the same. A finger or the pointer takes the
sun along, and the pill under it says what the hour held.

The air says what the page is doing, so there is no spinner anywhere:

| State | The lake | The page |
|---|---|---|
| asking the servers | mist, the land only guessed at | bones where the words and the cards will be |
| writing | northern lights, brighter with every word | the words arrive in the lights' colours and dry to ink |
| written | clear | signed: who wrote it, where, and that a sentence can be wrong |
| nobody writes | clear | the counts speak, and one line says why and what helps |
| a quiet day | still water | a way to the last day that was not |
| no computer answered, or none is there | fog | what to look at, and a button |

Words that stand are one picture, and only words that arrive are a picture each, because a full week holds hundreds
of words that nobody watches being written. `InkView` (the words) and `InkBones` (the room kept for them) are in `TailscodeMetal/Ink`. The lake draws at the
screen's full rate while something happens or a finger is on it, at half while words come, and at a crawl while a
page is only read; out of sight it draws nothing. One frame took 0.53 ms (median, iPhone's size, Metal's own clock).
With Reduce Motion nothing moves: the sun stands where it belongs and the words are simply there.

Its programs are compiled from their source at every launch: 2.5 s on an iPhone XS the first time and 1.0 s
after that, so the interface's thread never asks for them: the lake's own thread builds them (`LakeKit.shared`), launch
does it ahead (`LakeView.prewarm`), and `LakeDawn`, a plain sky at the noon every lake begins at, stands in until the
first frame is there. `tailscode.log` says how long it took and on which thread (`journal lake: programs
ready ms=… main=…`).

## 4. Where it is

- iPhone and iPad: `Tailscode/Journal`, a row of the sidebar. Mac: `Journal*.swift`, a tile of the sidebar, ⇧⌘J.
- Linux has no page of its own: no model writes there and the lake is Metal (`Parity.swift` says so).
- The guide has a page of its own for it (`FeatureArea.journal`), behind the button on the page.

## 5. Looking at it

- `JournalDemo` has a made-up page for each state: `TAILSCODE_JOURNAL=<state>` on a phone or in a simulator
  (`TAILSCODE_JOURNAL_SUN=0…1` puts the sun), `--open journal:<state>` on the Mac. States: gathering, writing, written,
  plain, off, hot, quiet, unreachable, empty, week, busy. `busy` is what a layout is judged on: 180 chats in 17
  projects, with titles as long as real ones get.
- `swift run journal-render` in `TailscodeMetal` draws the lake to files.
- The demo's own servers hold a week of changes (`DemoWorld+Work.swift`), so the Journal of the demo is a real one,
  written by the model in the device it runs on.
- On the Mac `TAILSCODE_SELFTEST_ONLY=journal --selftest` holds this in every state. The pill stands at
  a share of the window's width, so its place ranks below the window's own size (`belowWindowSize`): above it, a sun
  near the right edge pushed the window wider, which moved the pill, and a week opened four thousand points wide.
