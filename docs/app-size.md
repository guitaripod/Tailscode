# What the iPhone and iPad app weighs

The App Store said 253.6 MB for 2.4.2. This is where that was, what was taken out and how to weigh it again.

## Where it was

An unsigned Release build of master on 2027-01-01, 250.0 MB:

| Part | MB |
|---|---|
| The app's program | 124.6, of which 65 are the Colosseum's pictures, films and score |
| The catalog of words, once in the app and once in each of four extensions | 73.0 |
| The widget's program | 35.3 |
| The other three extensions' programs | 2.9 |
| Everything else: icons, MidgarKit's resources, sounds | 14 |

## An extension carries what it uses

**Code.** The widget linked `TailscodeCore` for a few dozen types and got all of it. Xcode links a package's module as one object, so nothing of it is dropped as unused, whatever is asked of the linker. The widget now compiles the 75 files it reads by path, as the two notification extensions did before it, with `CORE_BY_PATH` set so that the files it shares with the app do not import the module. For that a file that held what a widget says beside what only the app does became two: `AgentLine.swift` and `AgentLine+Transcript.swift`, `LiveActivityBrief.swift` and `LiveActivityBrief+Transcript.swift`.

When the widget does not build after a change in Core, the file it reads has come to use one it does not have. Either that file is light and goes on the widget's list in `project.yml`, or what was added belongs in the file beside it.

**Words.** Every bundle looks its words up in its own catalog, so each extension carried nine thousand in sixteen languages. `scripts/extension-strings.py` runs as a build phase in each: it reads the literals of the Swift files the target compiles, keeps the keys one of them can be and has `xcstringstool` compile those. The widget says some six hundred, the notification service under a hundred. A word added to a view is found by itself. A key put together from parts at run time would be lost, so there must be none; `scripts/extension-strings.py --files LIST --keys` prints what is kept.

## Weighing it

```
xcodebuild -project Tailscode.xcodeproj -scheme Tailscode -configuration Release -destination 'generic/platform=iOS' \
  -derivedDataPath <folder> CODE_SIGNING_ALLOWED=NO DEPLOYMENT_POSTPROCESSING=YES STRIP_INSTALLED_PRODUCT=YES build
find <folder>/Build/Products/Release-iphoneos/Tailscode.app -type f -exec stat -f %z {} + | awk '{s+=$1} END {print s/1e6}'
```

The App Store shows about 1.5 % more than that. Without the two stripping settings every program is counted with its symbols.
