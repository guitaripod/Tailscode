# Videos in a message

A person sends a video the way they send a picture: out of the library, straight from the camera, pasted, dropped, picked as a file or handed over by the share sheet, on the iPhone, the iPad, the Mac and Linux. Two things had to hold: Send never waits for the network while the person is still writing, and an agent that reads only pictures knows what happens in the film.

## The way there

- **The upload begins when the clip is attached, never when it is sent.** `UploadDesk` (the Kit) takes the file into its own folder, the chip shows how far it has come, and a message that goes before its video has landed waits for it with a line of its own (`SendCourier.prepare`) and then posts. By the time somebody has written "what is wrong here?" the clip is usually on the server.
- The message only names the file. In every model of the app it is a `PromptAttachment` whose address is `carried:<id>`; a queue, a draft and a retry hold that address and never the bytes. Never read a carried file into memory.
- Pieces go four at a time on connections of their own, so a long upload takes none from the chat. A piece the network dropped is sent again and the rest are not; an app that was closed goes on where it stopped (`GET /uploads/:id`). On a slow network an Apple device makes a smaller copy when that arrives sooner (`ClipSlimming`).
- A file stays with the desk two days at most and 4 GB in all, and goes 90 seconds after its message was taken.
- `UploadLauncher.begin` is called whenever a composer's files or the server it is aimed at change, `sent` when a message was taken, `drop` when a clip is taken out. A composer that adds a way in calls all three.
- A server from before 1.95.0 answers no `uploads` in `/status`. There a file rides inside the message, 8 MB at most, and a larger one is refused as it is attached, with what to do about it.

## What the agent gets

The server reads the clip before the message goes on (`ClipReader` in tailscode-server; `docs/protocol.md` there has the wire). It looks at ten frames a second, keeps the ones where the picture changed, and lays them out on sheets with the time over each. A place that changes all along counts for less than one that changes once, or a clock crowds out the error that stood under it for half a second: that was the first real test, and the first version failed it. The agent is told that something small can fall between two frames, and has a command to look closer.

Words are heard on the device (`ClipListener`: Apple's dictation, or the Linux client's own) and ride along with their times, so no sound is sent anywhere to be written down. A clip in a language the device's dictation is not set to is sent without words.

A model that sees nothing is not offered a video at all (`ModelAbilities.videos`), and the guide says the honest limit: frames and words, never moving film.

## In the transcript

A sent video is drawn from the local file until the server's own row takes over, and hands it its still so nothing flashes (`NamedMediaStore.handStills`, `PictureStore.share`). The block the agent reads (`<attached-video …>`, `AttachedClip`) is taken out of the person's words by every reader; the tag and its attributes are added to and never renamed.

## Trying it

A scratch server on its own port and home, never the one that hosts the chat, and a clip with a short flash beside something that ticks. `scripts/dev-linuxapp.sh do 'attach=/path/clip.mp4'` attaches one off-screen; a proxy that lets 12 MB a second through and can be cut shows the progress, the wait and the resume.
