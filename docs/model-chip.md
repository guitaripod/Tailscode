# The model leaves the box

Asked for on 2026-12-23, once the levels had become keys of the keyboard (`docs/keyboard-levels.md`):
the model and the level in the message box are now half said twice, so what should become of them;
the full model picker is liked and the small one "always felt lesser and without all the cool brand
icons"; where does the way to another model go; and does the box look more streamlined without it.
Answered with one picture, and then: build it as in the mock.

## What was looked at

- **The box**: a field over a row of the plus, the model pill, the microphone and Send. The row was
  there for the pill. Without it the three buttons fit beside a line of words, and the box is 52 pt
  tall in place of 96.
- **The pill with the keyboard up**: its level half says in five bars what the lit key two
  centimetres below says in a word, a face and a light.
- **The two pickers**: a press on the pill opened the party, a sheet of six cards wearing a coloured
  ball each, whose last row opened All models, where every maker has its mark. The small one was a
  stop on the way to the one people wanted.
- **The strip over the box**: context, git, a goal, what a chat waits on. It already says what is
  true of the chat, and the model is that.

## The design

### The box is one line until the words need two (`PromptShape`)

| Shape | When | Where things stand |
|---|---|---|
| **Line** | empty, or words that fit beside the buttons | `+`, the words, the microphone, Send; 52 pt, round at both ends |
| **Page** | words that would wrap, a new line, a dictation's row | the words take the whole width, the buttons a row beneath |

- The buttons keep their places against the box's bottom corners in both shapes, so a box that opens
  grows upward from under the same thumb.
- A box goes back to a line only once its words would fit it with room to spare: a word typed and
  deleted at the edge does not fold and unfold it.
- Chats and Home share the seats (`ComposerSeats`) and so cannot drift apart.

### In a chat the model is in the bar (`ModelBarView`)

First it led the strip over the box, pinned while the facts scrolled out from under it, with the level
spelled beside its bars. Marcus on it, the same day: *I don't need to see the effort name in the pill …
the navbar has a lot of empty space on the right of the title view. A custom fitting view for model info
with details? Then we don't need the pill.* So the strip is facts alone, all of which scroll, and:

- **At the bar's end, the face in its middle.** They stood side by side in the middle first; since 2026-12-24
  the face is the phone's title and the model its trailing button, on the bar's own glass. Nothing else is
  there: the `…` and the call button took the room its name needs and pushed the face aside, and the face's
  own menu holds all they held. An iPad has no `…` either and keeps the call button; the bar down the side
  of a Duo has the system's own `…` and is too narrow for the model, which stands beside the face there
  (`ChatViewController+ModelItem`).
- **What it says.** The maker's mark, the model's word or the name it was given in the
  party, and under it the level in bars and how many tokens the model holds; in a wide window the server
  too. Who answers, how hard and with what are one glance, at the top, where they do not move.
- **It fits the bar it is in** (`ModelBarView.fit`). A bar that runs short is given back the server, the
  window, the bars and then the name, until the mark stands alone. A name longer than its room is set
  smaller to fit it first (down to `0.6` of its size) and cut only at the smallest it may be, so a long
  name a person chose is never mid-word for nothing. It is never wider than what the face leaves
  of its half (`giveModelRoom`), and the back button is its arrow alone, or the bar moves the face.
- **One zone.** The level is not set there: it is a key on the keyboard, a tile on the list's own card,
  `/effort`, or a chord. To a screen reader the view is adjustable and steps the
  level itself.

### The list opens as a sheet, from a finger down (`presentSwiftly`)

It used to be at rest in its first frame, which read as a cut and not as a sheet. Now it rises like any
sheet, sooner and faster: it leaves as the finger lands, not as it lifts, and it is up in a quarter of a
second. `SwiftRise` is the presentation's own animator and moves a picture: the sheet stands at rest from
the first frame and the render server plays the travel. The system's rise lays the sheet out again for
every frame, and its pace cannot be set.

It has to be a presentation with animation. Presented without one and moved afterwards, the sheet looked
the same until a keyboard was up: UIKit then takes the keyboard off the screen between two frames, with
the light of the levels bare for one of them, and putting the keyboard down first only gives it two
frames of its way. As an animated presentation the system slides the keyboard away under the sheet,
darkens the page with it and gives the keyboard back afterwards, all without a line of ours.

The price is the swipe that stepped through the party along the pill: a finger that opens the list as it
lands has no swipe left to make. The party is the first thing in the list.

### The list itself, polished (2026-12-24)

- **A search has the screen.** The level's card goes with the party while somebody searches, and a drag of
  the list puts the keyboard down. The field corrects and capitalizes nothing: an id is not a word.
- **A miss does not pick.** A row closes the list, so the star and the chevron on it are 44 pt targets
  (`RowMarksView.height`, `ModelPickerPolishTests`).
- **Said once.** On a phone a row draws the level only where a pick would run at another than the chat's
  (`saysLevel`); the same bars on every row of the catalog took the line under the name in two.
- **One edge.** A heading's chevron is at its end, so every mark and word begins on one line, and the week's
  suggestion ends in a cross, which is what folding it always meant.
- **The list opens on models.** The masters stand after what is the person's own and lead only a search that
  names one. The lane opens on the slot in use, wherever it is.
- **The bar is the search's** since 2026-12-26, and Show more and Fold all are in its menu.

### The head goes up and stays up, and the rows are shorter (2026-12-26)

Asked for as *polish how the header behaves on scroll, more compact, more information dense*. The head was
the party, the level, the servers and the providers in one block that came back whole on the first move up,
over the very rows somebody had scrolled back for, or stopped half way with a strip of chips cut in two.

- **One rule for the head** (`placeBand`): where it stands follows from where the list is and nothing else. The
  party and the level are the first thing in the list and scroll away with it; the strips of servers and
  providers stop under the bar and stay, a line under them once rows go beneath. Nothing comes back by itself.
  A phone on its side keeps none of it.
- **A pinned chip does not move under the finger** (`keepingFilters`): the rows it picks begin right below it,
  however few they are.
- **The search is the title** (`ModelPickerSearch`). Fold all, the week and the guide are one menu beside the
  close button, which gave the list the row the field had. A search has Cancel there and nothing else, and the
  field says which slot is being filled.
- **The level's card is two lines**, what the level means beside the model's name; a party tile is three, its
  bars on the mark's line.
- **A row is as tall as its star needs** (44 pt), and carries at its end how much the model holds over what a
  million tokens in and out cost (`ModelChooser.figures`, `FiguresMark`).

### Home has a strip of its own (`HomePills`)

First its box kept a lane over the words, for the lane, the place and the model. Marcus on it, the same
day: *the home composer could have those extra items as pills because the composer's other modes have
pills above the composer too*. So the box is a chat's box, one line of 52 points, and a row stands over
it where a chat's strip stands:

- **It reads as a sentence.** What the message is (Chat, Ask, Image, Video), where it goes, who answers
  and how hard. The lane leads and stays; it wears the accent anywhere but in Chat.
- **One row in every lane.** The settings of a picture and of a video had a row of their own, in taller
  glass buttons, over the box's lane. They are pills in this one, after the machine, and scroll out from
  under the lane as facts do in a chat. Ask adds its Actions.
- **Every pill there is a choice**, so all of them wear one fill (`ChatChrome.boxFill`), a shade
  quieter in light, where a whole row in one grey read as heavy. Since 2026-12-29 a chat's facts wear it
  too: Marcus on the two, *these pills look better with their bg on home than inside chats*. None has an arrow to say so.
- The place is what is cut short when the row runs out of room, never the model. The level is in its
  bars and their colour alone: a word beside them cost the machine's name its end.
- **A finger drawn along the row only scrolls it.** The level's bars used to take that finger and walk the
  levels with it, so moving the row could change how hard the next message thinks. Marcus on 2026-12-27:
  remove it. On 2026-12-28 the tap that opened the rail and the hold that charged went too: *effort is
  changed with the keyboard slider*. The bars set no level, there or on the new-chat sheet.
- **The whole pill opens the models**, its bars too, since 2026-12-29: the list has the level's card.
- **A pill is easier to hit than it is large** (2026-12-29): drawn at a fact's 24 pt, it is reached from 16 pt
  above to the box 8 pt below, and the air between two pills is the nearer one's. Drawn at 36 pt for a day's
  build, Marcus's answer was *don't make them bigger in size*.
- What shows after the last pill is the board, and a press there is the board's.
- **The row is the new lane's at once.** Every pill has its place and is pressed there from the first
  frame, and only what the last lane did not have fades in. The first build hid and showed pills inside
  the lane's spring: a stack view counts what it is told to hide in an animation, so a few walks through
  the lanes left a lane without its settings, and until the spring had landed no pill could be pressed.

### One list, with the party at its head (`PartyLaneView`)

- The press opens the full list at once. The party is a lane of tiles over it: the maker's mark, the
  slot's number, the name, the level in bars, and the one other thing worth a word: what stops a take,
  else the model behind a given name, else the server a take would move to, else the level. The slot
  the chat runs is ringed.
- Three tiles to a phone's width and the next one showing, which is what says the row slides; all six
  side by side where they fit; one low row while the party is empty or the phone is on its side.
- **Edit** unfolds the same tiles into a grid where each is renamed, given another model or level,
  carried onto another to swap, or let go.
- **Filling a slot** turns the list itself to that slot (*Pick a model for slot 5*, the slot lit) and
  the next pick goes there. No second list opens over the first. A model can also be dragged from the
  list onto a tile.
- Searching puts the lane away: what was typed is answered right under the field.
- News about models stands under the tiles as one line with its two presses, and its heading opens
  the rest: the list is what the sheet was opened for.

## What looking at the real thing changed

- Home's lane said *Auto server* and cut *pulse-server · studio* to *pulse-server · s…*. The word went.
- The list opened scrolled to the row in use, which under a taller head left half of another section
  showing. Under the lane it opens at its top; the card over the list names the model in use anyway.
- The light round the box jumped to its new size at once while the glass was still growing, which
  nobody saw when a box grew by one line and everybody would when it opens to a page. It now takes the
  box's own motion (`ComposerAura.carry`).
- A stack view that takes a row in while it is animating measures it at nothing, so Edit's hint had no
  room. Rows take their place at once and fade in there (`PartyLaneView.stand`).
- Three lines of model news pushed the whole list off a phone. One stands, the heading opens the rest.
- A row scrolling away under the head came out again above it, a slice of it between the search field
  and *Party* (`placeRoof`).
- The keyboard went away a second after a model was picked while writing. UIKit gives it back as the
  list closes; then the list was made ready again under the screen, and a navigation controller laid
  out in a window for the first time gives the keyboard to its page. A list that is only waiting is
  refused it (`ModelPickerViewController.canBecomeFirstResponder`). Starting to write in a chat just
  opened met the same thing.
- Three tiles across a phone on its side broke a model's name in two. Flat tiles are wider and say
  one line.
- Filling slot 5 left slot 5 out of sight, offered the server's default, which a slot cannot hold,
  and showed two ways to stop. The lane brings the slot into view and keeps its own *Cancel*.

## What it costs

An iPhone XS, the build before and the build after, minutes apart. Milliseconds, median, the first
after launch in brackets.

| | before | now |
|---|---|---|
| Home: press to the small sheet, then to All models from it | 102 (119), then 68 (78) | |
| Home: press to the whole list, the party at its head | | 95 (118) |
| A chat: the small sheet, then All models from it | 113 (125), then 82 (74) | |
| A chat: the whole list | | 118 (128) |
| A key in a short message | 10.2 | 9.0 |
| A key in a 3,000-character draft | 15.2 | 15.3 |
| A key in the same draft with ink in it, five runs each | 15.5 to 18.1, and one of 2.9 | 16.7 to 17.6 |

The list with six tiles over it is in place in the time the six cards took by themselves, and the
second press is gone. To measure again: `TAILSCODE_PICKER_BENCH=8` and `TAILSCODE_COMPOSE` with
`bench:` (`docs/input.md`).
