# Enhance with the model inside the device

Enhance turns "cat astronaut" into a description a painter can work from. A model on the person's own computer has done it since 1.72. On a device with Apple Intelligence, Apple's own model does it too, so a person without a computer gets it, for nothing, with no wait for a network and with nothing leaving the device.

## Who writes

`BriefWriters.order` decides, once for every client.

| | First | When that one cannot |
|---|---|---|
| Painted in the cloud | The device | The person's own model |
| Painted on the person's own computer | Their own model | The device |
| They chose one from the list | Their choice | The other |

A cloud picture is what somebody without a computer makes, and its painters want a short, clear description. The painters on a person's own computer were trained on long ones, which a larger model writes better. A machine that is second in line behind another is asked whether it is there before it is waited for.

The device's model is never filed as the helper (`ImageGenStore.remember(helper:)` refuses it): what is filed is asked by other parts of the app. The choice is kept apart, under `tailscode.image.writer`.

It writes only on a press, so it is not held back by a warm device or Low Power Mode, unlike In short. It is loaded ahead of the press, at most once a minute, while somebody types in the Studio (`BriefWriters.expect`).

## How it writes

A model this small follows a few plain rules well and many of them badly. `DeviceBriefWriter` therefore does three things around it.

1. **Code reads what is plain** (`DeviceBriefReading`): words in quotation marks, the one name an English idea gives ("a bakery called Crumb"), whether it is a logo or a poster, and what the picture is for ("phone wallpaper of"), which is taken out.
2. **The model sorts, then writes.** The first question is a form: scene, design or diagram, the shape that suits it, and the style words copied from the idea. The second writes, with rules for that sort of thing. An edit, a clip, a revision and a long description each have their own rules and take one question. A diagram is not written out at all: the model does not know how a heat pump works and would name parts it has not.
3. **Code puts back what was lost**: a quoted word, a name, a style, the mark of an attached picture. An edit that lost a mark is given back in the person's own words.

A language Apple's model does not read (Finnish is one) goes to the next writer, or is said in one sentence. It wrote a summer lake for a winter one when it was let.

## What was learnt about the rules

Each was tried on an iPad Pro M1, whose model is literal and short, and an iPad mini and iPhone Air, whose model is newer and likes to invent.

- No example in the rules. It comes back as the answer.
- No list of things to mention. Every item is filled in, there or not.
- Nothing about what must not be in the picture. Told that signs are blank, it writes "every sign, screen and page remains blank".
- How letters look is mentioned only where there are letters. That one sentence put WEATHER on an icon and FROG on a sticker.
- "Write nothing" about the medium lets it choose, and it takes a cat in space for a cartoon. It is told to begin with "A photograph of".
- A quotation mark is never asked for. It then describes "letters enclosed in quotation marks".
- A form is good for sorting and bad for writing. Prose written into fields is worse than prose.

Measured on 2026-12-29: about 2.5 seconds from press to the last word on the newer devices and 3.5 on the M1, the first word after about one.

To try it: `TAILSCODE_IMAGE_STATE=empty TAILSCODE_IMAGE_STEPS=write TAILSCODE_IMAGE_BRIEFS='cat astronaut|logo for a bakery called Crumb'` with `--demo` on a real device (DEBUG) presses the button for each and logs what came of it as `WRITTEN`. A simulator has no such model.
