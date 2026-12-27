import AgentTestSupport
import CodingAgentKit
import Foundation
import TailscodeCore

#if DEBUG
    /// The sentences that are filmed. Each was really sent to an agent once.
    extension FilmTalk {
        static let race = FilmTalk(
            id: "race", title: "Fix the flaky reconnect test", machine: "studio", folder: "/Users/demo/dev/pulse",
            ask: FilmWords.said("The reconnect test fails maybe one run in five on CI. Find the race and fix it."),
            plan: ["Read how the wait is timed", "Fix the race in the test", "Run it 200 times"].map(FilmWords.said),
            steps: [
                Step(
                    tool: "Read", input: ["file_path": .string("Sources/Pulse/ReconnectScheduler.swift")],
                    title: "Read Sources/Pulse/ReconnectScheduler.swift",
                    output: "final class ReconnectScheduler {\n    var baseDelay: Duration = .milliseconds(400)\n    var jitter: ClosedRange<Double> = 0.6...1.4\n}"),
                Step(
                    tool: "Edit",
                    input: [
                        "file_path": .string("Tests/PulseTests/ReconnectTests.swift"),
                        "old_string": .string("let scheduler = ReconnectScheduler()"),
                        "new_string": .string("let scheduler = ReconnectScheduler()\nscheduler.jitter = 1...1"),
                    ],
                    title: "Edit Tests/PulseTests/ReconnectTests.swift", output: "Applied 1 edit"),
                Step(
                    tool: "Bash", input: ["command": .string("swift test --repeat 200"), "description": .string(FilmWords.said("Run it 200 times"))],
                    title: "swift test --repeat 200", output: "Executed 200 runs, with 0 failures"),
            ],
            reply: FilmWords.said(
                [
                    "Found it. The scheduler adds up to **40% jitter** to a 400 ms wait, so it can take 560. The test gives it 500.",
                    still == nil ? "```swift\nlet scheduler = ReconnectScheduler()\nscheduler.jitter = 1...1\n```\n\n\(raceRuns)" : raceRuns,
                ] + (still == "table" ? [] : ["The test sets its own jitter now, and the other 147 still pass."])),
            seconds: 9.4)

        private static let still = ProcessInfo.processInfo.environment["TAILSCODE_FILM_STILL"]

        private static let raceRuns = FilmWords.table([["200 runs", "Failed"], ["Before", "41"], ["After", "**0**"]])

        /// What is asked every weekday at half past seven.
        static let morning = FilmWords.said("What broke overnight? Three lines, with links.")

        static let game = FilmTalk(
            id: "game", title: "StarCraft II at 144", machine: "homelab", folder: "/home/demo",
            ask: "Lock StarCraft II at 144 fps on the big screen.",
            plan: ["Find where it keeps its settings", "Cap matches and menus", "Start it and count"],
            steps: [
                Step(
                    tool: "Read", input: ["file_path": .string("StarCraft II/Variables.txt")],
                    title: "Read StarCraft II/Variables.txt", output: "frameratecap=0\nframeratecapGlue=0\nvsync=1"),
                Step(
                    tool: "Edit",
                    input: [
                        "file_path": .string("StarCraft II/Variables.txt"),
                        "old_string": .string("frameratecap=0\nframeratecapGlue=0\nvsync=1"),
                        "new_string": .string("frameratecap=144\nframeratecapGlue=144\nvsync=0"),
                    ],
                    title: "Edit StarCraft II/Variables.txt", output: "Applied 1 edit"),
                Step(
                    tool: "Bash", input: ["command": .string("steam steam://rungameid/12210"), "description": .string("Start it on the big screen")],
                    title: "Start it on the big screen", output: "144.0 fps"),
            ],
            reply:
                "**It sits at 144 now**, in a match and in the menus.\n\n| Setting | Was | Now |\n|---|---|---|\n| In a match | none | **144** |\n| In the menus | none | **144** |\n| VSync | on | off |\n\nVSync is off so the cap alone does the pacing. I started it on the big screen to check, and it is waiting there.",
            seconds: 9.2)

        /// The recording is played in the answer, from the file `TAILSCODE_FILM_CLIP` points at.
        @MainActor static var clip: FilmTalk {
            let path = "/Users/demo/Downloads/ScreenRecording_12-05_framed.mp4"
            return FilmTalk(
                id: "clip", title: "Send me the recording", machine: "studio", folder: "/Users/demo/Downloads",
                ask: "Frame the latest screen recording in Downloads and send it to my phone.",
                steps: [
                    Step(
                        tool: "Bash", input: ["command": .string("ls -t ~/Downloads | head -1"), "description": .string("Find the newest recording")],
                        title: "Find the newest recording", output: "ScreenRecording_12-05.mov"),
                    Step(
                        tool: "Bash", input: ["command": .string("frames video ScreenRecording_12-05.mov"), "description": .string("Frame it in an iPhone")],
                        title: "Frame it in an iPhone", output: path),
                ],
                reply: "Framed in an iPhone 17 Pro, the one it was recorded on. Seven seconds, no sound.\n\n\(path)",
                seconds: 6.6,
                files: FilmWords.prop("TAILSCODE_FILM_CLIP").map { [path: $0] } ?? [:])
        }

        static let mirrored = FilmTalk(
            id: "mirrored", title: "Two displays, one picture", machine: "homelab", folder: "/home/demo",
            ask: FilmWords.said("Why are my two displays mirrored now?"),
            steps: [
                Step(
                    tool: "Bash", input: ["command": .string("kscreen-doctor -o"), "description": .string("Read where the displays stand")],
                    title: "Read where the displays stand", output: "DP-3 0,0 3840x2160\nHDMI-A-1 0,0 3840x2160"),
                Step(
                    tool: "Bash",
                    input: ["command": .string("kscreen-doctor output.HDMI-A-1.position.3840,0"), "description": .string("Put the TV beside the desk")],
                    title: "Put the TV beside the desk", output: "ok"),
            ],
            reply: FilmWords.said([
                "Both stood at the same spot, so they drew the same picture. The TV moved there when it woke up.",
                FilmWords.table([["Display", "Was at", "Now at"], ["Desk", "0, 0", "0, 0"], ["TV", "0, 0", "**3840, 0**"]]),
                "They are side by side again, and stay so after a restart.",
            ]),
            seconds: 7.8)

        /// It is sent with the picture `TAILSCODE_FILM_PICTURE` points at.
        @MainActor static let refused = FilmTalk(
            id: "refused", title: "Overwatch will not start", machine: "homelab", folder: "/home/demo",
            ask: FilmWords.said("Getting this error when I launch Overwatch on Steam."),
            steps: [
                Step(
                    tool: "Read", input: ["file_path": .string("steam-2357570.log")],
                    title: "Read steam-2357570.log", output: "err:module:import_dll Library VCRUNTIME140_1.dll not found"),
                Step(
                    tool: "Bash",
                    input: ["command": .string("protontricks 2357570 vcrun2022"), "description": .string("Put the missing library back")],
                    title: "Put the missing library back", output: "ok"),
            ],
            reply: FilmWords.said([
                "The game’s own Windows folder has lost **VCRUNTIME140_1.dll**, which comes with Microsoft’s C++ runtime.",
                "I put the runtime back and started the game to check. It is at the menu now.",
            ]),
            seconds: 7.4, files: FilmWords.prop("TAILSCODE_FILM_PICTURE").map { [shot: $0] } ?? [:], picture: shot)

        private static let shot = "/home/demo/.tailscode/uploads/Screenshot.png"

        /// Answered by a model that runs on the machine it asks about.
        static let processes = FilmTalk(
            id: "processes", title: "Anything odd running", machine: "homelab", folder: "/home/demo", agent: .openCode,
            model: "gemma4:27b", models: hosted + own, ask: FilmWords.said("Check all my processes for anything weird."),
            steps: [
                Step(
                    tool: "Bash", input: ["command": .string("ps -eo pid,lstart,%cpu,comm --sort=-%cpu"), "description": .string("List what is running")],
                    title: "List what is running", output: "41877 Tue 22:14 187 headless_shell"),
                Step(
                    tool: "Bash", input: ["command": .string("readlink /proc/41877/cwd"), "description": .string("See where it came from")],
                    title: "See where it came from", output: "/home/demo/dev/pulse"),
            ],
            reply: FilmWords.said([
                "One is odd: a **headless browser** left over from Tuesday’s tests, still drawing a page nobody sees. The rest belongs here.",
                FilmWords.table([
                    ["Process", "CPU", "Since"], ["headless_shell", "**187%**", "Tuesday"], ["postgres", "2%", "the restart"], ["syncthing", "1%", "the restart"],
                ]),
                "Shall I stop it?",
            ]),
            seconds: 6.8)

        /// Every machine and what it can run, the one the chat is on first.
        static let fleet = [("homelab", hosted + own), ("studio", hosted), ("office", hosted), ("laptop", hosted)].enumerated().map { n, machine in
            ModelSource(
                profileID: machine.0, name: machine.0, backend: .openCode, models: machine.1, isCurrent: n == 0, allowsServerDefault: false,
                acceptsAnyModelID: false)
        }

        /// The ones used lately, from as many houses.
        static let recent = [("openai", "gpt-5.6-codex"), ("google", "gemini-3.5-pro"), ("deepseek", "deepseek-v4-pro")].map {
            ModelSelection(providerID: $0.0, modelID: $0.1)
        }

        private static let own = [
            ModelInfo(id: "qwen3-coder:30b", name: "Qwen3 Coder", providerID: "ollama"),
            ModelInfo(id: "gemma4:27b", name: "Gemma 4", providerID: "ollama"),
            ModelInfo(id: "gpt-oss:120b", name: "GPT-OSS 120B", providerID: "ollama"),
        ]

        private static let hosted: [ModelInfo] = [
            ("claude-opus-5", "Opus", "anthropic"), ("claude-sonnet-5", "Sonnet", "anthropic"), ("claude-haiku-4-5", "Haiku", "anthropic"),
            ("gpt-5.6-codex", "GPT-5.6 Codex", "openai"), ("gpt-5.6-luna", "GPT-5.6 Luna", "openai"),
            ("gemini-3.5-pro", "Gemini 3.5 Pro", "google"), ("gemini-3.5-flash", "Gemini 3.5 Flash", "google"),
            ("deepseek-v4-pro", "DeepSeek V4 Pro", "deepseek"), ("grok-5-fast", "Grok 5 Fast", "xai"), ("kimi-k3", "Kimi K3", "moonshot"),
            ("mistral-large-3", "Mistral Large 3", "mistral"),
        ].map { id, name, house in
            ModelInfo(
                id: id, name: name, providerID: house, capabilities: ModelCapabilities(attachment: true, imageInput: true, pdfInput: false),
                variants: house == "anthropic" || house == "openai" ? ["low", "medium", "high"] : [])
        }

        /// A finished turn and the change it left behind, for whatever reads the machine itself.
        static let change = FilmTalk(
            id: "change", title: "Fix the flaky reconnect test", machine: "studio", folder: "/Users/demo/dev/pulse",
            ask: "The reconnect test fails maybe one run in five on CI. Find the race and fix it.",
            git: GitSnapshot(
                root: "/Users/demo/dev/pulse", branch: "reconnect-jitter", head: "4c1d9aa0", upstream: "origin/reconnect-jitter", ahead: 1,
                fetchedAt: Date().addingTimeInterval(-540),
                changes: [
                    GitChange(path: "Sources/Pulse/Reconnect.swift", worktree: "M", insertions: 34, deletions: 9),
                    GitChange(path: "Tests/PulseTests/ReconnectTests.swift", worktree: "M", insertions: 12, deletions: 3),
                    GitChange(path: "Tests/PulseTests/FixedJitter.swift", untracked: true, insertions: 11),
                ],
                commits: [
                    ("Wait for the close frame before reconnecting", 5_400.0), ("Add a jittered backoff to the socket", 81_000.0),
                    ("Split the socket’s states into their own type", 170_000.0),
                ].enumerated().map { n, commit in
                    GitCommitSummary(
                        hash: "film-commit-\(n)", short: ["4c1d9aa0", "9e02b7f1", "51aa3c08"][n], subject: commit.0, author: "you",
                        at: Date().addingTimeInterval(-commit.1), refs: n == 0 ? ["HEAD -> reconnect-jitter"] : [])
                }, changedTotal: 3),
            patches: ["Sources/Pulse/Reconnect.swift": patch],
            shell: MockTerminalWorld(
                directory: "/Users/demo/dev/pulse", files: ["Package.swift", "README.md", "Sources", "Tests"],
                answers: [
                    "git status -s":
                        " \u{1b}[31mM\u{1b}[0m Sources/Pulse/Reconnect.swift\n \u{1b}[31mM\u{1b}[0m Tests/PulseTests/ReconnectTests.swift\n\u{1b}[31m??\u{1b}[0m Tests/PulseTests/FixedJitter.swift",
                    "swift test":
                        "\u{1b}[2mBuilding for debugging...\u{1b}[0m\n\u{1b}[2m[41/41] Linking PulseTests\u{1b}[0m\n\u{1b}[32m✔\u{1b}[0m Suite \u{1b}[1mBackoff\u{1b}[0m passed after 0.108 s\n\u{1b}[32m✔\u{1b}[0m Suite \u{1b}[1mReconnect\u{1b}[0m passed after 0.412 s\n\u{1b}[32m✔\u{1b}[0m Suite \u{1b}[1mSocket\u{1b}[0m passed after 0.655 s\n\u{1b}[32m✔\u{1b}[0m \u{1b}[1m148 tests\u{1b}[0m in 21 suites passed after 2.031 s",
                    "git log --oneline -3":
                        "\u{1b}[33m4c1d9aa\u{1b}[0m Wait for the close frame\n\u{1b}[33m9e02b7f\u{1b}[0m Add a jittered backoff\n\u{1b}[33m51aa3c0\u{1b}[0m Split the socket's states",
                ]))

        private static let patch = """
            diff --git a/Sources/Pulse/Reconnect.swift b/Sources/Pulse/Reconnect.swift
            index 7c02e5d..b41f9a0 100644
            --- a/Sources/Pulse/Reconnect.swift
            +++ b/Sources/Pulse/Reconnect.swift
            @@ -4,24 +4,31 @@
             final class ReconnectScheduler {
                 let backoff: Backoff
            +    let jitter: any JitterSource
                 private var failures = 0
            \u{20}
            -    init(_ backoff: Backoff = .usual) {
            +    init(
            +        _ backoff: Backoff = .usual,
            +        jitter: any JitterSource = .dice
            +    ) {
                     self.backoff = backoff
            +        self.jitter = jitter
                 }
            \u{20}
                 func nextDelay() -> Duration {
            -        let wait = backoff.wait(failures)
            -        let dice = Double.random(
            -            in: 0.6...1.4)
            -        failures += 1
            -        return wait * dice
            +        defer { failures += 1 }
            +        return backoff.wait(failures)
            +            * jitter.factor(0.6...1.4)
                 }
            \u{20}
                 func reset() {
                     failures = 0
                 }
             }
            @@ -41,3 +48,24 @@
            +/// Where the scheduler gets its dice.
            +protocol JitterSource: Sendable {
            +    func factor(
            +        _ range: ClosedRange<Double>
            +    ) -> Double
            +}
            +
            +/// Always the same, for a test.
            +struct FixedJitter: JitterSource {
            +    let value: Double
            +
            +    func factor(
            +        _: ClosedRange<Double>
            +    ) -> Double { value }
            +}
            +
            +struct Dice: JitterSource {
            +    func factor(
            +        _ range: ClosedRange<Double>
            +    ) -> Double {
            +        .random(in: range)
            +    }
            +}
            """
    }
#endif
