# What a chat shows of the pictures an agent works through, and the icon everything wears

Asked for on 2026-12-24: pictures vanished as they were opened; a turn that works through tens or
hundreds of pictures should show where it got to and keep the way there behind a button; the viewer
should be better; and an icon should be the person's to choose, for a model or for everything a
company makes, with a small one in its corner.

## 1. Why a picture vanished

An agent draws a picture, looks at it, draws it again at the same path and clears its folder when it is
done. Everything that showed it read the path:

- **The server** proved a made picture by the file at its path, so every earlier pass was the last one
  and a cleared one was no longer in the conversation the next time it was read. `PictureShelf`
  (tailscode-server 1.88.0, over `MadeMedia.keeper` in Kit 0.111.0) keeps each picture as the call that
  made it or looked at it left it, and `/files/raw?path=…&rev=…` answers with that copy: fourteen days
  since it was last shown, 1 GB, least recently shown first.
- **The clients** filed a picture by its path, so the thirtieth version was drawn with the pixels of the
  first; `PictureFiling` files it by its address, which names the call.
- **A press asked the server again** for bytes the device already had, and a refusal took the tile off
  the transcript in front of the person. `MediaMisses.hold` says a picture that has been drawn once
  stays, the viewer opens on the small copy while the whole one comes, and one the server no longer has
  is shown from the device's copy and says so (`ViewerWords.gone`).

## 2. The newest, and what the model saw

`TurnPictures` (Core) decides once for all three clients. `PictureSeries` reads which files are versions
of one picture from their names. A turn that has ended shows the pictures its closing words name, or the
newest version of each where they name none, or only the last call's where that is more than six. A turn at
work shows only what its words name by where it is: until 2027-01-02 it showed its six newest and every
video, and a page being built filled the chat with its clips. Videos and songs follow the same rule,
decided with the pictures, and one packed twice (`intro.av1.mp4`, `intro.mp4`) is one clip. Pictures are
drawn where the turn made them and never moved up to a card; consecutive ones fold into one strip where
they stand. Everything the turn made or looked at but does not show stands behind one line after the
message its first picture stands in, "What the model saw 29 ›" (`PictureFeedLine`), and a turn with
nothing left out has no line.

The line opens the feed: newest stretch first, each under what the agent said before it, with the
version on each square, a frame round those the chat shows, and All, Made and Looked at where there
is more than one kind. Short stretches share a row on a wide window (`PictureFeedFlow`). It follows a
turn at work without moving what is being read. A picture opened from it opens over everything the filter
shows, in the order it was made.

A turn is decided again only when one of its messages holds something new (`TranscriptScans`), since the
transcript is read for every word.

### 2b. The story (beta)

Asked for on 2026-12-29: the feed was a grid of squares under whatever the agent had last said, and a real
turn of 884 pictures was 448 headings over them. It opens now on a story, named by Apple's model on an iPhone, iPad and Mac and by Your model on Linux.

**Who does what.** Three models were tried on real turns first.

- *Apple's in the device* finds scenes badly (five scenes of one picture each) and repeats the log when
  asked for a sentence, so the code cuts the scenes where the agent spoke and it only names them: 1.1 to 3 s
  on an iPad mini. The sentence under a name is the agent's own. It can be shown pictures; being shown them
  made its answers no better and cost half as much again.
- *A server's* finds scenes well (a 35B in about a second, a 4B in 4 to 8), and is never asked on an Apple
  device: the person decided the same day that a page opened this often must not keep their GPU at work.
- *With no model* the same page stands on the agent's own words, which is also what is there while one reads.

**Linux** has no model of its own, so since 2027-01-02 **Your model** names the scenes there, at the person's
word. It only names them, as Apple's does, whatever its size: the page is whole before it answers and nothing
moves when it does. What keeps it from being at work all day (`PictureDirector`, `asksFiled`): a stretch is
asked about only when the reader stops within a screen of it (`near`), so one flown past costs nothing, and
once, its names kept on file; a model its server would have to load is left asleep; and In short's switch and
rules hold. Asked for a list of names, a
4B named the sixth thing that was said for the sixth scene; asked for each under its part's own key, with like
pictures read as one line and no sentence said twice, its names fit and it reads two fifths less: 60
pictures in six scenes take it 0.6 to 1.3 s.

**While it reads** the head keeps the room of the title and the sentence, a Before keeps its place at its
After's shape, and the words that are about to change breathe (still where the desk allows no motion). Words
fade into the ones they replace, a picture fades in where its place already was, and what has to move glides
there on the frame clock in 260 ms with what is being read held still. Only what is near the screen is built;
pictures are asked for eight at a time from the middle of the screen out (a fast scroll over 420 left the ones
it stopped at behind hundreds) and handed to the graphics card about one leading picture a frame; text is
measured once a width, and the squares are not built until they are asked for. `picturesdemo=<folder>`,
then `feed`, `feed=story|unfold|scroll:<n>`, and `feed=bench:<seconds>` for the frames.

**What the model reads** is what the agent said, the pictures' file names, what each step was for and what the
person asked: never a picture, a path or a tool's output, with secrets out. When it may is In short's rule
for the device, read from its desk, and only while the page is open.

**A long turn** is cut into stretches from its first picture on (`PictureReel`), so one that grows only adds
to its last. They are read newest first, because the page is.

**The page** (`PictureStoryLayout`) is one piece of arithmetic for every client. A picture leads at its own
shape; Before and After stand on the first and the last version of one picture in a scene, once both shapes
are known to agree; a picture that is gone leads nothing while its scene has another. `s` is the story, `1`
`2` `3` the squares.

## 3. The viewer

- A strip of all the pages at the foot, which follows the pager, takes a tap and is dragged or thrown.
- What the picture is, under its name: version 5 of 9, made or looked at, by which call.
- **Versions** (`v`) keeps to the versions of this picture, at the same zoom and the same place in it, so
  two of them are compared by turning a page. Again, and it is back among all of them.
- **All pictures** (`a`) opens the feed of the turn it is from.
- The neighbours of a page are fetched as it settles.
- While a picture covers a chat on the phone, the chat stands still (`ScreenCover`): it is not drawn, what
  streams in is kept back, and it is drawn once when the picture has gone home. The dropped frames of a
  pinch were the chat's, never the picture's: its running card was laid out again every second and with
  every state, 10 to 20 ms each. **A clock added to the chat asks `isCovered` before it draws.** Live Text
  is laid over a picture only while it is on.
- `TAILSCODE_VIEWER_BENCH=<seconds>` with `--demo TAILSCODE_OPEN_SESSION=demo-c3` zooms and pans three
  pictures over a working chat and writes `VIEWER_BENCH` lines. iPad Pro M1 at 120 Hz, 2026-12-24: 2 to 6
  late frames in every three seconds and a worst one of 22 ms of main thread, now none and 4.7 ms; iPhone
  XS worst 17 ms, now 1.8; the app's processor time more than halved on both. The gate is `late=0`.

## 4. Avatars

What the app calls an avatar was an icon until 2026-12-26; the wire, the stored keys, the staging switches and the names in
the code (`MarkLook`, `/choices/icons`, `icon=`) still say icon and stay so. Packs, and how one is made, are in
`docs/avatar-packs.md`.

`BrandMark` says who somebody is and never changes: which models are one house's, and which agent is
that house's own, are read from it. `MarkLook` is what they wear: a character and, in its upper right
corner, a second one. **A place that draws an avatar draws a look; a place that reasons reads the mark.**

Each character is a drawing in one ink and a sculpture made in Blender, both moved by one rig; which of the two is
seen where, what ships and how one is made is in `docs/sculpted-icons.md`.

`MarkLooks` holds what the person chose. The most exact choice wins, for the avatar and for
the decoration each on its own:

1. one model, by the words it is known by, whichever service it is reached through. A choice for an alias
   (`opus`, as a server lists it) is worn by every version that goes by that word (`claude-opus-5-6`,
   `opus[1m]`), since a chip calls them all Opus; a choice for one version is that version's alone;
2. a house: a maker (every model it makes), a service, or an agent. An agent whose model nobody knows, in
   a bookmark or a chat left to the server's own pick, wears its own house's (`BrandMark.home`): Claude
   Code wears Claude's;
3. the pack worn whole (`MarkLooks.pack`): what it has for the model, or for the maker;
4. for a corner nobody chose anything for, the rule in Settings: the agent running the model where it is
   another house's, the service it is reached through, or nothing.

So a person can turn all of Claude into a dragonfly, single Opus out and hang a koala on that one, and
none of them undoes another. Settings, Avatars lists them all; a model's own menu in the model list
has Change Avatar. The picker (`MarkCatalog`, `MarkSlot`) shows the look on a stage and the app's own 65 characters
in three shelves with the packs' after them, with Automatic, None and Reset. Every place that wears one redraws on
`MarkLookStore.didChange`, the Colosseum and its raid through the tower's board. A character's colour keeps clear of the fire its
effort burns in: gold, crimson and pale blue on a dark canvas swallow a character of their own colour, so
none is yellow, tan or sky blue there, and a new one is picked against `BrandMarkTests`, which measures
every character on every level's flames in every theme. A crest is copied with
`AgentCrest.wearing` and an invented one is made with `AgentCrest.dressed`, never put together from its
parts, which loses what was chosen. An avatar is looked up by the model's id and its door, never by the word
on a chip, which several models share. Whatever keeps what it drew, a list made ready before its press
or a row skipped because it says the same, compares the choices too (`ModelChooserAsk.looks`,
`PartyInputs.looks`, `AgentCrest`'s `dress`): a row reads the same whatever it wears.

### The same on every device

A choice made on one device is worn on all of them. The servers keep the choices and so does each device
(`MarkLookLedger`): every choice on its own, under the thing it was made for (`house:claude`,
`model:claude-opus-5-6`, `corner`, `pack`), with the moment it was made, or as taken back. `MarkLookSync` sends
the whole of it, a few kilobytes, to every server the person has (`PATCH /choices/icons`,
tailscode-server 1.89.0), and is answered with what the server holds then. The later choice stands key by
key, on the server and in the app by one rule (`SharedChoice.stands`), so the order nobody can promise
does not matter: a phone that was away, a server that was asleep, two servers that never talk to each
other and only share a phone.

- It asks at a launch, when a server is added, when the app comes forward, 1.2 seconds after a choice, and
  when a server says `choices` on its stream because another device chose something (`MachineFollow`). An
  open app wears it about a second and a half after it was chosen.
- A new choice is always later than the one it replaces, whatever the clock says, so a device whose clock
  is slow can still change its mind.
- Avatars chosen before this have no moment and count as the oldest there are: they are kept wherever nothing
  else was chosen, and undo nothing.
- The server reads none of it, and a character this version does not know stays in the ledger as it was
  written. So a newer app's avatar survives an older app and an older server in between.
- Checks and staged screens dress models with `MarkLookStore.pose`, which writes nothing and tells no
  server. `MarkLookStore.update` is the person's hand and reaches every device they own.
- Server keys and stored keys are read by every later version: added to, never renamed.

## 5. Looking at it without an agent

`PictureWorkDemo` stages a turn from a folder: `home@3.png` is the third version of `home.png`, and
`ref-*.png` were only looked at. A `turn.json` beside them holds what the agent says between the pictures
(`PictureWorkScript`), and under `told` what Apple Intelligence on an iPad made of it. With that, the story's page
on the iPhone and the iPad is written by a stand-in (`PictureStoryStage`), anew at every launch: a simulator runs on
the model of the Mac under it, and where that one is missing the page never leaves the agent's own words.

- iPhone and iPad (DEBUG, `--demo`): `TAILSCODE_OPEN_SESSION=demo-c3 TAILSCODE_STAGE_WORK=[open:]<folder>`,
  with `TAILSCODE_OPEN_PICTURE=feed[:<n>]` or `versions[:<tile>]`; the avatars with
  `TAILSCODE_OPEN_SETTINGS=1 TAILSCODE_OPEN_SCREEN=icons[:<company or ~model>[:<character>[:<decoration>]]]`,
  `pack:<pack>[:worn]` or `avatar:<character>[:<level>]`, and the whole app in a pack with `TAILSCODE_WEAR_PACK=<pack>`,
  in the demo's mix with `mix`, in the app's own cast with `cast`, or in `local`,
  models nobody makes, which is what a store's picture of the page shows. The demo world wears the mix unasked.
- Mac: `--open icons[:pack:<pack>[:<character>[:<level>]]]`, or `--open icons:worn:<pack|mix|cast|local>` for what the whole app wears.
- Linux: `picturesdemo=[open:]<folder>`, `feed`, `viewer=versions|feed` and `icon=…` in `TAILSCODE_DRIVE`
  (`icon=pack:<pack>`, `wear`, `avatar:<character>`, `level:<n>`, `give:<title>`, and `staged:<pack>`, `staged:mix` or `staged:cast` for the whole app in it).

An image asset that is handed images without their scale gives them back at one pixel to the point: a
decorated icon on the phone is registered for light and dark with its scale (`BrandMarkImage`), and
`PictureAlbumTests` holds the size.
