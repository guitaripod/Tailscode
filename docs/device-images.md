# Pictures painted on the device

The Studio can paint on the phone or iPad it runs on. FLUX.2 [klein] 4B, 4-bit, goes straight on Core AI with no server, no account and no network. In beta, for devices with 12 GB of memory, an A19 Pro or M5 chip or newer, and iOS 27.

In the Studio it is one of those who paint, beside the computer and the cloud (`docs/studio-design.md` §5.2, *Who paints*). It paints from the start only where there is no computer. How a device comes to have the model, and what one that never will is shown, is under *Setting it up*. Its pictures are square and 512 across, from words or from one picture, and they are on the device and nowhere else: `PictureVault` keeps them and never prunes.

## Why this model

It was chosen over SANA-Sprint 0.6B, the other model small enough, by running both on an iPad Pro M1. SANA was four times faster there and visibly worse (smeared limbs, colour artefacts), cannot edit a picture, takes 43 seconds to open its text encoder on the neural engine, and cannot be compiled ahead of time. FLUX.2 [klein] 4B is Apache-2.0, writes legible words, edits, and is fast where it is offered.

## What is on the device

`Application Support/DeviceImage/flux-2-klein-4b`, 3.8 GB, left out of backups:

| | |
|---|---|
| `Encoder1.aimodelc`, `Encoder2.aimodelc` | Qwen3, the 27 layers that are read, in two halves (0 to 11, 12 to 26) |
| `Painter.aimodelc` | The transformer, for words (`w64`, `w160`, `w512`) and for a picture (`e64`, `e160`); the words of an edit past 160 tokens are cut |
| `Decoder.aimodelc`, `Eye.aimodelc` | The autoencoder's two halves |
| `words.bin` | The tokenizer as tables that are searched in place |

They are compiled for one chip each. `scripts/device-image/export.sh` makes the parts from the published weights and `compile.sh <chip…>` compiles them.

## Setting it up

**Who can.** 12 GB of memory, one of the chips in `DeviceImageGen.chips` (`h17g` M5, `h18p` A19 Pro, `h19p` A20 Pro) and iOS 27. The client works that out once at launch (`DevicePainting.install`) and files it as a `DeviceStanding`. A device that could is listed as *Set Up this iPhone*, one on its way with how far it is, and one that never will stays in the list dimmed, with the first thing in its way (`DeviceLack`): memory, then the chip, then the system, so that nobody updates a device that would still be refused.

**The page** (`DeviceSetupViewController`) is the one a computer is set up on: what it is and what it takes, a picture coming out of its noise while the model comes, the first picture chosen meanwhile, and *Remove the Model* once it is there. What it says at every stage is Core's (`DeviceSetup.face`). It opens from the list of painters, from the small pages at its foot, and from the Studio's first page, where it stands second to a computer and before the cloud. Setting up is free and spends no Pro-week day; painting goes through `SteerGate` as it did. Nothing changes painter when it is done unless there was none: the page's own button does that, and paints what was asked for.

**How it arrives.** Apple hosts the model beside the app as one asset pack on demand (`klein-4b`, 3.59 GB to fetch, 4.11 GB on the device), and the extension `TailscodeModels` has the system fetch it, whether the app is open or not. The three chips read the same weights to the byte, and only 4 MB a chip is that chip's own, so there is one pack for all of them: `scripts/device-image/pack.sh` puts it together and refuses a chip whose weights differ (M1 to M4 and A17 Pro have others). The system unpacks as it fetches, so it takes 4.1 GB at its most and not the archive beside it. On the device `DeviceModelPack.unpack` makes the model for its chip out of the pack, sharing the bytes rather than copying them, puts it in place only once it is whole, and the pack is let go of. Then the system prepares it, which takes about six seconds and only while the app is in front.

**When it is left.** The download is the system's and goes on, and one the app was ended in is taken up at the next launch (`DeviceSetupDesk`). The system's own card says how far it is over the Dynamic Island and the Lock Screen (`DeviceSetupTask`), asked for as the app is left and never before, because iPadOS lays it over the page.

**The model is somebody's own to keep.** It is fetched only when asked for, its size is fixed, and it goes with one press, so it has no age limit; what a broken setup left behind is swept at launch.

**Without Apple's hosting.** Apple hosts only for TestFlight and the App Store, so a development build on a device has no extension and takes the pack `scripts/device-image/push.sh <device>` laid in the app, at a download's pace (`DeviceSetupRehearsal`). In a simulator `TAILSCODE_DEVICE_REHEARSE=pushed` does the same with something in the painter's place, and `=hosted` runs the real thing against `xcrun ba-serve klein-4b.aar --host localhost`: trust its certificate with `simctl keychain … add-root-cert`, set `MBAURLOverride` in the simulator's `com.apple.backgroundassets.managed` defaults to the server's address, and build with `CODE_SIGNING_ALLOWED=YES CODE_SIGN_IDENTITY=-`, because the system ends an app whose app group it cannot see. `TAILSCODE_DEVICE_SETUP=<stage>` opens the page at any stage, and `TAILSCODE_IMAGE_DEVICE=absent|arriving|stopped|memory|chip|system` puts the device in the list as such.

**Before the first release with it:**

1. Register `com.guitaripod.tailscode.models` with App Groups, tick `group.com.guitaripod.tailscode` on it in the developer portal (no API does that), and make the profile *Tailscode Models App Store 2026*. Until then a Release build does not sign.
2. `scripts/device-image/pack.sh --archive`, then upload `klein-4b.aar` to the app in App Store Connect and submit it with the version.
3. Translate what is new (`scripts/l10n-check.py --pending`).

## How it is made fast

`KleinPainter` is the engine, `DevicePicturePainter` what the queue knows of it.

1. **Compiled ahead of time.** The phone spends no time compiling and keeps no second copy of the weights: the system's cache is a clone of the file.
2. **Read ahead.** Opening a part faults its weights in a page at a time. `PaintReadAhead` reads them first, many stretches at once: the transformer opens in 1.9 s instead of 7.0 on the M1.
3. **Only as many words as were written.** The model is fed 512 text tokens by its makers, nearly all padding. 64 take a third off every step on the M1 and the pictures are as good: over nine seeds and two prompts with counts and lettering, as many came out right. 160 is what Enhance writes.
4. **One file for painting and editing.** They share their weights only inside one file. Each function of an open file holds about 0.2 GB of its own, so there are five and no more.
5. **Opened while the words are written** (`ImageGenQueue.expect`), and kept open for ninety seconds after the last picture.
6. **The two large parts are read side by side only above 10 GB of memory.** On 8 GB each pushes the other out again: 32 seconds instead of 21.
7. **Prepared one at a time.** The first time a part is opened on a version of iOS the system maps it twice over: 4.0 GB of address space for the encoder, 4.9 GB for the transformer, 8.4 GB for both at once. An iPhone Air gave the app less than that and the framework ended it. What is not prepared yet is prepared a part at a time, and `PaintRoom` asks whether there is room before every opening. Where there is none, the other parts are let go of first.
8. **The text encoder is two files.** Core AI writes the weights of a part out again and maps both copies while it opens it, so the whole encoder asked for 3.7 GB where an app with the transformer open has 3.4 GB left. It did not fit, and every new prompt threw the transformer out and read it again. Half of it fits. The halves run one after the other, each let go of before the next, and the transformer stays open.
9. **Parts load behind the disk, not after it.** The disk gives 1.9 GB a second however it is asked, so the files are read in the order they are needed and the first half is at work while the transformer is still being read.
10. **The first picture rehearses.** The decoder's shaders, and the eye's, are made beside the first picture's steps rather than after them.
11. **Words are kept.** Another picture of the same words starts at its first step.

Four steps stay four. With three or two it loses count of what it was asked for.

## Measured

512 × 512, four steps, a sentence of a prompt, 2027-01-01.

| iPad Pro 11-inch, M1, 8 GB | Before | Now |
|---|---|---|
| The first picture ever | 105.9 s | 28.0 s |
| The first after a launch | 40.3 s | 21.5 s, 18.6 s when it was opened while writing |
| Another in the same session | 34.5 s | 15.1 s |
| An edit | not measured | 23.8 s |
| On disk, with edits | 5.9 GB and as much again in the cache | 3.8 GB |
| Memory, at most | 1.25 GB | 2.1 GB |

"Before" is Apple's `FlowTransformerPipeline` over the same weights. The pictures are the same to 52 dB at 512 text tokens.

| iPad mini, A20 Pro, 12 GB, in the app | Encoder in one file | In two halves |
|---|---|---|
| The first picture ever | not measured | 11.7 s |
| The first after a launch | 5.8 s | 5.1 s, 3.7 s when it was opened while writing |
| Another of the same words | not measured | 3.7 s |
| New words | 6.1 s | 4.1 to 4.6 s |
| New words, 160 tokens of them | 7.2 s | 4.9 s |
| An edit | 9.3 s | 5.6 s after a launch, 4.4 s for another |

A step is 0.78 s, an edit's 0.97 s, the decoder 0.35 s. Painting without a pause it holds that for about five pictures, then heat takes a step to 1.4 s and a picture to 6.2 s, where it stays.

| iPhone Air, A19 Pro, 12 GB, in the app | |
|---|---|
| The first picture ever | 14.4 s |
| The first after a launch | 10.9 s, 8.0 s when it was opened while writing |
| Another of the same words | 8.3 s |
| New words, 160 tokens of them | 13.5 s, warm |
| An edit | 25.4 s, hot |

A step is 1.45 s on a cool Air. It has no room to shed heat: after six pictures in five minutes iOS calls it serious and a step takes 2.1 s, then up to 5.6.

To time it in the app, a debug build takes `TAILSCODE_DEVICE_IMAGE_PROMPT='a red fox in snow|a paper boat' TAILSCODE_DEVICE_IMAGE_COUNT=3`, `…_EXPECT=1` to open the model ahead, `…_FORGET=1` for the first picture ever, `…_FROM=<path in the container>` for an edit, and `…_GB=8` on a device below the floor. Each picture writes a `device picture in …` line with what every part of it took.

## Rules

- No app may use the graphics chip behind another one. A picture being painted is put back in the queue as the app leaves and painted again when it is in front; that is never told as a failure.
- A picture that was being painted when the app was ended is never painted again by itself, and neither is what waited behind it: it could end the app every time it is opened. `ImageGenQueue.putDeviceDown` is what tells that apart from an app iOS ended while it was behind others.
- The engine is linked weakly and lives in `TailscodeOnDevice`, never in Core or an extension: the app still runs on iOS 18, and a simulator has no Core AI.
- What is ours and not the model's (the tokenizer, the noise, the steps, the latents) is held to what the published libraries answer: `PainterTests`, from `scripts/device-image/fixtures.py`. A seed paints the same picture here as anywhere else this model runs.
