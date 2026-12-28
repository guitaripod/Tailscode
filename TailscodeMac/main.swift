import AppKit
import CodingAgentKit
import CodingAgentKitApple
import Foundation
import TailscodeCore

/// Anything that is not a request to open a window is answered before AppKit starts. A Mac
/// reached over ssh has no window server, and `NSApplicationMain` blocks before it ever reaches
/// the delegate there — so the headless paths run on the main queue directly and the app is only
/// started when there is a screen to start it on.
enum MacCLI {
    static var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
    }

    /// Keeps a headless path on the main loop until it ends the process itself. `CFRunLoopRun`
    /// comes back whenever AppKit ends the loop under a check (a sheet drawn with no application
    /// behind it does), and falling out of it would start the real app, window and all, in the
    /// middle of a self-test.
    static func runHeadless() -> Never {
        while true { CFRunLoopRun() }
    }

    static let usage = """
        tailscode-mac — drive your coding agents over Tailscale

          TailscodeMac                          open the window
          TailscodeMac --demo                   open the scripted demo world (no server)
          TailscodeMac --connect <address>      save a server (--password, --name)
          TailscodeMac --selftest               check the whole chain with no display
          TailscodeMac --shot <path>            draw the window to a PNG (--shot-delay, --shot-size, --shot-scale, --shot-chrome)
          TailscodeMac --tree <path>            write every view's frame and ambiguity to a file
          TailscodeMac --open <surface>         open a named window first (servers, preferences, …)
          TailscodeMac --bench <transcript.json …>  time what cached transcripts cost to show
          TailscodeMac --bench brain  time a streamed token, opening and closing one Ironwit, and a scroll event over it
          TailscodeMac --bench tiles[=N:R:K:S]  time a window of panes: open, divider, resize, or N streaming (--bench-tiles is the older spelling)
          TailscodeMac --bench sidebar[=CHATS:SECONDS]  time the chat list's draws against TAILSCODE_HOST's pushes, padded to CHATS
          TailscodeMac --bench sidebar-rows  time the chat list's table laying out steps, rows changing heading and a scroll, no server
          TailscodeMac --bench memory=ID,ID[:SETTLE:HOLD]  say what TAILSCODE_HOST's named chats cost in memory, open, shed and closed
          TailscodeMac --flight [minutes]       print the flight recorder's ring, newest last
          TailscodeMac --version
        """

    static let knownOptions: Set<String> = {
        var options: Set<String> = [
            "--selftest", "--connect", "--password", "--name", "--demo",
            "--shot", "--shot-delay", "--shot-size", "--shot-scale", "--shot-chrome", "--tree",
            "--tree-constraints", "--open",
            "--bench", "--bench-tiles", "--legacy", "--canvas", "--counts", "--flight", "--version",
            "--help", "-h",
        ]
        #if DEBUG
            options.insert("--shot-live")
            options.insert("--simulate-free")
            options.insert("--neural-shot")
            options.insert("--neural-bench")
            options.insert("--neural-view")
            options.insert("--neural-quad")
        #endif
        return options
    }()

    /// Whether an argument is a flag this CLI was never taught. A single dash and a capital —
    /// `-AppleLanguages (de)`, `-NSDocumentRevisionsDebugMode YES` — is a default for AppKit's own
    /// argument domain, which Xcode passes on every run and a translator uses to see a language,
    /// so it is the frameworks' to read rather than a typo to refuse.
    static func isStray(_ argument: String) -> Bool {
        guard argument.hasPrefix("-"), !knownOptions.contains(argument) else { return false }
        let head = argument.dropFirst().first
        return argument.hasPrefix("--") || !(head?.isUppercase ?? false)
    }
}

/// `TailscodeMac --connect <address> [--password <pw>] [--name <label>]`
/// saves a server so the installed app has one without anything in its environment. The address
/// is read the same way the phone reads one, and the server is probed before it is saved — a
/// typo fails here, named, rather than becoming a row that never loads.
enum Connect {
    static var isRequested: Bool { CommandLine.arguments.contains("--connect") }

    static func run() async -> Never {
        let arguments = CommandLine.arguments
        guard let index = arguments.firstIndex(of: "--connect"), index + 1 < arguments.count
        else {
            report(
                "usage: TailscodeMac --connect <address> [--password <pw>] [--name <label>]")
            exit(1)
        }
        let raw = arguments[index + 1]
        let password = value(of: "--password", in: arguments)
            ?? ProcessInfo.processInfo.environment["TAILSCODE_PASSWORD"]

        guard
            case .address(let address) = HostAddress.read(
                raw, defaultPort: HostAddress.bridgePort)
        else {
            report("that address did not read as a server: \(raw)")
            exit(1)
        }

        let profile = ConnectionProfile(
            id: UUID().uuidString,
            name: value(of: "--name", in: arguments) ?? address.displayHost,
            backend: .claudeCode,
            baseURL: address.url,
            username: ProbeSweep.bridgeUsername)

        guard let probe = profile.makeBackend(password: password) else { exit(1) }
        do {
            let health = try await ServerProbe.health(of: probe)
            let store = try ConnectionProfileStore()
            try store.save(profile, password: password)
            report("saved \(profile.name) — \(health.version ?? "connected")")
            exit(0)
        } catch {
            report("could not reach \(address.url.absoluteString): \(error)")
            exit(1)
        }
    }

    private static func value(of flag: String, in arguments: [String]) -> String? {
        guard let index = arguments.firstIndex(of: flag), index + 1 < arguments.count else {
            return nil
        }
        return arguments[index + 1]
    }

    private static func report(_ line: String) {
        FileHandle.standardOutput.write(Data((line + "\n").utf8))
    }
}

/// The two video sites' tokens belong wherever this Mac already keeps a secret, which is the same
/// data-protection Keychain the connection profiles put their passwords in — one service, one
/// store, no second place for a credential to be. Handed over before anything reads an account:
/// an uninstalled store makes every account read as signed out, which is a feature quietly missing
/// rather than a failure.
TailscodeLogging.configure()
MediaAccounts.install(KeychainSecretStore())
StagedRun.begin()

if TranscriptBench.isRequested {
    NeuralGistDesk.shared.isMuted = true
    ComposerPrediction.isMuted = true
    NeuralListStart.override = .everything
    BrainPanels.override = .standard
    Money.speaksDollarsOnly = true
    ModelNews.isMuted = true
    ModelIntelDesk.isMuted = true
    TranscriptBench.run()
}

if TileCanvasBench.isRequested {
    TileCanvasBench.run()
}

#if DEBUG
    if NeuralShot.isRequested {
        NeuralShot.run()
    }
#endif

if SelfTest.isRequested {
    Task { await SelfTest.run() }
    MacCLI.runHeadless()
}

if CommandLine.arguments.contains("--flight") {
    FlightWriter.printRing()
}

if CommandLine.arguments.contains("--version") {
    print("tailscode-mac \(MacCLI.version)")
    exit(0)
}

if CommandLine.arguments.contains("--help") || CommandLine.arguments.contains("-h") {
    print(MacCLI.usage)
    exit(0)
}

if let stray = CommandLine.arguments.dropFirst().first(where: MacCLI.isStray) {
    print("unknown option \(stray)\n\n\(MacCLI.usage)")
    exit(2)
}

if Connect.isRequested {
    Task { await Connect.run() }
    dispatchMain()
}

if CommandLine.arguments.contains("--demo") {
    DemoMode.enterForThisLaunch()
}

let delegate = AppDelegate()
NSApplication.shared.delegate = delegate
_ = NSApplicationMain(CommandLine.argc, CommandLine.unsafeArgv)
