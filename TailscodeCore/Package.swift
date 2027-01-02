// swift-tools-version:6.0
import Foundation
import PackageDescription

let package = Package(
    name: "TailscodeCore",
    platforms: [.iOS(.v18), .macOS(.v15)],
    products: [
        .library(name: "TailscodeCore", targets: ["TailscodeCore"]),
        .library(name: "CTerminalEngine", targets: ["CTerminalEngine"]),
        .library(name: "TailscodeOnDevice", targets: ["TailscodeOnDevice"]),
        .library(name: "CRaidArt", targets: ["CRaidArt"]),
        .library(name: "CCastArt", targets: ["CCastArt"]),
        .executable(name: "raid-sound", targets: ["raid-sound"]),
    ],
    dependencies: [
        Kit.dependency
    ],
    targets: TerminalEngine.targets + SpeechEngine.targets + [
        .target(
            name: "TailscodeCore",
            dependencies: [
                "CTerminalEngine",
                "CSpeechEngine",
                "CPicture",
                "CRaidMix",
                "CVorbis",
                .product(name: "CodingAgentKit", package: "CodingAgentKit"),
                .product(name: "CodingAgentKitApple", package: "CodingAgentKit"),
                .product(name: "AgentTestSupport", package: "CodingAgentKit"),
                .product(
                    name: "LocalKit", package: "CodingAgentKit",
                    condition: .when(platforms: [.macOS, .linux])),
            ],
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
        .target(name: "CPicture", exclude: ["upstream/README.md"]),
        .target(name: "CRaidMix"),
        .target(name: "CVorbis", exclude: ["upstream", "stb_names.h"]),
        .target(name: "CRaidArt", exclude: ["music", "effects", "boss", "army"]),
        .target(name: "CCastArt", exclude: ["small", "large", "tiger", "steppe"]),
        .executableTarget(
            name: "raid-sound",
            dependencies: ["TailscodeCore", "CRaidArt"],
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
        .target(
            name: "TailscodeOnDevice",
            dependencies: ["TailscodeCore"],
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
        .target(name: "CHeapCount", path: "Tests/CHeapCount"),
        .testTarget(
            name: "TailscodeCoreTests",
            dependencies: ["TailscodeCore", "CRaidArt", "CCastArt", "CRaidMix", "CHeapCount"],
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
        .testTarget(
            name: "TailscodeOnDeviceTests",
            dependencies: ["TailscodeOnDevice"],
            resources: [.copy("Painter")],
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
    ]
)

/// The terminal emulator every client draws from: libghostty-vt (MIT), behind the small C door in
/// `CTerminalEngine` so no client holds an engine type.
///
/// Apple platforms take the release's own XCFramework, pinned by checksum. Linux has no prebuilt
/// library, so `scripts/ghostty-vt.sh` builds the same release from its signed source into
/// `Vendor/ghostty-vt` and this manifest links it when it is there. A tree without it still
/// builds: the door answers that there is no engine, and the terminal says so in words. The same
/// is true of the one slice the XCFramework does not carry, a simulator on an Intel Mac.
enum TerminalEngine {
    static let version = "1.0.1"
    static let checksum = "c0f9631277f726154c8f521954d17cdc41aac4626fc0df8cf925a19ee58e829b"

    static var targets: [Target] {
        #if os(Linux)
            let vendor = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
                .appendingPathComponent("Vendor/ghostty-vt").path
            let library = vendor + "/lib/libghostty-vt.a"
            guard FileManager.default.fileExists(atPath: library) else {
                return [.target(name: "CTerminalEngine")]
            }
            return [
                .target(
                    name: "CTerminalEngine",
                    cSettings: [.define("TS_HAS_GHOSTTY"), .unsafeFlags(["-I", vendor + "/include"])],
                    linkerSettings: [.unsafeFlags([library])])
            ]
        #else
            return [
                .binaryTarget(
                    name: "GhosttyVt",
                    url: "https://release.files.ghostty.org/libghostty-vt/\(version)/ghostty-vt-\(version).xcframework.zip",
                    checksum: checksum),
                .target(
                    name: "CTerminalEngine", dependencies: ["GhosttyVt"],
                    cSettings: [.define("TS_HAS_GHOSTTY")]),
            ]
        #endif
    }
}

/// The speech engine dictation listens with: tinyasr (GPL-3.0-or-later), behind the small C door in
/// `CSpeechEngine`. Its source is kept in `Upstream/tinyasr`, and `scripts/tinyasr.sh` builds what is
/// committed in `Binaries`: an XCFramework for Apple platforms and a static library for each Linux
/// processor. On any other processor the door answers that there is no engine.
enum SpeechEngine {
    static var targets: [Target] {
        #if os(Linux)
            let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().path
            #if arch(x86_64)
                let library = root + "/Binaries/linux-x86_64/libtinyasr.a"
            #elseif arch(arm64)
                let library = root + "/Binaries/linux-aarch64/libtinyasr.a"
            #else
                return [.target(name: "CSpeechEngine")]
            #endif
            return [
                .target(
                    name: "CSpeechEngine",
                    cSettings: [
                        .define("TS_HAS_TINYASR"), .unsafeFlags(["-I", root + "/Upstream/tinyasr/include"]),
                    ],
                    linkerSettings: [.unsafeFlags([library])])
            ]
        #else
            return [
                .binaryTarget(name: "TinyASR", path: "Binaries/TinyASR.xcframework"),
                .target(
                    name: "CSpeechEngine", dependencies: ["TinyASR"],
                    cSettings: [.define("TS_HAS_TINYASR")]),
            ]
        #endif
    }
}

/// Where CodingAgentKit is read from, which is a different answer for the two kinds of tree this
/// package lives in. The one on the author's machine has the Kit as a sibling working copy, so a
/// change that spans both lands in one edit; a staged copy for the build VM has it vendored beside
/// the manifest; and every other tree — a packager's clone, a CI runner's, a Flatpak build's — has
/// neither and resolves the published tag over the network. Trying them in that order is what lets
/// a stranger run `swift build` in a fresh clone without changing anything the release path does.
/// `TAILSCODE_KIT_REMOTE=1` skips straight to the tag, which packaging scripts set so a release can
/// never be built from an unpublished working copy.
enum Kit {
    static let remote = "https://github.com/guitaripod/CodingAgentKit.git"
    /// 0.24.1 adds `contextWindow` to the omp bridge's `/models` rows; a pin below it leaves
    /// every omp session's context ring on the client's name guess. 0.24.2 corrects the
    /// tailscode-server table: fable, opus and sonnet run a million-token window. 0.25.0 carries
    /// the delegate daemon's class and mode policies and its auth mode on the capabilities. 0.27.2
    /// folds an answer a server hands back under a second name into the one already held. 0.28.0
    /// splits an omp model name into its door and id and gives omp its own fallback ladder. 0.29.0
    /// carries background work's age and stall and the person's own end of it. 0.30.1 speaks
    /// opencode 2 — the backend finds out which generation a server runs and answers in it.
    /// 0.31.0 reads an update as a job and a release — the step a bridge's update is on, how it
    /// ended and what the new version brings — and asks for the project to be fetched now. 0.31.1
    /// keeps an opencode 2 conversation whole: a sent prompt appears as it is delivered, a file
    /// attachment no longer breaks the transcript, a shell run beside the chat streams live, a
    /// stopped or declined step is not a failure, and absolute file paths read and list. 0.31.2
    /// re-reads a bridge transcript with If-None-Match, so an unchanged one answers 304, shares one
    /// connection pool per set of deadlines, and sends every refresh read at once.
    /// 0.32.0 draws what opencode 2 writes for the reader as transcript notes, names the provider
    /// wait a turn sits out, winds a conversation back to a message with the way back open, and
    /// lets opencode 2 report its own cut-off turns and session usage. 0.33.0 reads what a Mac
    /// server's agents are allowed to touch — Full Disk Access — and asks it to open the pane.
    /// 0.33.2 keeps an ad-hoc Mac build's secrets in a file only its user can read.
    /// 0.34.0 waits on a turn from another process: a side-effect-free request a background
    /// URLSession can hold until the turn ends, and whether a bridge can really push.
    /// 0.35.0 lets a delegated patch wait to be read: review, the patch, apply and discard.
    /// 0.35.1 stops a Linux binary trapping on a resource bundle it was never given.
    /// 0.36.1 writes a streaming answer's saved transcript at most every thirty seconds and not
    /// at all when nothing changed. 0.37.0 speaks to a preview host: a Mac's simulator watched,
    /// read and touched. 0.38.0 speaks a voice call, says what a machine cannot do yet and carries a
    /// pairing link. 0.39.0 learns how far a server's clock is from this device's from the Date
    /// header of the answers it already gives. 0.42.0 names how long a request's cache writes
    /// live, which is what tells a client whether the prompt cache is still held.
    /// 0.42.1 names a fresh opencode 2 conversation: the model a prompt sets is read back
    /// before the prompt goes out, and a session the server has not titled yet is not mistaken
    /// for one called by its id. 0.43.0 holds a message queued behind a running turn on the
    /// server, so every client of the conversation shows the same queue and can edit, cancel and
    /// resume it. 0.44.0 reads the end of a held conversation ahead of the whole of it, so coming
    /// back to a long chat shows what the agent said while the phone was away after one small read.
    /// 0.45.0 restarts a bridge on request, with or without a newer build waiting.
    /// 0.46.0 spaces the writes of a heavy transcript by what it weighs, so a long conversation
    /// stops rewriting tens of megabytes to the phone's flash every half minute.
    /// 0.47.0 speaks a machine's schedules and the ACP agents a tailscode-server hosts.
    /// 0.48.0 reads a conversation once per refresh, a list that has not moved as a header, and a
    /// bridge's provider wait.
    /// 0.48.1 reads a transcript held from before the sidecar again, and keeps opencode 2's cut-off
    /// card when liveness could not be read.
    /// 0.49.0 shares one event connection per opencode 2 server and asks a Claude conversation's
    /// agent what fills its window.
    /// 0.50.0 hands a bridge the device's notification rules and holds a wait until the work
    /// settles rather than the turn.
    /// 0.51.0 carries a conversation's chapters from the servers that keep them.
    /// 0.51.1 says a dropped connection in a sentence rather than an error dump.
    /// 0.52.0 reads a failed turn a bridge kept on its answer.
    /// 0.53.0 carries the workflow run each agent belongs to.
    /// 0.54.0 carries what a chat's last answer said, for a list row nobody has read.
    /// 0.55.0 carries the limiter's verdict on a usage window, so a refusal is told apart from a
    /// reading rounded up to 100 %.
    /// 0.56.0 lets a Live Activity's registration say what its server does when the turn ends.
    /// 0.57.0 lets a device hand a server what it needs to start its Live Activities.
    /// 0.58.0 says whether a listed conversation's own turn is open, and whether a bridge took the
    /// device's Live Activity start token.
    /// 0.59.0 says when a desk's person is at it, so a phone can stay quiet while they are.
    /// 0.60.0 lets a phone hand a held notice to its bridge and dates each look a desk reports.
    /// 0.61.0 reads a bridge's notice (work the agent left running coming back) into a note.
    /// 0.62.0 says which answers a person stopped by hand, and when a waited-on turn ended.
    /// 0.63.0 edits and cancels a prompt waiting in opencode 2's inbox, in its own place in the
    /// queue and under its own id, so the phone can rewrite a message queued behind a running turn
    /// the way it already rewrites one a bridge holds.
    /// 0.64.0 speaks the masters a tailscode-server keeps (MachineExperts): standing roles whose tasks
    /// start fresh with a brief and end with a debrief, with their bench, guards, notebook and journal.
    /// 0.65.0 speaks to a shell a server holds: the terminal's wire, link and mock. 0.65.1 makes
    /// the mock's shell bash.
    /// 0.66.0 holds a shell on opencode 2 too, in opencode's own pty.
    /// 0.67.0 seats an opencode workflow's agents on the call that started their run.
    /// 0.68.0 passes over opencode events that cannot concern a listener before decoding them.
    /// 0.69.0 fetches a file an agent names by its path and asks a bridge for a ticket a player
    /// streams it from.
    /// 0.70.0 asks a bridge for a copy Apple's players read, streams a named file to disk, and says
    /// what the app shows on every request.
    /// 0.71.0 keeps a transcript's pictures on disk instead of in its messages, receives a
    /// transcript page into a file, and lets go of a bridge's held transcripts when asked.
    /// 0.72.0 says when an agent's key is the other way in beside its own sign-in.
    /// 0.74.1 reads a terminal's pty on Linux as bytes rather than as text, so a replay that is
    /// not valid UTF-8 — or a frame cut in two mid-character — no longer traps the process.
    /// 0.75.0 opens a chat on its last messages instead of on the whole conversation above them,
    /// and retries a read that failed rather than waiting to be reopened.
    /// 0.76.0 asks only for what is new after the newest message a chat holds, so a reopen of a
    /// long conversation costs one small request instead of the whole transcript.
    /// 0.79.0 to 0.84.0 are the one bridge: a bridge lists the chats opencode and Oh My Pi hold
    /// themselves, an app declares that it shows them server by server, a hosted agent's leave is
    /// a permission card, one command runs through a terminal a server lends, a bridge says
    /// which chat each id of an older server was, and a conversation says for itself whether it
    /// can be wound back.
    /// 0.85.0 speaks to the bridge alone: the clients for an agent's own server are gone, and a
    /// saved entry for one is read only to be moved (`FormerServer`).
    /// 0.86.0 asks a bridge to turn an agent's former server off on its machine and to let in a
    /// device that holds only that server's password.
    /// 0.86.1 calls the bridge tailscode-server, as its 1.52.0 does, in its logs and its words.
    /// 0.87.0 reads a server's cores and asks it to leave the fast ones to the person.
    /// 0.88.0 lends them back to agents while the person is away. 0.89.0 restarts a server now,
    /// without waiting for quiet. 0.90.0 lends some fast cores while the person is here and asks
    /// whether a lock and a screen held awake count. 0.94.0 keeps agents off the fast cores while
    /// a Steam game runs. 0.95.0 reads the effort level each answer ran at.
    /// 0.96.0 says when a machine's agents changed, on the socket the list already holds.
    /// 0.97.0 speaks composer predictions: the bridge's ghosted next prompt and the rules that clean it.
    /// 0.98.0 speaks model peers: the roster a send carries, a run on its lead's card, and its stop.
    /// 0.100.0 reads why a model's provider refused, on a catalog row and on a failed peer run,
    /// a spent free allowance included. 0.101.0 registers a chat as a row on its server's Live
    /// Activity board. 0.102.0 reads how many phones a bridge heard from. 0.103.0 carries the media
    /// a tool call made and asks for pictures cut to a tile's size. 0.104.0 carries a model's
    /// family, so a codenamed local model can wear its maker's face. 0.105.0 re-reads a chat as what
    /// changed since the copy it holds, and shows the end of one it holds none of before the rest.
    /// 0.106.0 sends a level without a message, which a running turn takes in at its next step,
    /// and 0.106.1 has the demo take it too. 0.107.0 says when a chat's latest turn ran at
    /// ultracode, which the level alone reads as max. 0.108.0 times a workflow from its own launch.
    /// 0.109.0 tells a server the app is in front, where nobody sees its Live Activity. 0.109.1
    /// keeps a transcript answered again in the storage it is held in, which readings are told by.
    /// 0.110.0 shows a computer's own Claude Code chats with no server between (LocalKit) and says
    /// what a chat has stopped to ask.
    /// 0.111.0 shows a local chat's pictures as the model saw them, whatever became of their files.
    /// 0.112.0 keeps what a person chose on their servers, so icons are the same on every device.
    /// 0.115.0 shows a turn stopped from the press, and gets the stop through a dead connection.
    /// 0.116.0 carries a video to the server ahead of its message, in pieces that survive a drop.
    /// 0.117.0 lets a message name another chat, which its model may read and ask.
    /// 0.119.0 names the project a chat with no folder worked in, and fetches that project's icon.
    /// 0.120.0 carries what each machine spent in a plan's window, and prices every model by its version.
    /// 0.121.0 lets a second model join a conversation and says whose words each answer is.
    /// 0.124.0 asks for a 3D model an agent made: Blender's picture of it, and a copy to turn.
    /// 0.127.0 asks the bridge for the OpenRouter balance: `/usage/openrouter`, the prepaid
    /// credits the server reads with the key its own machine spends with, so a balance joins the
    /// gauges with no key carried by the app. 0.128.0 asks the same way for DeepSeek
    /// (`/usage/deepseek`) and carries the currency a balance's money is named in. 0.129.0 asks
    /// the same way for Ollama Cloud (`/usage/ollama-cloud`), the plan's session and weekly
    /// windows. 0.130.0 asks for the three at the same time, so the gauges wait for the slowest
    /// of them and no longer for their sum. 0.131.0 is a computer introducing itself to a waiting
    /// phone (`PairingCall`). 0.132.0 has the person's own model say what finished work came to
    /// (`FinishedWorkTeller`) and names that model to the servers that push (`NoticeWriter`).
    static let version = Version(0, 132, 0)

    static var dependency: Package.Dependency {
        let forced = ProcessInfo.processInfo.environment["TAILSCODE_KIT_REMOTE"] ?? ""
        guard forced.isEmpty || forced == "0" else {
            return .package(url: remote, from: version)
        }
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        for candidate in ["../../../swift/CodingAgentKit", "../vendor/CodingAgentKit"] {
            let path = root.appendingPathComponent(candidate).standardizedFileURL.path
            if FileManager.default.fileExists(atPath: path + "/Package.swift") {
                return .package(path: candidate)
            }
        }
        return .package(url: remote, from: version)
    }
}
