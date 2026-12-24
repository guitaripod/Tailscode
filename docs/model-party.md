# Party — six models you carry

Asked for: the model picker gets a section of six slots you can pin models into, each with a nice card, inline rename and the like, shown on the first popup, which can be bigger. Same order as the other design docs: **look** (§1), **design** (§2–§4), **implement** (§6). The canvas is a private Claude artifact: https://claude.ai/artifact/VgGpzQ1LHfFk5UvYMDmvam.

On the iPhone and the iPad the party has no sheet of its own since 2026-12-23: it is a lane across the head of the full list, with the makers' creatures on the tiles (`docs/model-chip.md`). What a slot is, everything below about it, and the desks' popover stand.

## 1. What I looked at

Pins already exist (`ModelPresetStore`: a model plus a level, up to twelve explicit pairs, with stars (`ModelFavoritesStore`) as pairs that keep the level), and they are cycled by swipe and ⌃⌥1–9. They are unbounded, nameless, and the first popup that shows them is a system menu (`UIMenu` on iOS, a plain menu on the desktops), which cannot draw a model as a thing: no colour, no level, no room for a name.

## 2. Design

**The party** is six slots, always six, filled or hollow. A slot is a model at a level (a `ModelPreset`, so a tap is one decision, carried onto the model's own levels) and, if you like, a name.

- **It is what the model pill opens.** A sheet with a custom height on the phone, a popover on iPad, Mac and Linux: a grid of six cards (two by three on the phone, three by two on the desktops), then *Recent* (two chips) and *All models…*, which opens the existing chooser. The quick menu's content is not lost: other machines' models live as slots (a card wears its machine), recents are the chips, everything else is *All models…*.
- **The card is a character.** The creature drawn for the model's maker stands on it in its own colour (`BrandMark`, `PartyMarkView` on the Mac, `PartyFigure` on Linux), the same one every list shows; the bars are the level in the model's house colour (`ModelNeedles`), the halo and *IN USE* mark the slot the chat runs, and it breathes only while a turn runs (`ActivityMotion`; stillness is settled). A slot on another machine wears that machine's name; a slot whose machine does not answer is dimmed and says so.
- **Edit in place.** *Edit* turns the cards editable: tap the name to rename it where it stands, tap the creature to step the level through the model's own levels, drag a card onto another to swap, ✕ to put it back in the box, a hollow slot says *Fill slot n* and opens the chooser in fill mode. On the desktops ⌘E edits, F2 renames the focused card, Delete releases. The desks dropped Edit for a menu on the card; see `docs/model-switcher.md`.
- **Fill from anywhere.** *Add to party* on any model in the chooser, at the level a pick of it would run at, takes the first hollow slot; with six full it shows them and asks which one makes room. Pins and stars made the old way keep working and are the box.
- **Chords and swipes.** ⌃⌥1–6 take slot n, ⌃⌥→ walks the filled slots as a ring, a toast says what was taken. An empty party falls back to the pins, exactly as today.
- **Names** are up to 24 characters and wrap rather than cut; empty the field and the model's own word returns. The pill keeps saying what actually runs.
- **A slot is its door.** The same model through two providers is two accounts, so a slot is read on a machine that runs it through the provider it names, and only when none does on one that offers the id through another (`ModelPresetCycle.locate`). Where a server has several doors the card says which one under its title, a recent chip says it before the server, and the pill says it on hover.
- **A slot has a home.** Every placement records the server it was picked on (`PartySlot.home`), and *Runs on* on the card's menu files it on another, lists each server that runs the model with its door and use, and offers *Wherever I use it most* to file it on none. The card names that server, so filing it elsewhere is something you see; a take of it still stays in the chat in hand when that chat's server runs the same agent through the same door (`ModelRoutes.choose`), which the menu says with *now* beside that server. Which server that is, when several have the door, is the slot's home: `docs/model-switcher.md`.
- **A slot on another machine** asks first and carries the conversation, as *Continue on…* does (`docs/model-carry.md`), or re-aims the Home composer.
- **First launch.** The party is empty: six hollow slots on every client, never filled from the pins or stars. An empty party rings through the pins, as before there was one. A device that ran an early build and still holds exactly that fill has it let go once.

## 3. Not in this

Sharing a party between devices, a party per project, auto-filling, your own icon or colour for a slot, more than six. The party is this device's, like the pins.

## 4. Where it lives

Core, toolkit-free, so three clients agree:
- `ModelParty`: six `PartySlot?` in `tailscode.modelParty` (JSON, empty until the person fills a slot): `slots`, `presets`, `place`, `replace`, `release`, `rename`, `setEffort`, `swap`, `move`, `slotIndex(matching:effort:)`, `ring()`, `didChange`.
- `PartyReading.cards(slots:sources:current:)`: six `PartyCard`s with the title (name or the model's word), subtitle, level bars, house rank, machine, in use, away.
- `ChooserContext.party`: a pick fills a slot (the consequence line says so on every tab).
- Linux `SettingsFile.capturedPrefixes` gains `tailscode.modelParty`, or the party is never durable there.
- Parity: one capability, `modelParty`.

## 5. What looking at the mocks changed

The mocks drew each model as a coloured ball with a button at its heart, which is another game's thing and went on 2026-12-24: the makers' creatures stand on the cards now, on every client. The shipped surface is `docs/model-switcher-mocks/linux-party.png`.

- *IN USE* sat on top of the model line in the first card; it moved to the corner beside the slot number.
- The machine chip collided with a long name; it now sits bottom-left, under the model line, and the cards grew to fit it.
- Three Recent chips wrapped two of their names; two chips fit.
- The release badges were clipped by the card; the card no longer clips.

## 6. Implement

1. Core: `ModelParty`, `PartyReading`, `ChooserContext.party`, `SettingsFile` prefix, tests; parity case first.
2. iOS, Mac, Linux in parallel: the party surface from the pill, edit mode, Add to party, fill mode, chords and ring, parity answers.
