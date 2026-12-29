# The bar over the message box

The row of pills over a message box, a chat's and Home's, holds what the person put there. Untouched it is what it always was: every reading in a chat, and on Home the pills a message cannot do without and no more.

## What it can hold

`BarButton` in Core is the list, in five groups:

- **Readings**: preview, agents, background work, the goal, context, when a limit runs out, cache, cost, the repository, chapters. One shows itself only when it has something to say.
- **Replies**: Status?, Resume, Try again.
- **Into the message**: photos, camera, a file, the clipboard, the command list.
- **Actions**: copy the answer, find, share, files, terminal, compact, a goal, a call, save, archive, fork, a new chat here, hand off, ask later; on Home the quick ask's actions.
- **Go to**: the newest message, the top, the previous prompt, the pull request; on Home the Studio, what is scheduled, usage; the Colosseum from both.

Besides those, the person's own words. In a chat they either leave at the press, a slash command as the command it is, or are written in the box at the caret. On Home they are always written in the box, because a send there starts a chat somewhere.

## Rules

- **Nothing moves under a finger.** What the person presses is put before the readings that trail it, because those come and go. A button that cannot do anything right now is dimmed in its place; one this chat can never use is not there.
- **A pill repeats a control, it is never a second way of doing the thing.** Each calls what the menu or the key calls, `SteerGate` included, and what is in the box stays there when a pill sends.
- **No chrome nobody asked for.** Status? and Resume are offered and never standing by themselves. Home shows no edit glyph until it holds a pill of the person's.
- **The stored names are for good.** `BarButton`'s raw values, `BarItem`'s keys and `tailscode.composerBar.*` are added to and never renamed. A name this version does not know is kept in its place and not shown. A reading that a later version adds comes to the bar by itself, and one that was taken off stays off.
- **What a person keeps sending is counted on the device** (`OftenSaid`: whole messages of up to 24 characters, never a command, three times to be offered, forgotten after two months), and not at all in the demo world.

## Changing it

One page (`BarEditorViewController`) for both bars. The card at the top is the bar: hold a pill and drag it, press it for its options, press its cross to take it off. Under it is everything else it could hold, and a press puts one on. It opens from the glyph at the end of the bar, from a hold on any pill, from the plus in the box, from the chat's own menu and from Settings.

## What looking at it changed

- A pill put on the bar went to its end at first. With ten readings before it, it was off the screen in the very chat it was added in.
- The line under the card was the bar section's footer, and the next heading stood against it. It belongs to the heading of the section after.
- An empty bar and a pill wider than a phone's line both ended the app, because a compositional layout refuses an item its group has no room for. `BarPillTests.theEditorHoldsEveryPillInALine` lays out both, down to 320 points and up to the largest letters.
- Putting a dragged pill down stores the order, and the store's notice asked for a new snapshot while the drag's own was being applied, which also ends the app. The editor lets the drag land first.

## Not there yet

The Mac's and Linux's bands over the box are one line of text and not pills, so both answer `.gap` for `composerBar`. `ComposerBar`, `BarButton` and `OftenSaid` are in Core and wait for them. A bar is each device's own and is not carried to another.
