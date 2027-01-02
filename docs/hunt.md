# The Hunt

Asked for (2026-12-28): the window shows a tiger cub chasing the agents, all of them sized so that each can be told apart in the small window, and opened up they are somewhere worth looking at. The tiger is a little bigger than the agents, sometimes they fight back, and it is a war between them. As real as it can be made, at 60 frames a second.

Parity: `hunt`. The board and the raid (`docs/colosseum.md`, `docs/raid.md`) are its neighbours behind the same portal.

## 1. What you are looking at

A steppe at night under a broken moon, with shards of it adrift, turquoise crystal standing in the grass, water falling off table mountains and the last coral light on the horizon. It has the mood of a role-playing game and is none of them: every picture is ours, and there is no name, no creature and no landmark of another in it.

In the grass is a tiger cub, and round it are the agents, each with its own face. It looks for one of them, stalks it, gallops after it and leaps. The agent runs, jumps clear, goes round behind it and strikes back. Nobody wins.

### What is true

The Colosseum's rule holds: nothing that could be read as news is there for show.

| In the grass | Is |
|---|---|
| An agent | a running session, with the face, weapon and aura it has everywhere |
| A blow at the tiger with weight behind it | a tool call that came back, in the words the board uses |
| The small steady blows | words arriving |
| The tiger's blow landing on an agent | a call that failed, or a turn that did |
| The tiger's leap that misses | nothing: the hunt is only running |
| An agent in crystal, the tiger walking round it | one that waits for an answer; it is answered from here as from the board |
| The light that throws the tiger down | a turn that ended well |
| The tiger asleep in the grass | nobody at work |

Whom it chases, and when, is made up, and the guide says so. There is no health bar and no number in it that the board does not have. Sub-agents are not drawn. It has no sound.

## 2. The small window

Across Home's bar the window is 44 points high and about 340 wide, on a small phone 36 by 262. Everybody stands in one line (`HuntField.isLine`), because two who overlap at that size are one shape:

- An agent is six tenths of the window's height and the tiger 1.28 times an agent, so both are as large as they can be and it is still the larger.
- The unit gives way as the line fills (`HuntSight.make`), so eight agents and the tiger fit with room between them.
- Two agents never pass each other. The tiger is only ever after its neighbour on either side; one with no ground left jumps over it to the other end. One that waits for an answer is drawn in front of the tiger, so that it is never the one that is hidden.
- The painting is laid lower in light behind them than it is on a full screen, so that what is lit is who is there.
- Half the frames of the full screen, as every small window has: with one agent at work about 26 a second, taken over a minute.
- Agents of one model wear one face, so every one but the first has its colours turned round the wheel (`HuntWar.dye`, `dyed` in the shaders), and keeps the ones it was given for as long as it is there. Only the hunt does this, on every size of screen.

## 3. How it is made

### The tiger

A tiger drawn by hand or built out of a mesh looked like a toy next to the characters. So it is filmed: eleven short films of one animal (`TigerClip`), made on this project's own machine with open weights, cut out and shipped as pictures.

1. **Poses** are painted (`FLUX.2 klein 4B`), cut out and stood on one plain floor at one size, so that every film can begin and end where another does.
2. **Films** go from pose to pose (`LTX-2.5`). The gallop and the walk are filmed twice: the first film moves right and is soft, so it is slowed along its own movement, half drowned in noise and made out once more, which keeps the movement and brings back the fur.
3. **Cutting out** (`scripts/hunt/bake.py`): hair by hair, the colours carried past their edges, its way through the film taken out and written down, and which way every bit of the fur faces (`Metric3D v2`).
4. **Packing** (`scripts/hunt/pack.py`): only as many pictures as the movement asks for, and between any two the way every bit goes from one to the other. What is left out is made again from what is kept and measured against what was filmed.
5. **Trimming** (`scripts/hunt/trim.py`): six tenths of every picture was empty canvas, so each is cut to its own rectangle, without the colours being read and written again, and says where that rectangle was.

`TigerReel` reads one, `TigerPlay` says which two pictures a moment is between, `TigerStage` keeps the last ones that were shown on one sheet on the GPU, and `fs_tiger` draws it along the movement at whatever rate the screen has, lit by this moon and by whatever flashes beside it. Because it carries its normals it is never a sticker: a comet that comes down on its left lights its left.

What keeps that cheap:

- A picture goes from its JPEG to the GPU as the JPEG has it: brightness and cover at full size, colours and the way the fur faces at half, where it goes next at a quarter (`tailscode_pixels_reel`). Nothing is blown up or turned into red, green and blue on the way, a square of one colour skips the transform, and the shader puts them together. Apple's own reader is no quicker at these.
- The sheet holds about as many pictures as the gait it goes in has, so one that comes round again is still there and is not read a second time. Whichever was shown longest ago gives way (`ColosseumShelves`).
- A tiger lower than about 130 pixels is drawn from the films of half the size, whatever window it is in.
- The small window's sheet holds every picture of every film (263 of them at the thirty a second such a window shows, 29 MB), so each is read once and never again however long it stands there. While it held the gait alone, reading JPEGs was the dearest thing the window did on an iPhone XS, dearer than drawing it, because the tiger changes its gait every second or two (`HuntTests.readOnce`).
- The quad is only as large as the two rectangles are, the sky is a quad without the wind of the grass in it, and the painting is made as large as the screen shows it and no larger (`HuntSight.painting`).

### The war

`HuntWar` is pure: readings of the wall and a clock in, who is where out. It takes itself on in steps of a sixtieth. An agent runs from the tiger the more the nearer it is, away from the edges and from the others; a call that comes back sends it at the tiger with the weapon and the word the raid gives that call. The tiger has moods (`HuntTiger.Mood`), and each is a film.

Its attacks are not the same twice over. A swat is either a wide low sweep or a sharp high pop (`HuntTiger.sweep`), a pounce's reach varies, it roars of its own accord when three or more are about it and not too soon after the last (`HuntTiger.roared`), and it can chain a swat straight off a pounce that landed. `HuntTiger.temper` rises with every blow it lands and falls with every one it takes, so it grows bolder or warier across a fight; heavy blows hold the whole hunt still a couple of steps for weight (`HuntWar.hitStop`), and one that flees turns its face back at the tiger now and then (`HuntAgent.glanced`). The camera leans a little toward whoever it is after, so the hunt is readable.

`HuntScene` draws it with the raid's own hand (`RaidScene`, `isBossless`), so an agent's weapon, aura, words and blows are the ones it has in the raid. What it adds is the grass: the painting is the ground, and tufts of that same painting stand before every foot.

### From one room to the next

The rooms go round: hunt, raid, board, by the button in the corner, and Settings has the same choice under Colosseum, Scene (`ColosseumSetting.room`). The room is kept in `ColosseumStyle.room`; a choice made before there was a hunt is not one against it, so the hunt is what opens until somebody chooses again.

## 4. Mocks, and what looking at them changed

Every picture here is the renderer's own, of the scene as it ships. What the first ones showed was put right before anybody else saw them.

![Opened up on an iPhone](hunt-mocks/phone.jpg)
![On a desk](hunt-mocks/desk.jpg)
![The small window over five seconds, with three agents](hunt-mocks/strip-3.jpg)
![The small window over five seconds, with six](hunt-mocks/strip-6.jpg)
![Five agents of one and the same model](hunt-mocks/strip-twins.jpg)
![Nobody at work](hunt-mocks/asleep.jpg)

- **The card hid the war.** The ground ended at the plates, and a card that asks for something stands over them. The ground now ends over the card (`HuntSight.foot`), and the camera glides there and back (`HuntSight.nearing`).
- **Everybody stood in a heap round the tiger.** Each has a stretch of ground of its own to one side of it, nearer or further than whoever has the next (`HuntWar.stretch`), never in front of one that waits for an answer, and an agent is a little smaller the more there are.
- **The moon lay under the headline.** It hangs over the horizon in both paintings now (`scripts/hunt/sink.py`), which is better anyway. The small window draws its sky out upwards, because a slice of moon was brighter than anybody in front of it.
- **The painting was laid far too large** to have room for the camera to sway. Past its sides the grass now goes on as its own reflection, which nobody can tell.
- **Flames and flashes hid who they belonged to.** An effort burns at half its light here and hides nothing behind it, a blow is seen at three quarters of its size and at half through the small window, where the circles on the ground are left out.
- **Three agents could be pressed together at an end of the line.** Where the tiger leaves a side less ground than it takes to tell them apart, the one next to it jumps over to the other (`HuntWar.vault`).
- **They got stuck.** With an agent at an end of the ground, every swat threw it back into the wall, and only one with company was allowed over to the other side: the tiger could hold it there for a minute, opened up as well. Whoever is held at an end for half a second goes round behind the tiger (`HuntWar.free`). The tiger also stood between two of them, turning to one and choosing the other; it goes for the one it turned to, and after two swats from one spot it runs for the open side. `HuntTests.nobodyIsPinned` holds it to that.
- **Five agents of one model were five times the same one.** The demo has a company of different models and never showed it; the first look at a real desk did (`colosseum-render --hunt --twins` poses it).
- **It could stay empty.** The films were looked for only when a reading of the sessions came, so where they were read a moment after the first one there was no tiger, and nothing at all to see, until the next. They are taken in the frame they are there (`HuntWar.equip`), and somebody who reads them slower than the tiger moves is shown what they asked for last rather than nothing (`TigerStage`).
- **It drew nothing at all on an Apple device.** A shader function that reads the uniforms has to be declared `f(WITH …)` and called `f(KIT …)`: GLSL finds them by itself and Metal does not, and one that fails takes every program of the scene with it. `ColosseumWarTests.settingsAreHandedOver` reads the source for it.

## 5. Numbers

A frame at 60 a second has 16.7 ms. Measured with `colosseum-render --bench 8` on the Linux desk (RTX PRO 6000), an optimised build, the raid beside it on the same afternoon:

| | Hunt, its own thread | Hunt, GPU | Raid, its own thread | Raid, GPU |
|---|---|---|---|---|
| Desk, 1600 by 1000 at 2x, six agents | 0.28 ms | 0.73 ms | 0.30 ms | 1.70 ms |
| iPhone, 402 by 874 at 3x, five | 0.17 ms | 0.23 ms | 0.21 ms | 0.64 ms |
| Small window, 338 by 44 at 3x, five | 0.12 ms | 0.40 ms | 0.12 ms | 0.40 ms |

- Every hundredth frame of the hunt took under 0.94 ms at the most, and the worst of all of them 1.6.
- The eleven films are 8.8 MB, the same films at half the size for the small window 3.2 MB, the two paintings 1.5 MB, all of it inside the binary.
- In forty seconds of the small window with one, two, three, five or eight agents, two of them are closer than they are wide in under 6% of the frames (`HuntTests.apart`); opened up, one stands in front of another in under 12% (`HuntTests.openly`).

On an iPhone XS, the slowest phone this is for, an optimised build, five agents. The two columns were read one after the other on the evening of 2026-12-29, the new one first, both with the phone warm:

| Full screen, 60 Hz | Before | Now |
|---|---|---|
| Pictures a second | 60, none late | 60, none late |
| The whole app, instructions a second | 793 M | 237 to 251 M |
| The whole app, cycles a second | 532 M | 340 to 382 M |
| GPU a picture, read at 60 Hz | 12.3 ms | 8.0 to 9.1 ms |
| GPU a picture, flat out | 3.68 ms | 2.85 to 2.94 ms |
| The whole app in memory | 201 MB | 170 MB |

| Small window, over the same app without one | Before | Now |
|---|---|---|
| Hunt, instructions a second | 256 M | 112 to 120 M |
| Hunt, GPU a picture | 1.27 ms | 0.8 ms |
| Board, instructions a second | 87 M | about 70 M |

On iPads, full screen, the new build alone: an iPad Pro with an M1 at 120 Hz shows 119.6 pictures a second at 4.7 ms of GPU, the iPad mini at 60 Hz 60 at 2.2 ms.

- Most of what went was reading the tiger's pictures: a minute of the small window read 1484 of them, and it is 220 to 241 now (§3).
- A phone that says `thermal=2` holds the small window at one picture a second, so a line read then says nothing.
- The Mac app was looked at on a virtual display and draws all three rooms; its frames were not timed there. Not measured: a newer iPhone.

## 6. Trying it

- `colosseum-render --hunt --size 1200x800 --agents 5 --at 3,6,9 --out /tmp/hunt.png` draws it with nobody looking; `--glimpse --size 338x44 --scale 3` draws the small window, `--twins` makes every agent the same model, `--bench 10` times it.
- `HuntTests` holds the small window to everybody being clear of everybody, the tiger to hitting only for what failed, and everybody to the ground there is.
- `scripts/hunt/` made the films and the paintings, `trim.py` in it takes out of the films what nobody sees, `shrink.py` makes them at half the size; `scripts/embed-art.py` puts them in the binary.
