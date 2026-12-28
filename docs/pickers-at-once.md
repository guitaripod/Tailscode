# The model pickers open at once

Two surfaces choose a model on a desk: the party the model pill opens, and All models. On the
iPhone and the iPad they are one since 2026-12-23, All models with the party at its head
(`docs/model-chip.md`). They used to be made by the press that asked for them, and then travelled for
a third to half a second before they could be used. Now a press uncovers a picker that is already
standing.

## The rule

A picker is made ready while nobody waits, and a press only checks it and shows it.

- **Ready means drawn, not cached.** The catalogs are folded, the views built, told what they say,
  laid out at the size they will open at and, where the toolkit lets them, painted.
- **Ready is a hint, never the answer.** The press works out what the picker has to say now
  (`ModelChooserAsk`, `PartyInputs`) and compares. When they are equal the picker is shown as it
  stands; when they differ it is told on the spot. A picker can open slower than it might have,
  never wrong. The log says which: `model list opens as it stood` or `telling again: <why>`.
- **Nothing travels before it can be used.** A picker is in place in its first frame. On the phone and
  the iPad it is seen to rise like any sheet, a quarter of a second, but only its picture does: it is
  laid out where it rests and the render server plays the way up.
- **A person does not pay for it anywhere else.** A picker is made ready after the screen has been
  left alone for a moment, one part to a turn of the run loop, and only for the chat in hand. A
  change to what it says does it again, so does its closing, and so does a pointer or a finger
  reaching the pill. It waits for a list that is being scrolled to rest and for a page that is
  sliding to stand still, and a screen that has gone by then has nothing made. Memory running short
  lets the kept ones go.

## Core

- `CatalogShelf` keeps what is worked out from catalogs (the fold, the index, the families, the
  capabilities) for the last few catalogs asked for, whoever asks.
- `ModelChooserAsk` is everything a chooser is made from, as a value: equal asks are equal lists.
  `ModelChooserShelf.prepare` makes the chooser for one off the main thread, `take` hands it out.
- `PartyInputs.reads(as:)` is the same question for the party.

## Linux

- `PartyPopover+Ready`: the content outlives an opening. It is built and measured ahead, says each
  change in place, and the popup shows it. The chat's and the quick ask's are kept, no more.
- `ModelChooserRoom` holds the one chooser behind the window: laid out in the sheet's own layer and
  unmapped (`gtk_widget_set_child_visible`), so it costs no frame while it waits.
  `SheetLayer`'s `atOnce` arrival skips the rise.
- The pill answers the press itself, not its release (`tailscode_on_claimed_press`).
- Making the popover's surface ahead (`gtk_widget_realize`) was tried and dropped: with a cold
  shader cache the first popup then compiled for more than a second.

## iPhone and iPad

- `ModelPickerShelf` keeps the app's one list, the party in a lane at its head. The lane is no part
  of what a list is compared by: the press reads the party again and says it, which costs the reading
  alone when nothing changed (`syncParty`, "telling again: another party" when it had).
- `PickerWings` is where it waits: a hidden child of the window's root, laid out at the size and
  edge it will have. A sheet laid out outside a window is laid out for nowhere: its type size,
  theme, scale and raised level arrive with the window, and everything is drawn again.
- It does not follow a turn of the phone. Laid out again for the new size and height class it was a
  good part of the pass the turn itself waits for, for a list nobody can see. It keeps the size and
  the height class it was stood at, and once the turn has settled `ModelPickerShelf.windowTurned`
  makes it ready again; a press before then shows it all the same, laid out for the new size as it opens.
- It never waits inside the screen it opens over. A stack takes a screen out of the window and puts
  it back with everything in it, so Home's party and the list of every model were handed to the
  window view by view before the first frame of the way back from a chat.
- It is refused the keyboard while it waits. A navigation controller laid out in a window for the
  first time gives it to its page, out of the hands of whoever is writing.
- `presentSwiftly` presents it with an animator of its own (`SwiftRise`), quicker than the system's, from
  the moment a finger is down. Why it is an animated presentation: `docs/model-chip.md`.

## Mac

- `PartyPopover` is kept between openings and `ModelChooserStand` keeps the list, parked in the
  window's sheet layer after it has been drawn once (`SheetView`'s `atOnce` arrival), with one more
  for the panels, whose sheet is a window of its own.
- The first party of a process still costs some 80 ms, AppKit's own first popover and search field.
  Showing an empty popover off every display ahead, and drawing the panel ahead in a window that is
  never on screen, were both tried and took nothing off it.
- The pill acts on the press, not its release, and nothing about either picker animates in.

## What it measures

A fleet of the author's own servers on Linux and the iPhone, eight servers and 980 models on the
Mac. Milliseconds, median, the first opening after launch in brackets.

| from the press to | before | now |
|---|---|---|
| Linux, the party's first frame | 26 (64 to 750) | 13 (55) |
| Linux, All models from the party | 230, then a 320 ms rise | 25, at rest |
| Linux, All models by itself | 55, then a 320 ms rise | 21, at rest |
| iPhone XS, the party in place | 596 (656) | 94 (110) |
| iPhone XS, All models from the party in place | 1178 (1261) | 33 (27) |
| iPhone XS, All models by itself in place | 600 | 79 (73) |
| iPhone XS, All models with the party at its head, from Home | the two above, one after the other | 95 (118) |
| iPhone XS, the same from a chat | | 118 (128) |
| iPhone XS, the same rising as a sheet: seen on its way from Home / from a chat | | 86 (131) / 86 (86) |
| iPhone XS, the same rising as a sheet: standing within 2 points from Home / from a chat | | 371 (424) / 368 (358) |
| Mac, the party in place | 106 (270) | 12 (74) |
| Mac, All models in place | 604 (660) | 14 (29) |

The Mac and the Linux machine were both under heavy load from other builds, before and after alike.
What is left on the iPhone XS is the system's own presentation: some 45 ms of moving a view tree
into a sheet, named with `scripts/name-samples.py`.

## Measuring it again

- Linux: `party-bench=<rounds>[:<rest ms>]`, `browse-bench=…` (All models from the party) and
  `chooser-bench=…` in the drive file of a release binary, on a hidden compositor
  (`docs/linux-performance.md`). Copy `~/.cache/gtk-4.0` and `~/.cache/nvidia` into the copied home,
  or the first opening compiles shaders a used machine already has.
- iPhone: a build made with `-O`, launched with `TAILSCODE_PICKER_BENCH=<rounds>`; the lines are
  `PICKER_BENCH` in the log. `TAILSCODE_SAMPLE=700` adds where the main thread's time went, and
  `TAILSCODE_SAMPLE_RAW=picker` the stacks for `scripts/name-samples.py` to name system frames.
- Mac: `TailscodeMac --bench pickers[=<rounds>]`.
