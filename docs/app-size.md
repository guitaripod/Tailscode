# What the iPhone and iPad app weighs

The App Store said 253.6 MB for 2.4.2. This is where that was, what was taken out and how to weigh it again.

## Where it was, and is

Unsigned Release builds of 2027-01-01 and 2027-01-02, in MB:

| Part | Before | After |
|---|---|---|
| The app's program | 124.6, of which 65 were the Colosseum's pictures, films and score | 87.9 |
| The catalog of words, once in the app and once in each of four extensions | 73.0 | 15.7 |
| The widget's program | 35.3 | 8.2 |
| The other three extensions' programs | 2.9 | 2.9 |
| Everything else: icons, MidgarKit's resources, sounds | 14 | 14 |
| **All of it** | **250.0** | **128.6** |

## An extension carries what it uses

**Code.** The widget linked `TailscodeCore` for a few dozen types and got all of it. Xcode links a package's module as one object, so nothing of it is dropped as unused, whatever is asked of the linker. The widget now compiles the 75 files it reads by path, as the two notification extensions did before it, with `CORE_BY_PATH` set so that the files it shares with the app do not import the module. For that a file that held what a widget says beside what only the app does became two: `AgentLine.swift` and `AgentLine+Transcript.swift`, `LiveActivityBrief.swift` and `LiveActivityBrief+Transcript.swift`.

When the widget does not build after a change in Core, the file it reads has come to use one it does not have. Either that file is light and goes on the widget's list in `project.yml`, or what was added belongs in the file beside it.

**Words.** Every bundle looks its words up in its own catalog, so each extension carried nine thousand in sixteen languages. `scripts/extension-strings.py` runs as a build phase in each: it reads the literals of the Swift files the target compiles, keeps the keys one of them can be and has `xcstringstool` compile those. The widget says some six hundred, the notification service under a hundred. A word added to a view is found by itself. A key put together from parts at run time would be lost, so there must be none; `scripts/extension-strings.py --files LIST --keys` prints what is kept.

## The raid is fetched, not carried

The raid's thirteen bosses, its army, its score and its effects are 37 MB, a room of the Colosseum that many never open. The Mac and Linux embed them (`CRaidArt`). The iPhone and iPad app links none of it (`TailscodeMetal/Package.swift`) and fetches one file the first time somebody goes there.

- **The file.** `scripts/raid-pack.py` lays everything in `CRaidArt` in one pack, `raid-<digest>.pack.gz`, 34 MB, and writes its address, size and digests to `RaidPack+Published.swift`. `--upload` puts it into the R2 bucket `tailscode-art`, public at `tailscode-art.midgarcorp.cc`, from the machine where wrangler is logged in. The name carries the digest, so a pack is never written over, and none is taken away: a copy of the app goes on asking for the one it was built with. `RaidPackTests` fails when the art has changed and the pack has not.
- **The store.** `FilePackStore`, which dictation's language packs are kept by too: fetched once, held to the pinned SHA-256, opened, moved into place whole, left out of backups, dropped after four months without a raid, and never more than 90 MB. `PackShelf` maps the file and hands Core the same bytes `CRaidArt` would.
- **Meanwhile.** The choice is kept at once (`ColosseumStyleStore.current`), and what is shown is the room before it (`.shown`) until the pack is here, with a line under the headline that says how far it is (`RaidArrivalView`) or offers to try again. Then the door opens as it always does. Somebody whose Colosseum opens on the raid already has it fetched behind Home, on a network that costs nothing (`RaidArrival.prepare`).
- **Without the network.** `TAILSCODE_RAID_ART=<repo>/TailscodeCore/Sources/CRaidArt` in a simulator's launch reads the files from the folder, and nothing is fetched. `TAILSCODE_RAID_PACK=<address>` has a debug build fetch the pack from there, a server that is slow or refuses.

The sculpted characters, the tiger's films and the steppe (29 MB) stay in the app: the characters are its icons everywhere, and the hunt is the room the Colosseum opens on, which should be whole the first time. On-Demand Resources would have carried the pack for nothing, but iOS 27 deprecates them, and what Apple offers instead begins at iOS 26.

## Weighing it

```
xcodebuild -project Tailscode.xcodeproj -scheme Tailscode -configuration Release -destination 'generic/platform=iOS' \
  -derivedDataPath <folder> CODE_SIGNING_ALLOWED=NO DEPLOYMENT_POSTPROCESSING=YES STRIP_INSTALLED_PRODUCT=YES build
find <folder>/Build/Products/Release-iphoneos/Tailscode.app -type f -exec stat -f %z {} + | awk '{s+=$1} END {print s/1e6}'
```

The App Store shows about 1.5 % more than that. Without the two stripping settings every program is counted with its symbols.
