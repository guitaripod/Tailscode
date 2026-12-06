# The usage share: modules, formats, and the painter contract

The month-in-numbers share is a picture the person composes: a **format** (the canvas), a set of
**modules** (the sections), a **look** (the palette), and whether it writes **prices**. Core
decides every word, every rectangle and every line count; a client paints. The Linux client is the
reference painter (`TailscodeLinux/.../AnalyticsCardRenderer.swift`, `ShareCardDialog.swift`); the
Mac and iOS painters walk the same panels.

## Core types (`TailscodeCore`)

| Type | File | What it is |
| --- | --- | --- |
| `ShareFormat` | `ShareModule.swift` | `post` 1600x900 (X's in-feed image, the default), `square` 1080x1080, `portrait` 1080x1350 (4:5), `long` (1080 wide, as tall as its content). Capacity 4 / 4 / 6 / unlimited. Logical points, rasterise at 2x. |
| `ShareMoney` | `ShareModule.swift` | `shown` or `hidden`: whether the picture writes API-equivalent prices. `tailscode.shareMoney`, fallback `.shown`, title "Prices" / "No prices", symbol `dollarsign.circle` / `eye.slash`. |
| `ShareModule` | `ShareModule.swift` | `hero` (always drawn, not selectable) and the selectable `activity daily week hours local providers models signature projects tools tokens records insights`, in the one order they are drawn. `isAvailable(in:)`, `unavailableReason(in:)`, `title`, `symbolName` (an SF Symbol name; map it to your icon set), `footprint(in:)`. `local` ("On your own machine", `desktopcomputer`) is available when `analytics.localWork` exists; `priority(for:)` ranks it second for a local-led account and last otherwise, and `ShareFormat.curated(for:)` opens a local-led account's posters on it in place of the token tiers. |
| `ShareFit` | `ShareModule.swift` | What a choice becomes for an account: `shown`, `dropped` (left out for room), `unavailable` (module to reason), `note` (the sentence for the dropped ones), and `state(of:)` for a chip: `.on`, `.off`, `.blocked(reason)`. |
| `ShareSelection` | `ShareModule.swift` | `format`, `style: CardStyle`, `money` (default `.shown`), and each format's own modules (`chosen`; a format nobody has touched wears `ShareFormat.curated`). `fit(_:)`, `toggle(_:in:)` (returns `.added`, `.removed` or `.refused(reason)`), `apply(_:in:)` (a preset), `apply(_:money:in:)`, `forgetChoices(for:)`. |
| `ShareSelectionStore` | `ShareModule.swift` | `load()` / `save(_:)` over `UserDefaults`: `tailscode.shareFormat`, `tailscode.shareModules` (`post=daily,models;long=...`) and `tailscode.shareMoney`. The look stays `CardStyleSelection` (`tailscode.shareCardStyle`). Linux captures all four keys in `SettingsFile`. |
| `SharePreset` | `SharePresets.swift` | A whole picture in one press: `id`, `title`, `tagline`, `symbolName`, `modules`, `money`. `all`, `named(_:)`, `isAvailable(in:)`, `modules(for:in:)`. |
| `ShareSurprise` | `SharePresets.swift` | `roll(for:format:seed:current:)` -> `(modules, money)`, deterministic from the seed. |
| `AnalyticsShare` | `AnalyticsShare.swift` | `card(_ selection:, dark:)` the picture; `caption(_:)` the post's words; `altText(_:)` the picture's description; `plainText(_:)`, `markdown(_:)` and `subject(_:)` in the choice's unit; `filename`; `chipFacts`. `share.card` is still the full-length card with every classic module, which a client that has not learned formats paints. |
| `AnalyticsShare.Card` | `AnalyticsShare.swift` | `palette`, `format`, `canvasWidth`, `height`, `panels`, `footer`, `fit`. `with(palette:)` re-skins. |
| `Card.Panel` | `AnalyticsShare.swift` | `module`, `rect`, `surface` (`.bare` or `.raised`), `corner`, `inset`, `metrics`, `blocks`; `content` is the rect less the inset. |
| `Card.Metrics` | `AnalyticsShare.swift` | `contentWidth`, `scale`, `heroSize`, `dailyHeight`, `weekdayHeight`: the type and spacing a panel's blocks are measured in. The hour strip is measured in `weekdayHeight`. `Metrics.long` is the old card's. |
| `Card.Footer` | `AnalyticsShare.swift` | `rect`, `left` (where the numbers came from, plus coverage and not-counted notes), `right` ("API-equivalent estimate · not a bill", or empty when prices are hidden), `size` (20), `leftLines` (1 or 2). Poster formats only. |
| `ShareFixtures` | `ShareFixtures.swift` | Deterministic accounts for tests and dumps (below). |

`Block` gained `.stats([Stat])` (two-across big numbers) and `.hours([DayBar])` (the day's
twenty-four columns; see below). `DayBar` gained `isPeak` (the one accented bar in a tile) and
`label` (the weekday chart's one-letter caption, from `UsageAnalytics.weekdayInitials`, and the hour
strip's two-digit marks: the calendar's own letters or Core's own hours; a painter draws `label`
and keeps no list). The full-length column emits `.stats` only for the signature section — its local
section is a `.dim` line of the same numbers — so every painter draws all of it.

## The two intimate modules

**Main character** (`signature`) spotlights the model that did the most of the window,
`analytics.models.first`, already ranked by work. It is built only from the block kinds the card
already had: the tile's own `.section`, the model's name as `.body`, one `.dim` sentence of its
share ("68% of your work across 14 active days"), `.stats` of two or three real facts (tokens,
turns, and the days the window ran in where the chart counts days), and one more `.dim` naming the
door it ran through — your own machine, a plan you already pay for, an API key, a gateway, or a
tier the provider gives away — with the measured speed the ledger has where there is one. It is
available whenever the account has a model row (reason "No model usage in this window"), ranks
immediately after `models` in `ShareModule.priority`, and takes three rows of footprint. The tile keeps its title and the
name; the share sentence, the numbers (three, or two where three rows do not fit) and the door
sentence join one at a time while they still fit, so a short tile gives up its last sentence and
never clips one. It invents no number and writes no money: its share is the model's tokens against
the window's, or its turns where no server counted tokens.

**Your hours** (`hours`) is the one new block, `.hours([DayBar])`: twenty-four bars, midnight first,
each carrying `UsageAnalytics.HourBar.share`, `isEmpty` where the hour had no turns, `isPeak` on the
busiest hour, and a `label` only at 00, 06, 12 and 18 ("00", "06", "12", "18"). The tile is its
title, the strip, and — while the tile has room for it — one `.dim` sentence naming the busiest
hour ("Busiest at 23:00, 12% of your turns"). It is available when any hour has a share (reason "No
turn times in this window"), ranks after `week`, and takes 2.4 rows of footprint. In the
full-length column it is a `.section`, the `.hours` strip and the same `.dim` sentence.

## How a painter walks a card

```
fill the canvas: canvas colour, falling to canvasEnd along the canvas (the old card's gradient)
for panel in card.panels:
    if panel.surface == .raised: fill the rounded rect (panel.rect, panel.corner) with palette.raised
    clip to the panel's rounded rect
    y = panel.content.y
    for block in panel.blocks:
        paint(block) at (panel.content.x, y) in panel.metrics
        y += Card.height(block, in: panel.metrics)
    unclip
if card.footer: left text at footer.rect (leftLines lines, ellipsised, width = rect less the right text),
                right text right-aligned in footer.rect
```

A painter never measures text to place anything: line counts come from `Card.lines(_:in:)`, heights
from `Card.height(_:in:)`, sizes from `Card.fontSize(_:in:)` (all scale-aware through `Metrics`), bar
widths from `Card.barGeometry(count:in:)`, a meter's track at `Card.meterTrackOffset * scale`, a stat
row's pitch from `Card.statRowHeight(scale)`. The single-line text a block carries is already cut to
its width by Core (`Card.truncated`), so every desk shows the same letters; a painter still
ellipsises as a safety net. The full-length format is one panel (`rect` = the canvas, `inset` 56,
`metrics = .long`, no footer; its footer is `.foot` blocks), so one loop draws every format.

Block drawing, in the reference painter's terms (sizes are the constants in `Card`, times
`metrics.scale`):

- `brand` accent, bold, tracking 4; `kicker` text, semibold; `hero` text, bold, **tabular digits**,
  size `metrics.heroSize` (never above 150, the only size above 100); `body` text; `dim` and `foot`
  textDim; `trend` semibold in `warn` (up), `accent` (down) or `textDim` (flat); `section` upper-cased,
  bold, textDim, tracking 2; `insight` text with its prefix.
- `meter`: label semibold left, detail textDim after the label's ink if there is room, money
  semibold right (tabular), a rounded track in `rule` with the fill in `accent` for the `hot` row and
  `info` for the rest.
- `daily`: bars at `barGeometry`, `isPeak`/`isToday` in `accent`, empty in `rule`, others `info` at
  0.85; the axis labels 6 pt under the chart.
- `weekday` and `hours`: the one strip. A mark per bar at `barGeometry`'s width, the bar Core marked
  `isPeak` in `accent` (a chart that marks none accents the bar that reaches 0.999, which the old
  column does), empty bars in `rule`, others `info` at 0.85, captioned with `label` in `axisSize` at
  6 pt under the chart. A twenty-four-column strip draws its four marks in a box wider than the
  column and holds the first and last inside the tile's edges, so "00" and "18" are never cut; a bar
  with no label is not captioned at all.
- `record`: glyph in `special`, caption (dim, medium) over the value (semibold, tabular).
- `stats`: `Card.statColumns` columns, value bold tabular (44 pt x scale) over its label (textDim).
- Accent is used for exactly one thing per tile: the lead meter, the peak bar, the tallest weekday.

Tabular digits matter because the numbers change from share to share: Linux sets Pango's
`font_features="tnum"` through markup; AppKit and UIKit use monospaced-digit fonts.

## Geometry (all in `PosterPlan`, `AnalyticsShareLayout.swift`)

| Format | Margin / gap | Hero | Tiles | Tile scale |
| --- | --- | --- | --- | --- |
| post | 44 / 22 | bare panel, left, 38% of the width, hero up to 150 pt | right side, grid below | 1.2 |
| square | 40 / 20 | bare band on top, 330 tall, hero up to 130 | 2-column grid | 1.0 |
| portrait | 40 / 20 | bare band on top, 400 tall, hero up to 150 | 2-column grid | 1.0 |

Grid for n tiles: 1 fills the area; 2 stack; odd counts open with one wide tile and then rows of two;
even counts are rows of two (`PosterPlan.grid`). Tiles are raised rounded cards (corner 28 / 24,
inset 28 / 24). The footer is the last line at the bottom margin, 20 pt, so it reads at timeline
size. With no module selected the hero takes the whole area.
A local-led account's hero counts tokens (its unit sits beside the window) and, while prices are
shown, carries `hostedLine` (the dim "$3.20 of hosted spend, an estimate") under them; with prices
hidden the line is left out and the hero leads with the work. The hero shrinks to make the room for
the line when it is there.

Text never overflows a panel by construction and by test (`ShareLayoutTests`): a tile builder adds a
row, a caption or an insight only while the next one still fits the tile's content height, so a meter
section gives up its last rows before any text is clipped; a caption that would have to be cut
mid-sentence is left off; a chart takes the height the text leaves; a meter's detail is whatever
whole phrases still fit; labels and record captions are ellipsised in Core. The signature tile adds
its pieces from the top too: the title, the name, the share sentence, the numbers, the door.

## Prices, on or off

`ShareMoney` is remembered per device with the rest of the share, and every word and number of
either picture lives in Core. `UsageAnalytics` already carries the work beside the money:
`workHeadline` is the window in the unit of the work — tokens, or turns where no server counted
tokens — and `workPerDayLine` is the same rate per active day; `workSource` and `workCoverageNote`
say where the numbers came from and what is missing without naming a price; `Record.isMoney` and
`Insight.isMoney` mark every row whose value or detail is a price, set where Core builds it.

With prices hidden the card changes unit rather than losing its subject:

- The hero is `workHeadline` with `workPerDayLine`; there is no `hostedLine` and no money trend.
- The poster footer's left is `workSource` and `workCoverageNote`; its right ("API-equivalent
  estimate · not a bill") is empty. "Not counted: …" stays, because a missing machine is not money.
- Meters lose their trailing price and every phrase in their detail that states one; a local
  model's measured speed stays, because a speed is not a price. Token tiers show their tokens and
  the cache line goes; providers, projects, tools and records show counts, tokens and turns, and a
  tool's share of calls goes with the other trailing values.
- Records and insights typed `isMoney` are dropped whole rather than reworded, and a busiest-day
  record on a priced account goes with them because its value is a price. The daily caption counts
  its peak in tokens or turns; the week's caption names its busiest day alone, since a weekday row
  carries no token count to put beside it.
- `signature` and `hours` never write money in either mode.

The caption and the description lead with `workHeadline` and `workPerDayLine`, and their per-module
lines use the same work clauses; `plainText` and `markdown` follow the same choice, so a paste never
carries a figure the picture left out. No card block, caption, description or filename says a
currency or the words estimate, bill, spent, free or unpriced. Records and insights are dropped by
their typed `isMoney`; a meter's detail and a footer line are Core's own composed phrases, so a
hidden card keeps the phrases that state no price and drops the rest, by `ShareMoney.carriesMoney`.
The filename is built from the work headline in both modes, so a file never carries a price.

With prices shown the picture is the one it always was — the hero, the hosted line, the trend, the
meters, the tiers, the footer and the caption — and only the filename changed, being built from the
work headline.

## Presets and the dice

A preset is content, not shape: applying one sets the current format's modules and the price
choice, and leaves the format and the look exactly where the person put them.

| id | Title | Modules | Prices |
| --- | --- | --- | --- |
| `wrapped` | Wrapped | `signature hours records insights` | hidden |
| `models` | Models | `signature models hours tokens` | hidden |
| `local` | Local | `local signature records insights` | hidden |
| `spend` | What it cost | `activity daily providers tokens` | shown |
| `everything` | Everything | every selectable module | shown |

`SharePreset.all` offers them in that order — the story first, the accountant last. `local` is on
offer only when `analytics.localWork` exists; every other preset is available on any account and
draws whatever of its modules the account has. `modules(for:in:)` keeps canonical order and, where
the format holds fewer than the preset names, leaves out what ranks last by
`ShareModule.priority(for:)`; a module the account cannot fill is never chosen.

The dice beside them (`ShareSurprise.roll`) draw a set from the account's own available modules:
the same seed words the same picture on every desk and every build (SplitMix64, no platform hash),
the set is trimmed to the format's capacity, a long column gets four to seven modules, and a roll
never returns the set already on screen while another combination exists. It decides prices too,
one roll in three showing them. `current` is what the picture holds now; without it the format's
curated set is taken as current.

`AnalyticsShare.chipFacts` is built once with the package and holds one short, money-free value per
module for its chip: the models count, the busiest hour ("23:00"), the tokens ("8.4M"), the local
share or the signature's share ("68%"), the records count, the peak day, the busiest weekday, the
projects, providers and tools counts, the insight count and the turns (or tokens where turns were
not counted) for activity. A module the account cannot fill has no fact, and the hero has none.

## The look

Ten looks as before. A poster (post, square, portrait) opens in **Aurora** unless a look is stored
(`CardStyleSelection.defaultStyle(for:)`); the full-length column keeps "Match the app". A stored
choice always wins, for every format. Why Aurora: Midnight and Aurora both read (their accents
measure 12.7:1 and 11.0:1 at the weakest point of the canvas, its fall and the tiles), so the choice
is about the picture holding its own among X's flat black and navy timelines: Aurora is the dark
look whose canvas falls through a visible colour (teal into violet) and whose tiles are tinted by
it, where Midnight is a quiet navy close to a dark timeline's own ground. That is a judgement made
looking at the renders, not a number; the readability floor is the measured part
(`ShareLayoutTests.posterDefaultReads` asserts 7:1 for the accent and the ink). `CardStyle.published` now also adjusts every slot against the tile colour (`raised`), so ink on
a tile is as readable as on the canvas.

## Caption and description

`AnalyticsShare.caption(_:)`: at most 280 characters, counted by `AnalyticsShare.xLength` (a link is
23, an emoji or a wide-script character 2, everything else 1, as X's own counter weighs them). It
leads with the headline and window — the work's headline and rate where prices are hidden — the
trend, then one line per shown module in priority order for as long as they fit; `signature` adds
"<model> did 68% of my work" and `hours` adds its busiest-hour sentence. The "API-equivalent
estimate · not a bill" line is held back first and goes last whenever the headline is money. No
hashtags, no links, only phrases the usage screen already writes.
`altText(_:)`: at most 1000 characters; the headline and window, the estimate line where prices are
shown, the coverage notes, then each shown module in words and numbers, with the signature's name,
share, numbers and door and the hours' peak hour. Clients offer Copy caption and put `altText` on the picture (Linux: the
preview's accessible description). It is never baked into the PNG.

## Speed

Building the picture stays O(modules) after one O(analytics) pass: `AnalyticsShare(_:)` reads the
account once to make `chipFacts`, and `card(_:dark:)` arranges what it was given. No control press
rebuilds `UsageAnalytics` or `AnalyticsShare` — every client holds the analytics and one package for
the life of its sheet — and a chip reads its fact from `chipFacts` rather than the account.

Every client coalesces redraws and paints off the main thread. iOS (`ShareCardViewController`)
waits 120 ms with a generation counter, rasterises in a detached task, and skips the redraw when a
`RenderKey` of the whole selection, the dark or light palette, the magnification and the theme
matches what is on the glass; its exported PNG is keyed and cached the same way, so Save, Copy and
Share after one another draw once. The Mac (`ShareCardPanel`) waits 150 ms with the same counter,
skips a preview whose `RedrawKey` of selection, appearance and density is already drawn, and renders
the preview and the 2x file in detached tasks. Linux (`ShareCardDialog`) waits 120 ms with the same
counter, draws on a global queue, keeps the old picture until the new one lands, skips a key already
installed or pending, and caches its 2x export. In all three, the picture a press would not change
costs no raster at all.

## Dumping pictures to look at

`TAILSCODE_SHARE_CARD_OUT=<dir>` makes the Linux selftest write `<fixture>-<format>-<style>.png` for
every fixture and format (`TAILSCODE_SHARE_CARD_SCALE`, `_FIXTURES`, `_FORMATS`, `_STYLES` narrow it;
`_PRESETS` adds `<fixture>-<format>-<preset>.png` for each named preset, and `_MODULES` with
`_MONEY` adds `<fixture>-<format>-modules-<shown|hidden>.png` holding that set of tiles, trimmed to
the format's capacity, so one tile can be looked at with prices on and off; the default look per
format otherwise):

```
TAILSCODE_DEV_DISPLAY_NUM=75 TAILSCODE_SELFTEST_ONLY=share \
TAILSCODE_SHARE_CARD_OUT=/path/to/dir scripts/dev-linuxapp.sh selftest
```

`TAILSCODE_DRIVE=...:share=<fixture>` opens the share window on a fixture in the harness app. The
Mac and iOS selftests write the same `<fixture>-<format>-<style>.png` names; the narrowing,
preset, module and price options above belong to the Linux dump.

Fixtures (`ShareFixtures.names`): `rich`, `oneModel`, `twelveModels`, `longNames`, `noDaily`,
`localOnly` (every model free, local, so local-led), `localSessions` (a session-totals ledger: no tools, no clock),
`localMixed` (local-led: two codenamed models on the owner's GPU beside a little hosted spend) and `localSpeeds` (the same with measured speeds and context windows; the speed ledger of every fixture is private and emptied per call), `tinyWindow` (one active day in the week window), `partialCoverage` (two servers, one coarse, one not
counted), `quarter`, `year`.

## Tests that guard it

`ShareLayoutTests` (the full-length card unchanged block for block and point for point over every
fixture, canvases, no panel overflow, geometry, footprints, hero fit, accents; the hour strip as
twenty-four columns with four marks and one peak; the signature tile's real numbers), `ShareMoneyTests`
(a hidden card, caption, description and filename carry no currency and none of the money words;
prices shown keep the estimate everywhere it was; the choice is remembered and an unknown value
falls back to prices; the typed money rows are dropped whole; the clipboard and subject follow the
choice), `SharePresetTests` (the intimate modules' titles, symbols, footprint and priority; every
preset fits every format and fills only what the account has; `local`'s availability; Everything;
storage; the dice are deterministic, differ across seeds and never repeat the screen; the chip facts
are real and money-free), `ShareSelectionTests` (availability and reasons, capacity, dropping by
priority, toggling, per-format memory, persistence), `ShareCaptionTests` (X length, 280, honesty,
the description, the intimate lines, the work-led caption), `AnalyticsShareTests` (the original
Helsinki fixture). Linux: the selftest's `analytics share` check paints every fixture in every
format, walks the two intimate tiles, paints the same month with prices on and off, and drives the
share window's presets, chips, price switch and dice; the Mac's and iOS's selftests drive their own
screens the same way.

## Where the three clients stand

Linux is the reference painter: `AnalyticsCardRenderer.swift` walks the panels through Cairo and
Pango (tabular digits through `font_features="tnum"`) and `ShareCardDialog.swift` is the window —
format, presets, a chip per module with its fact, the price switch, the look, the picture drawn off
the GTK thread, Copy card and Save at 2x.

The Mac (`TailscodeMac/AnalyticsCardRenderer.swift`, `ShareCardPanel.swift`,
`ShareSheetContent.swift`) walks the same panels in AppKit and CoreText, with tabular digits from the
system's monospaced-digit face and Core's leading and ellipsis; the sheet on the shared `SheetView`
host carries the presets, the chips with their facts, the price switch and the dice, and `n share`
stages it. `ShareChecks.swift` paints every fixture on every format at 2x, asserts the size, ink in
every panel and nothing outside the panels and footer, paints the two strips, and drives the
sheet's state machine, its presets and its dice.

iOS (`Tailscode/Usage/AnalyticsCardRenderer.swift`, `ShareCardViewController.swift`) is the same
panel walk through CoreGraphics and UIKit, and the sheet carries the format picker, the presets,
the chips with their facts and reasons, the price switch, the look, Copy caption and the picture's
description on its accessibility label. A preset is a tile — symbol, name and what it puts on the
picture — laid in a grid whose columns decide the width, so a tagline wraps inside its tile and the
row never comes out ragged (one column at an accessibility size, three on a wide sheet); the picture
the modules already are wears the accent ring. A module is a capsule holding its symbol, its name
and the one value Core has for it, in tabular digits after the name rather than a label floating
beside the button, and the modules the account cannot fill are a bare outline under the row of a
footnote in Core's own words — a sentence inside a capsule is what used to wrap the capsule into the
next row. The chips are laid out by `StudioChipFlow`, which measures every cell with
`systemLayoutSizeFitting` and wraps it, and `ShareChipControls.swift` holds the two cells and the
grid; Save to Photos is the one accent-filled action pinned on glass, with Copy image and Copy
caption as quiet symbols beside it. `Tailscode/Usage/ShareCardChecks.swift` paints every fixture,
drives the screen behind `TAILSCODE_SHARE_CHECK=1`, measures every chip and tile against its own
content and asserts the bar never sits on the list, `TAILSCODE_SHARE_CHECK=settle` hosts the sheet at
fourteen phone, Duo and iPad sizes in every format and at four type sizes and asserts it settles in a
few passes and stays still (about two minutes), and `TAILSCODE_SHARE_SCREEN_OUT=<dir>` writes
the sheet and its whole controls column as pictures; the app's manifest answers `usageAnalytics` as
implemented.
