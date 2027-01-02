# Studio — the image and video suite, looked at, thought through, designed

Order of work, as asked: **look** (§1), **think** (§2–§4), **design** (§5–§8, with the mocks in `docs/studio-mocks/`), then **implement** (§9). Nothing in §9 starts before §1–§8 are written down.

## 1. What I looked at

Screens captured from the code as it stands, against the mock ComfyUI (`scripts/mock-comfyui.py`) and the staged forge states:

| Client | Image | Video |
|---|---|---|
| iOS (sim, `TAILSCODE_OPEN_IMAGE`, `--video`) | A modal "Image": title, one line of machine facts, an almost empty white stage card holding a green dot and the prompt while it waits, the machine's shelf of six pictures half hidden behind the composer, a one-row scrolling chip bar, Stop. | A modal "Video": a grey stage with a dot and "Second pass", a percentage badge and a bar below, the prompt as a caption, Size / Length / Smoothness / Seed chips whose values are cut off by the bottom bar, Stop. |
| Linux (harness, `draw`, `forge`) | A pane: "Nothing painted yet", four starter cards, a four-across shelf of the machine's pictures cropped at the foot of the pane, then a chip row (engine, aspect, megapixels, Enhance, Helper, Add a reference, More), the words box, Generate and a one-line cost note. | A pane with the full set: stage with the live sketch, Enhance + rewrite card, start-from picture, continue-a-clip, sound. |
| macOS (`--open forge:drafting|running|done --shot`) | **Nothing.** The image suite does not exist on the Mac. | A sheet with a black rectangle for a stage, a right-hand column of stock controls that overlap their own labels, a row of tiny text-only shelf chips, a "Done" button stranded in the bottom corner, a lot of unused window, no Enhance, no live sketch, no start-from. |

## 2. What is wrong, in order of how much it costs the person

1. **The stage is the point, and it is the emptiest thing on screen.** A render is one to two minutes of somebody's card. For that whole time the Mac shows a black box with a film glyph, and the phone a grey card with a dot. The machine *is* sending the picture as it forms (ComfyUI streams a sketch every sampler step; `ImageGenPreviewFrame`, `ForgeJob.sketch`) and only Linux draws it.
2. **Two surfaces for one machine.** Image and Video are separate windows with separate machine bars, separate shelves and separate vocabularies for the same ComfyUI (`ImageGenDoor` already inherits the video renderer's address because one ComfyUI holds both model sets). A person who paints a frame and then animates it crosses two doors.
3. **The controls are a form, not a brief.** The Mac's right column and the phone's chip bar present the same nine decisions as a stack of boxes. Words — the one thing a person actually writes — get the same visual weight as the seed.
4. **The shelf is an afterthought.** What the machine has made is the account of the work, and it is drawn as text chips (Mac), a strip hidden behind the composer (phone) or a grid cropped by the pane edge (Linux). Thumbnails of pictures and clips are the entire value of a shelf.
5. **A finished picture does not say what can be done with it.** Save, share, copy, again, edit this (`ImageGenAction`) exist; nothing on the stage offers them where the eye already is.
6. **Facts the person needs are buried.** Whether this machine can paint Quality or only Speed, whether it is asleep, how long this will take: one grey line in a subtitle.
7. **The Mac has no hands.** No keyboard (generate, stop, walk the shelf), no drag of a reference in, no drag of a result out, no menu.

## 3. Principles this design holds itself to

- **Stage first.** The output owns the window. Everything else supports it; at the default size the stage is at least 60 % of the area.
- **The brief reads like a sentence**, left to right: [start from] [words] [how] [go]. The words box is the largest control on the page.
- **One shelf.** What this machine has made, newest first, always with its picture; the picture just made is on stage and in the shelf at the same time, so the session and the machine's folder are one thing (`ImageGenLibrary` already says this).
- **Narrated, honest waits.** Words from Core's `ImageGenProgress` / `ForgeJob`; a bar only from the sampler's own count and never sitting at zero; the sketch when the machine sends one; nothing invented. Work breathes on one slow swell, a settled state holds perfectly still (the activity doctrine).
- **Same words, same order on every desk** — the fields are Core's (`ImageGenField`, `ForgeField`), and so is every sentence. A client decides how a thing is drawn, never what it is called.
- **Closing never stops the work.** The job lives above the surface; the surface says so and finds the picture exactly where it was on return.
- **Chrome follows the platform contract.** Mac: opaque canvas for content, glass only for the one floating control layer, never stacked, no `NSVisualEffectView` backing (`TailscodeMac/AGENTS.md`); tokens and type roles only.

## 4. The model of the thing (what the screen must be able to say)

States of the stage, shared by both lanes (image = `ImageGenSlot`, video = `ForgeBoard/ForgeJob`). What the stage of an iPhone or iPad looks like in each of them is §5.6:

| State | Stage | Brief dock | Shelf |
|---|---|---|---|
| **Empty** | the machine's most recent picture/clip held dimmed behind four starter ideas; the drop target ("Describe a picture, or drop one here to edit") | enabled; Generate disabled until words exist | the machine's folder |
| **Drafting** | the chosen start-from picture (if any) at full size; otherwise as Empty, except on iPhone and iPad, where words in the box put the frame the render will land in on the stage, with its shape and size, in place of the starters | words focused; chips live; estimate line ("about 1 min 20 s on arch") | unchanged |
| **Waiting** | the last frame held; one sentence from Core ("Behind 2 renders · 41 s") on a breathing glyph | as ever: Generate asks for another picture, and nothing is locked (§10.1). Stop is a control of its own | a tile for each render leads |
| **Loading model / reading words / reading the picture** | same, the sentence changes | same | same |
| **Painting** | **the live sketch fills the stage**, labelled "Sketch", with the step and the clock in the line over it; a 2-pt progress line docked to the stage's bottom edge from the sampler's count | same | the placeholder tile shows the sketch too |
| **Decoding / saving** | the sketch dims slightly, "Saving…" | same | same |
| **Done** | the sketch **crossfades once** to the finished picture/clip; the verbs dock under it (glass capsule on Mac); caption: words, seed, steps, seconds | unchanged; "Again" is among the verbs | the tile settles into place, selected |
| **Failed / machine asleep / files missing** | one honest sentence from Core with the tone of failure (danger, perfectly still) and the one remedy (Retry / Wake / Machine…), beside the picture that was there before it and everything that one can still do | enabled | the render's tile says it failed until it is put away |
| **Stopped** | the last picture held; "Stopped" | enabled | unchanged |

Decisions the person makes (Core's list, unchanged): image — engine, aspect, size, quality, cutout, avoid, seed, references (up to the engine's limit); video — size, length, smoothness, sound, avoid, seed, start-from (a picture, the machine's gallery, or the end of an earlier clip).

## 5. The design

### 5.1 One Studio, two lanes, one door

Pictures and clips are made in one place on every client, the **Studio** (Tailscode Studio where it stands as a name): a sheet in the window on the desktops (`docs/studio-sheet.md`), one full-screen stack on iPhone and iPad (`StudioNavigationController`, which keeps both screens while it is up). A segmented lane switch, **Image | Video**, swaps the stage, dock and chips. It leads the toolbar on the desktops and is the middle of the bar on a phone, where ⋯ stands at the head and says the machine in its first row while the screen is narrow. A person who paints a frame and animates it never changes places: *Animate this* on a picture moves to the Video lane with that picture as the start-from.

There is **one door** (`StudioEntryPoint`: name, symbol, tooltip): one button beside the window's primary actions, one place in a sidebar, one row in a menu. Its ring is one light for both lanes (`StudioDoorLight`): an ending nobody has read comes before work, a failure before a result, and a press opens the lane the light speaks for, else the lane used last (`StudioLaneMemory`). The words beside it name both. Whatever names a lane itself (the composer's lanes, a notice, ⌥⌘V on the Mac) opens that lane. Each lane keeps its own shelf, because a clip and a picture are asked for, timed and filed differently. The iPhone Duo's screen, which the Linux Studio also holds, keeps a door of its own: it is a device to look at and not something that is made.

### 5.1.1 Anything in the app can start one

Every picture and every clip the app shows can be taken to the Studio from where it stands (`StudioErrand`): a picture is **edited** (Image lane, held as the next picture's reference) or **animated** (Video lane, the next clip's first frame); a clip is **continued** (a new clip opens where it ends) or gives up **one frame**, chosen by eye, which is then a picture like any other.

- The menus are a tile's own (`PictureVerbs.studio`, `StudioErrand.clip`), in a run of their own at the foot; the full-size viewer has a Studio button; the desktops' clip viewer offers *Edit this frame* and *Animate this frame* on whatever it stands on; a picture or clip waiting in a composer offers them on its chip; on a phone so does one handed over from another app.
- `StudioCourier` does the carrying on each client: the bytes get a file of the Studio's own (`StudioParcel`, `ImageGenFiles.stage`, bounded), HEIC and RAW are redrawn first, and a frame is read on this device out of the clip (`ClipStills` on Apple, a headless libmpv on Linux). Nothing goes to the machine that renders until Generate or Render is pressed, so bringing a thing is never gated.
- A clip's length is where its last frame stops being shown, so the picture at that instant is none: `ClipFrames` asks for the middle of a frame, and stepping moves by exactly one.
- What is brought is the picture being edited: it takes the place of the one held before it (`ImageGenDesk.bring`), so pictures looked at one after another never pile up in an edit of the last. Several held together were gathered for one render, and until that has been asked for a brought one joins them under the next name.
- It has the stage to itself: the Image lane clears it, the Video lane lets go of the clip it was playing and shows the picture the next one opens on, with *Say what happens next, then render.* A render being watched keeps its stage.
- What cannot be read is said where it was asked for, and nothing opens.

### 5.2 Anatomy (default 1180 × 820, minimum 880 × 640)

```
┌ toolbar: [Image | Video]        ● arch · Quality ready · ComfyUI 0.36 ▾        queue 0   Done ┐
│ ┌──────────────────────────────────────────────────────────────┐ ┌ shelf ┐
│ │                                                              │ │ ▢     │  vertical filmstrip,
│ │                         STAGE                                │ │ ▢     │  88-pt thumbnails,
│ │        (sketch / picture / clip, aspect-fit, no chrome)      │ │ ▢  …  │  newest first
│ │                                                              │ │       │
│ │   ╭ Save  Share  Copy  Again  Edit this ╮  (glass capsule,   │ │       │
│   ─────────── progress line on the stage's bottom edge ────── │ │       │   on the stage, over the picture's lower margin) 
│ └──────────────────────────────────────────────────────────────┘ │       │
│   caption: "a lighthouse on a cliff at dusk · seed 481723 · 28 steps · 41 s"                │
│ ╭ brief dock (glass, floating, 16 pt from the edges) ───────────────────────────────────────╮ │
│ │ [▣ start from]  Words…                                          (Enhance ▾ helper)   [Generate ⌘↩] │
│ │ [Quality ▾] [3:2 ▾] [2 MP ▾] [Cutout] [Avoid…] [Seed 481723 ⟳] [+ reference]   about 1 min 20 s │
│ ╰──────────────────────────────────────────────────────────────────────────────────────────╯ │
└──────────────────────────────────────────────────────────────────────────────────────────────┘
```

- **Stage** — opaque canvas token, 16-pt corner radius, picture aspect-fit with a 24-pt margin; no border. The stage never changes size while a job runs: the finished picture arrives into the same rectangle the sketch used (the aspect is decided before the render starts), so nothing moves when it lands.
- **Verbs** — a glass capsule floating at the stage's bottom centre, 12 pt above the edge, visible only when a finished picture is on stage (`ImageGenAction.offered`); while painting it holds its room, invisible, so the stage does not change shape.
- **Shelf** — a 112-pt-wide column: the machine's folder merged with this session, thumbnails 88 × 88 aspect-fill, 8-pt gutters, selected tile has a 2-pt accent ring; hover shows the age and size; double-click puts it on stage; right-click shows the same verbs; **drag a tile out** to Finder or another app (file promise of the original bytes); the job in flight leads the shelf as a tile that wears the sketch. In the Video lane the thumbnails are posters with a duration badge. A shelf the machine cannot list (too old, asleep) says so in one line and shows the session's own pictures.
- **Brief dock** — the one floating glass layer. Words box 2 lines tall growing to 6 (on the Mac the words stop above Enhance from the second line on, and the box is taller by that strip), type role `canvas`, placeholder from `ImageGenStudioWords`; chips are Core's `ImageGenField` list rendered as the same pill buttons the chat composer uses (so the composer lane and the studio can never disagree about what a picture is made from); "Enhance" with the helper picker (`ImageGenHelperFinder`) sits at the words box's trailing edge; the rewrite card (use these words / keep mine / write again / one line to change) slides *up out of the dock* over the stage's lower third, never pushing the stage; the estimate line (`ForgeClock`, `ImageGen` timing) is quiet text at the dock's trailing foot.
- **Who paints** — the first chip, and one list behind it: Core's `PaintMenu`, made from a `PaintHand` (the computer, the device and the cloud, each where there is one). Every place that names the painter opens that list and no other: the chip, the pill in the bar, and the one chip over Home's box. Its order is the computer's engines, the device, the cloud, and each heading says the one thing that is true of what stands under it: *On arch, unlimited*, *Private and offline · Beta*, *Leaves your network*. A row is one short line under a name. A device that could paint and has no model yet has its setup there instead (`docs/device-images.md`, *Setting it up*), and one that never will is dimmed with the reason, so that people know of it. The pages behind the painters (the computer's own, the device's once it paints, what is left in the cloud) are at the foot, small, because opening one chooses nothing. The chip wears the painter's own mark (`PaintSource.symbol`), which the tiles wear too where more than one has painted, and it names the computer where the row has room and no pill does. The row of chips is the same length whoever paints: on a phone the detail of a computer's engine is in "…". A painter has a chip only for what it can be asked: the device has neither shape nor size to choose. Which one paints moves when the person says so and never by itself.
- **Start-from slot** — a 56-pt square at the dock's leading edge: a dashed drop target when empty, the picture when held (× to remove, click to replace; Photos/Files/clipboard/the machine's gallery per `ImageGenReferenceSource` — on the Mac: Choose file…, Paste, From the machine's gallery, drag from Finder or from the shelf). In the Video lane the same slot is "Start from" and also accepts *the end of an earlier clip* (Continue it).
- **Machine pill** (toolbar centre) — status dot (breathing only while a job runs; stillness otherwise), machine name, the single most useful fact (`ImageGenDoor.line`: "Quality ready" / "Speed only — Qwen files missing" / "asleep"), disclosure opens the machine sheet (the six model files file by file, version, last check, check again, change machine). Danger tone when it cannot paint. In the Image lane it is the painter's pill: it says this device's or the cloud's standing while that paints, and opens the list of who paints, with the machine sheet one row in it.

### 5.3 Details that decide whether it feels right

- **Type**: words in role `canvas`; chips and shelf captions in the chrome roles; numerals tabular wherever they change while watched (elapsed, step, seed). No sizes invented.
- **Colour**: tokens only. The accent marks the selected tile, the primary button and the progress line; `warn` is a stopped-for-you state; `danger` a failure. Nothing is tinted to carry meaning alone.
- **Motion**: stage sketch updates replace the paintable without relayout; the sketch→picture crossfade is 240 ms ease-out, once; the rewrite card rises 160 ms; a job tile is inserted into the shelf by a 160-ms slide; reduced motion makes every one an instant change. The status dot breathes on the shared swell (`ActivityMotion`), only while working.
- **Keyboard** (`StudioKey`, shown in the menu bar): ⌘↩ Generate/Render, ⇧⌘↩ several at once, ⌘. Stop, ⌘E Enhance, ⇧⌘R Again, ⌘1 / ⌘2 Image / Video lane, ← → walk the shelf, ⌘S Save, ⌘C Copy (when the stage is focused), ⇧⌘E Edit this, Space Preview full size (Quick Look-style viewer = the existing image viewer), ⌫ Hide. ⎋ only ever closes, the topmost thing first: the rewrite, then the Studio. A key means the same in both lanes, or nothing.
- **Keyboard on Linux** (`ImageGenCommand`, one table for both lanes): the same with Control for Command, and its own way of walking, because the words keep the keyboard there. Ctrl+] and Ctrl+[ walk the shelf from wherever the keyboard is; the arrows, Space and Delete act on a tile that has the focus; and a chord walks each chip (Ctrl+M engine, Ctrl+A shape, Ctrl+U size, Ctrl+D detail, Ctrl+J a new seed).
- **Drag and drop**: files/images onto the dock or stage become the start-from/reference (a stage drop reads "Edit this picture"), the shelf accepts nothing (it is the machine's), tiles drag out.
- **Accessibility**: stage has a label stating the state in words (Core's `ImageGenProgress` sentence); every chip is a labelled button with its value; the shelf is a list of pictures with their words as the label; the live sketch is decorative (`isAccessibilityElement = false`); a finished picture posts a polite announcement.
- **Copy** reuses Core's strings; new strings: the lane names, the machine pill's fixed words, the drop-target sentence, the shelf's "Drag out to save" tooltip.
- **Sizes**: dock min height 96 pt (two rows), shelf 112 pt, stage margin 24 pt, tile 88 pt, verbs capsule height 36 pt, toolbar controls at the standard Mac toolbar height. Under 960 pt the shelf folds into a horizontal strip above the dock (88 pt high). What else gives way, and when, is §10.3.

### 5.4 The video lane

Same anatomy with these differences: the stage plays the finished clip inline (AVKit, no chrome until hover, loops muted unless sound exists), the sketch is the machine's low-res frame stream; the progress line is segmented by the graph's passes ("First pass · Second pass") from `ForgeJob`'s own count; chips are Size / Length / Smoothness / Sound / Seed; the start-from slot offers *a picture*, *the machine's gallery*, or *Continue* (the last frame of the clip on stage); the estimate line comes from `ForgeClock` ("about 1 min 15 s at 1280×704 · 5 s").

### 5.5 What changes on the other two clients

The Mac is the template; the phone and Linux keep their idioms but take the same decisions:

- **iOS** — the stage grows to fill the space above the dock and **draws the live sketch** (it already receives frames), the shelf becomes a horizontal strip *above* the dock instead of under the keyboard, the chips row shows value and label (no clipped values), verbs dock under the finished picture, the machine fact line moves into a pill in the nav bar. The three video gaps (Enhance, live sketch, start-from) close with the Mac work because they are the same Core pieces.
- **Linux** — the pane keeps its layout but the shelf moves to the right rail/filmstrip with real thumbnails (no cropped grid), the verbs dock under the stage, and the machine pill replaces the "Renders this pane's GPU work…" note.

### 5.6 The opening (iPhone and iPad, both lanes)

The stage is the whole screen, and the bars, the shelf, the verbs and the brief are glass that lies on it. In it is one opening that pictures come out of, and it has a face for every state. The stage and the opening are MidgarKit's (`MediaStageView` in MidgarMediaUI, on the rules in MidgarMedia), which every Midgar app that makes pictures shares; what is Tailscode's is what is said and offered on an empty or a failed one (`StudioStageColumn`), the colours, letters and haptics it is given (`StudioStageDress`) and the room it stands in (`StudioRoom`). A change to how the opening looks or moves is made in the kit, for all of them:

| State | What the opening does |
|---|---|
| Empty | A circle that breathes, with the invitation in its mouth and the starters as glass under it. A finger stirs its light and feels it |
| Drafting | It takes the shape of what is being written about, with the shape and size in its middle |
| Sent | It draws a breath in, swallows what stood on the stage, springs open in a new character, and the words fall into it as a stream of light from the brief |
| Waiting, loading | It turns, faster the longer it gathers, with a bead for every render before this one |
| Painting | It has the shape of the picture, which comes up out of its depth a step at a time and grows still as it gets clearer. The rim fills with the progress, and each step is a beat that is seen and felt |
| Decoding, saving | It holds its breath |
| Done | It breaks. The picture comes through it into the rectangle the client then draws it in, to the pixel, and the opening is let go of |
| Failed | It cools to an ember and drips |
| Stopped | It closes, and says so in its middle where no picture stands there |

- **No two renders look alike, and the same render always looks the same.** `MediaPortalTemper` takes the edge, the depth, the way it breaks, the turn of the theme's colour and the number of arms from the render's own name, and never the same edge or break twice in a row. While a picture is being painted the light is in the picture's own colours (`MediaPortalPalette`).
- **What it does when is a rule without a clock of its own** (`MediaPortalDirector`: a reading of the state in, a `MediaPortalFrame` out), so it is tested without a GPU, and what the hand feels keeps time with it (`MediaPortalTouch`: 0.24 s after a press it springs open, 0.3 s after a landing begins it breaks).
- **Ink on a light ground, light on a dark one.** The shader lays densities and turns them into colour at the end; a strong light keeps its colour instead of going white.
- **Everything is written on the screen's own ground.** Where a picture or the light goes under the bars or the words, a veil of the theme's background comes up over it (`MediaVeil`), so words read in light and in dark over any picture.
- **A picture goes from edge to edge** and under the bars wherever its shape allows (`MediaOpening`): up to 22% of a tall one may lie behind the brief, nearly half while the keyboard is up, so the picture does not move when somebody writes. What does not fit so stands whole as a card.
- **A thread of its own draws it**, at the display's own rate up to 120 a second while something happens, 60 while a person only waits, and not at all once a picture stands there, the gallery covers it or the app is left. A warm phone or Low Power Mode lowers it. With Reduce Motion there are still frames and crossfades.
- **Nobody has to watch.** A tap brings the picture at once.
- Look at it without a phone: `swift run --package-path Examples/portal-render portal-render sheet out.png --picture some.png` in MidgarKit on a Mac (`tempers`, `film` and `bench` too). In the app, `TAILSCODE_VIDEO_STATE=whole` plays a render from the press to the clip with no machine.

## 6. Alternatives considered (mocks in `docs/studio-mocks/`)

- **A — stage + inspector (the form):** a right-hand inspector column carrying words, chips and the Generate button, stage on the left, shelf as a bottom filmstrip. Familiar from tools like Photoshop/Draw Things, but it makes the words box one field among nine, duplicates the chips as a *different* layout from the chat composer's lane, and gives the stage ≈ 62 % of the width.
- **B — stage + brief dock (chosen):** the brief is one sentence at the foot, the same chip row the composer lane uses; the stage takes ≈ 78 % of the width; the shelf is a rail. The words are the largest control; the composer lane in a chat and the Studio are visibly the same thing at two sizes.

B is chosen because it keeps one vocabulary between the chat's image/video lane and the Studio, gives the output the room the first look showed it lacked, and puts the single most important control (the words) where a person's hands already are.

## 7. Risks and open decisions

- A floating glass dock over a stage means picture content passes under glass; the dock must stay legible over any picture (glass material handles it; verified in the mocks over a bright and a dark picture).
- The panel (not sheet) makes "closing leaves the job running" a window-lifetime fact; the existing `ForgeRunner`/`ImageStudio` singletons already own the jobs.
- Thumbnails for 100s of pictures: the library cache (`ImageGenLibraryCache`) already holds listing, facts and thumbnails; the Mac renders from it lazily.
- The Mac Store build is sandboxed: the machine is reached over the network (allowed); dragging out uses file promises (allowed); keeping what was painted in `~/Pictures/Tailscode` takes the sandbox's leave for that folder (`com.apple.security.assets.pictures.read-write`).

## 8. Mocks, and what looking at them changed

`docs/studio-mocks/` holds self-contained HTML mocks and their renders (open `index.html`): A and B empty / painting / done, B failed, B video running and done, B light and dark, B over a bright picture. Looked at side by side:

- **A** reads as a settings form with a picture beside it: five labelled groups, the words box one of them, a bottom filmstrip with half an empty row, and dead bands above and below a 3:2 picture in a 730-pt column. It confirms the complaint in §2.3, so A is rejected.
- **B** is the design. The stage is 87 % of the window, the words are the largest control, the chip row is the composer's own, the rail is compact and the video lane is the same anatomy with a different dock. Three refinements the mocks demanded, now part of the spec:
  1. **The dock never covers the picture.** The mock let the dock overlap the lower 30–35 pt of a 3:2 picture "so the glass has something to blur"; that hides the footer of every picture it shows. The stage reserves the dock's height and the picture is aspect-fit in what remains. The dock is glass over the canvas, which is still the platform's floating-layer contract.
  2. **The progress line belongs to the stage, not the window.** It is drawn along the bottom edge of the stage rectangle (the sketch's own edge), segmented by the graph's passes in the video lane, rather than under the dock where it detached from the thing it measures.
  3. **The verbs capsule gets a stronger fill** than the dock (regular glass plus the scrim token) because it is the one piece that sits over picture content: over a near-white picture it measured 5.3 : 1 against 16 : 1 for the dock, which is not enough for a control a person must read at a glance.
- Legibility over a bright and a dark picture was checked (dock text ≈ 16 : 1 on both once the dock no longer overlaps the picture and sits on canvas; capsule as above). Light and dark appearances both hold.
- The dock is tall (≈ 124 pt, two rows), so where folding its second row into a "Settings" popover gives the picture height it needs, it folds (§10.3).

## 9. Implementation (after §1–§8)

1. Mac Studio (new): panel, lane switch, stage, shelf, dock, machine sheet, rewrite card, library, live sketch, start-from/continue, verbs, menus + shortcuts, drag in/out. Closes `imageGenSlot` (the slot as a pane on the grid too, hosting the same stage + dock), `imageLane` (composer pills row draws the lane and opens the Studio on it), `imageLibrary`, `imagePromptHelper`, `imageLivePreview`, `videoPromptHelper`, `videoLivePreview`, `videoFirstFrame` on the Mac.
2. iOS: sketch on the stage for image and video, shelf strip above the dock, labelled chips, Enhance, start-from/continue/animate (closes the three iOS video gaps).
3. Linux: shelf rail with thumbnails, verbs docked under the stage, machine pill.
4. Parity manifests honest throughout; strings in all languages; selftests; installed on every desk it touches.

## 10. The queue, and what each platform does with it

What a season of use asked for: the next picture while one is painting, the same picture again with nothing about it changed, one's own photo as the start, and to be told when it is there. The rules are Core's (`ImageGenDesk`, `ImageGenQueue`), so all four clients answer the same way.

### 10.1 One press, one render

- **The machine's queue is the queue.** A press sends at once, whatever else is painting, under a name this device gives it before it goes. What was asked for is therefore known by name after a dropped connection, a locked phone or a relaunch, and a press is never sent twice.
- **Several** is that many renders, each with a seed of its own, because a batch in one render shares a seed and repeats itself. They land one by one.
- **Again** repeats the picture it was pressed for: its words, engine, shape, size and starting pictures, not what the brief says by now.
- **The stage follows the render a person is watching and never leaves a picture they are looking at.** One that lands meanwhile takes its place on the shelf and wears a mark until it is seen.
- **Words, choices and starting pictures are kept** across a relaunch. A clip's are kept until a machine has taken them, and the box is empty after that. A pane of the grid keeps its machine and not its words.
- **On iPhone and iPad a brief leaves its box when it is sent**, words and starting pictures together, the way a message does; the choices stay. It leaves only once it is in the line, so a machine without the files or a closed Pro gate costs nobody a word. With the box empty Generate has nothing to send: it is pale, a press on it goes to the words, and it says Painting and turns while a picture is out. Words typed meanwhile light it again and join the line. Stopping a render puts its words back where the box is still empty, and an empty box beside a picture or a failure offers *Use its words* in Enhance's place. On the Mac and Linux the brief stays written.
- **A paste into the words is a picture only when a picture is all there is.** Words copied together with a picture of themselves, as from a page or a spreadsheet, are words.
- **Edit this** takes the place of what a picture was made from, and otherwise joins what is held. The Aspect chip says "Original" while anything is held, because the result takes its shape from that.
- **Hidden, never deleted.** ComfyUI offers no way to delete an output. A picture can be put out of sight on this device, with an Undo, and the shelf has a way to look at those. A clip is taken off the shelf with the same Undo, and its file stays where it is.
- **A clip can be watched while another is made.** The phone and the Mac open it over the stage; Linux plays it on the stage, and the render's own tile gives the stage back. One that failed says why, and offers its settings instead of putting them over the words being written. How a render ends takes the stage, because that is what was waited for, and never the keyboard.
- A photo the machine's image library cannot open (HEIC, RAW) is drawn again as a JPEG, or as a PNG where it has transparency, before it is sent, upright and at most 4,096 pixels a side.

### 10.2 Being told

One press is one notice, replaced by each landing after it, with a sound on the last. One picture's notice offers Save, Again and Edit this; one about several offers nothing, because a button would not say which it means; a failed picture offers Try again. With the Studio in view nothing is said, with the app in front the window says it, the full-size viewer included while that covers the Studio, and otherwise the system does. What ended while the app was closed is said once, at the next launch. On a phone that launch is somebody opening the app, often on their way to the very picture, so what comes then waits until it is clear where they went: nothing is said over the Studio, another screen says it in the window two seconds later, and iOS says it if they have left again. Looking at the pictures or the clips takes down every notice about them, an earlier launch's included, except one that still has to be opened for the app to finish what was asked on it. Pictures and clips have a switch of their own in Settings, and with it off only the light on the Studio's door says that something is there.

### 10.3 Room

- A picture is never squeezed out: it keeps 160 pt of height on a desktop and 120 pt on a phone. What gives way first is the chips, where folding them gives height; then a strip shelf; a rail never does. On Linux a pane still too low for that puts the folded chips' one control in Generate's row, gives the picture the stage's margins and stands the verbs over it, while the pointer or the keyboard is on the stage: Stop is always in sight, as every verb is on the Mac.
- A strip with nothing on it stands aside. An empty stage offers only as many ideas as fit in whole rows, and it says that nothing was painted yet only when the shelf is empty too. On iPhone and iPad the picture behind it is its colours alone (`MediaLight` in MidgarKit), because words and faces in a sharp one were read through the starters, and a tap on the stage or a flick down puts the keyboard away.
- **iPhone and iPad share one room for both lanes** (`StudioRoom`, `StudioDock`, `StudioRack`). The stage has the whole screen and the others lie on it; what they leave clear is told to the stage as its `MediaOpening`. The brief is an island of glass 8 points from the edges that rides the keyboard whole. Where the screen is wide and low (a phone on its side, a small tablet over its keyboard) the brief stands beside the picture as a glass card and the shelf is a column one tile wide. Lower still, the card keeps the words, the starting picture and Generate. Tiles are sized once the shelf has its new width (`StudioRack.layoutSubviews`): a turned iPad asks for them while the shelf is still as wide as before, and the layout keeps what it was told.
- **The row pulls out into the gallery** (`StudioRack`, `StudioRackMover`; the arithmetic is Core's `StudioDrawer` and `StudioTiles`). It is a drawer over the stage and under the brief, on both lanes. A drag moves it one to one and decides at 88 points, which is felt, and shown by the handle bending into an arrow in the accent colour; a flick decides from anywhere. One number, how far it is out, places the box, the heading and every tile, and a finger or a spring sets that number, so it can be caught at any moment. While it moves nothing scrolls and no constraint changes: the room keeps the row's height for it and the box is taller than its place, which is why `point(inside:)` is overridden. Tiles the row had in sight walk to their places, the rest fade up where they stand. Pinching goes one column at a time through the same blend. `TAILSCODE_IMAGE_STEPS=gallerybench` measures it (DEBUG): on an iPhone XS a frame of the pull takes 6 ms of the main thread at the median and none of 990 is missed. It closes on a picture chosen, a brief sent, the keyboard, a picture lifted out, a turned screen and Escape.
- The words box shows whole lines, up to what the room allows, and scrolls inside: a brief is often a long paragraph.
- The settings are capsules with the value alone; its name is what VoiceOver says and what the menu is headed by. On a narrow phone the last one becomes a mark where it would otherwise take a row of its own, as long as nothing behind it was decided, and all of them stand a little tighter where that makes it one row: a decision is always readable.

### 10.4 What each platform adds

- **iPhone and iPad.** A Live Activity on the Lock Screen and in the Dynamic Island, with the sketch, a clock and Stop, from the press until nothing is out. The clock counts up from when the machine began and never down, and the bar runs towards when all of it should be here with its last piece kept empty until something has landed: the app is asleep for most of it, a guess can be short (a clip on a cold machine took three times as long), and a card at 0:00 with a full bar said done of a clip still being made. A guess that has passed is dropped for how far the machine says it is, and where a server watches the renders the card says that it is working until that server says otherwise. The card is written once as the app leaves the screen and again at what lands after that, never while the app is in front, where iOS does not show it and every write is a drawing nobody sees. iOS suspends an app about half a minute after it is left and starts it again for no picture, so a tailscode-server on the renderer's machine is left a request that wakes the app when the last render is over (`/renders/wait`), and every press still out that no standing card speaks for leaves iOS a notice to show by itself when all of it should be here (`StudioAlarm`, `StudioForecast`): that it should be ready, or that the machine had not picked it up. The moment comes from the machine's whole line (pictures, a clip and what others asked for before them), from how far the one in hand is and from what its like have taken, and nothing is said where nobody can tell. A landing heard after all takes the notice's place, which the app has to see to: a notice raised at once leaves one still to come under the same name where it is (iOS 18.7 and 27.1), and that one then covers it. Coming back to the app takes everything down. A download held back until the picture should exist is not a way in: on an iPhone XS with iOS 18.7, of twelve that came due with the app asleep or ended none had been served twenty minutes later, although a simulator serves the first on time; a notice with a time on it came on the second. Marking up a photo with a finger or a Pencil before an edit. Pictures dragged in and out, pasted, and picked from Photos, Files, the camera or the machine. The iPad's menu bar and every key in §5.3 on both screens (`StudioScreen`): the screen holds the focus while nobody types, and hands the system an empty keyboard for as long as it does, because a menu that opens asks for one in the name of whoever has the focus. Escape is one step at a time: a key nobody takes ends up with Home, which puts everything away at once, so the navigation both screens stand in (`StudioNavigationController`) takes it and closes the topmost thing alone. The viewer stands over a screen that keeps the focus, so it is asked first. A drawing with strokes on it asks before it is let go of. Clips saved to Photos. Saving from a notice on a phone that was never asked for its photo library says so on the notice, and opening it asks and goes on with the save.
- **Mac.** The Dock icon wears what is out. Pictures come in from Finder, Photos, a drag or an iPhone's camera, and go out as files. A pane of the grid is a Studio of its own, and after a relaunch it has back what it had asked for.
- **Linux.** The launcher icon carries the count and the progress on desktops that draw them. Notices are the desktop's own, with their buttons; the desktop asks the running app what a button does, so they are taken down when it quits. Keys work while the words have focus, except select all and copy, which are the words' own. A pane is a Studio of its own, as on the Mac.

### 10.5 What is kept on disk

Pictures made are the person's and stay. Everything that can be fetched again is bounded by age and size, touched when it is read, and pruned while the app runs (`ImageGenUpkeep`): thumbnails and originals of the machine's folder, starting pictures, clip posters, exported clips and shared pictures, and the small copies a desktop's notices wear. A render that failed stays on the shelf for a week.


## Before there is a machine

What this page becomes with cloud pictures, and the Studio with it, is designed in `docs/cloud-pictures.md` and not built.

The Studio with no renderer is one page (`FirstPicture`), over everything else: the picture, a title, a
sentence, four facts and one button. Nothing about engines, nodes, ports or model files is on it.

- **The picture is the wait.** `PictureBirth` takes a scene painted in code (`FirstLight`, a lake at
  sunrise with one lit window) through coloured noise, which is what a model does, as far as the
  install has come. It is whole on the offer, falls into noise when the button is pressed, clears as
  the gigabytes arrive, stirs a frame every second and a half while the computer works and holds still
  when it does not. The last of it is kept for the moment ComfyUI answers.
- **What it costs is said before it is spent.** The facts are the card, the download with its time at
  100 Mbit/s, where the pictures stay, and what making them costs this copy (`FirstPicture.Reader`:
  free, free during the Pro week, or part of Pro).
- **The press is answered at once.** The page is at work before the server has said a word
  (`FirstPicture.begun`), and the phone asks then, with the reason on screen, whether it may send a
  notification. "You hear from it when this is done" stands only where the server can send one.
- **One decision at most.** The computer is chosen by its card; others that could do it are a menu on
  its name. A failure keeps the picture where it was and the button says Go On.
- **The wait has a use.** Four ideas stand under the bar, and picking one is asking for it: it is
  painted the moment the machine answers, so the whole road is Set Up, an idea, a picture. A line under
  them takes a picture of the person's own (`FirstPictureAsk`) and is painted the same way once they
  are done writing; one half written as the machine answers waits in the box. The note under it says
  one useful thing at a time about what is happening and how to ask (`FirstPictureWords.lesson`).
- **The first picture is not the end.** It lands with one change to try on it, whole and ready to send
  (`FirstPictureChange`: the fox at night, Saturn in the window), beside Save and Edit This, because
  that a picture can be talked to is the thing nobody guesses. `FirstPictureSteps` keeps where somebody
  is on that road, and only somebody who came in by this page is ever on it.
- **Questions are answered on the page.** How It Works opens six of them in plain words
  (`FirstPictureAnswer`): what a model is, what is put on the computer, whether it slows it down, what
  it costs, what the pictures may be used for and how to take it all away.
- **A computer nearly there comes first.** Of those that cannot, the page is about the one something
  can be done about, a card whose driver is not running before a computer that never could.
- **It fits.** The words take what they need and the picture has the rest, over them on a phone held
  upright and beside them where there is width; only large text scrolls.
- `TAILSCODE_FIRST_PICTURE=<face>` with `TAILSCODE_OPEN_IMAGE` poses a face on the phone,
  `--open studio:first-<face>` on the Mac and the drive verb `first=<face>` on Linux
  (`FirstPicture.staged` names them).
