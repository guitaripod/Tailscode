import CodingAgentKit
import Foundation

/// A machine with fast and efficient cores can leave the fast ones to the person sitting at it,
/// and the server can time every core so the choice is made on that machine's numbers. Every
/// client draws the same thing from this: one bar per core, the fast ones first, each as tall as
/// it measured, coloured by who gets it, with one switch and one press under it.
public enum MachineCoresReading {
    public static let symbol = "cpu"

    /// Only a machine that can actually leave cores free shows anything: a Mac, a processor with
    /// one kind of core, and a server too old for the route show nothing, never an error.
    public static func isShown(_ cores: MachineCores?) -> Bool {
        cores?.canYield == true
    }

    public static let title = Localized.text("Cores")
    public static let toggle = Localized.text("Leave my fast cores free")

    /// What the switch does, said as what is true now.
    public static func detail(_ cores: MachineCores) -> String {
        if cores.isPlayingNow { return Localized.text("Agents run on the efficient cores while you play.") }
        if cores.isAwayNow { return Localized.text("Agents run on every core until you're back.") }
        guard cores.yielding else { return Localized.text("Agents use every core, the fast ones too.") }
        switch lent(cores) {
        case 0: return Localized.text("Agents run on the efficient cores. The fast ones stay free for you.")
        case 1: return Localized.text("Agents run on the efficient cores and 1 fast one. The rest stay free for you.")
        case let count:
            return Localized.text(
                "Agents run on the efficient cores and %@ fast ones. The rest stay free for you.", String(count))
        }
    }

    /// Fast physical cores agents use while the person is here.
    public static func lent(_ cores: MachineCores) -> Int {
        cores.yielding && !cores.isAwayNow && !cores.isPlayingNow ? min(cores.lend ?? 0, cores.mostLent) : 0
    }

    /// The lending choice shows while the fast cores are left free, on a server that lends.
    public static func showsLend(_ cores: MachineCores) -> Bool {
        cores.yielding && cores.canLend
    }

    public static let lendTitle = Localized.text("Fast cores for agents")

    /// None, then one core at a time up to all but one.
    public static func lendChoices(_ cores: MachineCores) -> [Int] {
        Array(0...cores.mostLent)
    }

    public static func lendLabel(_ count: Int) -> String {
        switch count {
        case 0: return Localized.text("None")
        case 1: return Localized.text("1 core")
        default: return Localized.text("%@ cores", String(count))
        }
    }

    /// What lending means, said with the chosen number.
    public static func lendDetail(_ cores: MachineCores) -> String {
        let chosen = min(cores.lend ?? 0, cores.mostLent)
        guard chosen > 0 else {
            return Localized.text("While you're here, every fast core stays yours. Lend some to finish agent work sooner.")
        }
        return Localized.text(
            "Agents may also use %@ of your %@ fast cores, counted from the last, so the first ones stay yours.",
            String(chosen), String(cores.fastCores ?? cores.fastCoreCount))
    }

    /// The measured fact, or the invitation to measure.
    public static func measurement(_ cores: MachineCores) -> String {
        guard let share = cores.efficientShare else {
            return Localized.text("Measure to see what an efficient core does against a fast one here.")
        }
        return Localized.text("An efficient core here does %@ of a fast core's work.", percent(share))
    }

    public static func percent(_ share: Double) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .percent
        formatter.maximumFractionDigits = 0
        return formatter.string(from: NSNumber(value: share)) ?? "\(Int((share * 100).rounded()))%"
    }

    public static func measure(_ cores: MachineCores) -> String {
        cores.probe == nil ? Localized.text("Measure") : Localized.text("Measure again")
    }

    public static let measuring = Localized.text("Measuring…")

    /// The second switch shows under the first only while the fast cores are left free, since
    /// it lends them back.
    public static func showsAway(_ cores: MachineCores) -> Bool {
        cores.yielding && cores.away != nil
    }

    public static let awayToggle = Localized.text("Use every core while I'm away")
    public static let awayAfterTitle = Localized.text("Away after")

    /// What counts as away, said with the chosen time and the two choices.
    public static func awayDetail(_ cores: MachineCores) -> String {
        let after = afterLabel(cores.away?.after ?? 300)
        switch (cores.away?.countsLock ?? true, cores.away?.countsHolds ?? true) {
        case (true, true):
            return Localized.text(
                "After %@ with no input, or once you lock the screen. A video or game keeping the screen awake counts as you being here.",
                after)
        case (true, false):
            return Localized.text(
                "After %@ with no input, or once you lock the screen. Only your keyboard, mouse and touch count, so a video playing doesn't keep you here.",
                after)
        case (false, true):
            return Localized.text(
                "After %@ with no input. A video or game keeping the screen awake counts as you being here.", after)
        case (false, false):
            return Localized.text("After %@ with no input from your keyboard, mouse or touch, even while a video plays.", after)
        }
    }

    /// The lock and wake-hold choices show while the away switch is on, on a server that takes
    /// them.
    public static func showsAwayChoices(_ cores: MachineCores) -> Bool {
        showsAway(cores) && cores.away?.enabled == true && cores.away?.offersChoices == true
    }

    public static let lockToggle = Localized.text("Locking the screen counts as away")
    public static let holdsToggle = Localized.text("A video or game keeps me here")

    /// The holds switch can only be turned off where the desktop tells input from a screen held
    /// awake.
    public static func holdsAdjustable(_ cores: MachineCores) -> Bool {
        cores.away?.canIgnoreHolds == true || cores.away?.countsHolds == false
    }

    public static let holdsFixed = Localized.text(
        "This desktop can't tell a playing video from you, so a video or game always keeps you here.")

    /// The live line: away now, or a machine with nobody signed in to say so; nil while the
    /// person is here, which needs no words.
    public static func awayStatus(_ cores: MachineCores) -> String? {
        guard let away = cores.away, away.enabled, cores.yielding, !cores.isPlayingNow else { return nil }
        if away.isAway {
            guard let since = away.since else { return Localized.text("You're away.") }
            return Localized.text("Away since %@.", since.formatted(date: .omitted, time: .shortened))
        }
        if !away.available {
            return Localized.text("Nobody is signed in to this machine's desktop, so nothing can tell when you leave.")
        }
        return nil
    }

    /// Game mode stands on its own under the cores, whatever the first switch says, on a server
    /// that has it.
    public static func showsGame(_ cores: MachineCores) -> Bool {
        cores.game != nil
    }

    public static let gameToggle = Localized.text("Free my fast cores while I play")

    public static let gameDetail = Localized.text(
        "While a game you started from Steam runs, agents keep to the efficient cores, whatever the switches above say, and go back when it ends.")

    /// The live line while a game runs; nil otherwise, which needs no words.
    public static func gameStatus(_ cores: MachineCores) -> String? {
        guard cores.isPlayingNow, let game = cores.game else { return nil }
        let time = game.since.map { $0.formatted(date: .omitted, time: .shortened) }
        switch (game.title, time) {
        case let (title?, time?): return Localized.text("Playing %@ since %@.", title, time)
        case let (title?, nil): return Localized.text("Playing %@.", title)
        case let (nil, time?): return Localized.text("A game has been running since %@.", time)
        case (nil, nil): return Localized.text("A game is running.")
        }
    }

    /// An open card asks again every few seconds while anything can change under it on its own:
    /// the person stepping away, or a game starting or ending.
    public static func follows(_ cores: MachineCores) -> Bool {
        (cores.yielding && cores.away?.enabled == true) || cores.game?.enabled == true
    }

    /// A card that has never been measured measures once by itself when it first shows, so its
    /// bars stand for the machine rather than an even line; never while a game runs, since the
    /// measurement holds each core for a moment, and never on a server too old to say whether one
    /// does.
    public static func measuresOnFirstLook(_ cores: MachineCores) -> Bool {
        cores.probe == nil && cores.game != nil && !cores.isPlayingNow
    }

    /// The offered times as the picker shows them: minutes under an hour, then hours, then
    /// hours and minutes.
    public static func afterLabel(_ seconds: Int) -> String {
        if seconds < 3600 { return Localized.text("%@ min", String(max(1, seconds / 60))) }
        let minutes = seconds % 3600 / 60
        return minutes == 0
            ? Localized.text("%@ h", String(seconds / 3600))
            : Localized.text("%@ h %@ min", String(seconds / 3600), String(minutes))
    }

    /// The times this server offers.
    public static func afterChoices(_ cores: MachineCores) -> [Int] {
        cores.away?.offeredTimes ?? MachineCores.Away.earlierChoices
    }

    /// How often an open card asks again while the second switch is on, so leaving and coming
    /// back show up without a pull.
    public static let awayRefresh: Duration = .seconds(5)
    public static let failed = Localized.text("The machine didn't answer. Try again.")

    /// The label under each kind's bars: how many physical cores, and whose they are while the
    /// fast ones are left free.
    public static func groupLabel(efficient: Bool, _ cores: MachineCores) -> String {
        let count = efficient ? cores.efficientCoreCount : cores.fastCoreCount
        let one = count == 1
        if cores.isPlayingNow {
            switch (efficient, one) {
            case (false, true): return Localized.text("1 fast core · yours while you play")
            case (false, false): return Localized.text("%@ fast cores · yours while you play", String(count))
            case (true, true): return Localized.text("1 efficient core · agents")
            case (true, false): return Localized.text("%@ efficient cores · agents", String(count))
            }
        }
        if cores.isAwayNow && !efficient {
            return one
                ? Localized.text("1 fast core · lent to agents")
                : Localized.text("%@ fast cores · lent to agents", String(count))
        }
        let lent = lent(cores)
        if !efficient, lent > 0 {
            return Localized.text("%@ fast cores · %@ yours, %@ shared", String(count), String(count - lent), String(lent))
        }
        switch (efficient, cores.yielding) {
        case (false, true):
            return one ? Localized.text("1 fast core · yours") : Localized.text("%@ fast cores · yours", String(count))
        case (true, true):
            return one
                ? Localized.text("1 efficient core · agents") : Localized.text("%@ efficient cores · agents", String(count))
        case (false, false):
            return one ? Localized.text("1 fast core") : Localized.text("%@ fast cores", String(count))
        case (true, false):
            return one ? Localized.text("1 efficient core") : Localized.text("%@ efficient cores", String(count))
        }
    }

    public struct Bar: Sendable, Hashable, Identifiable {
        public var id: Int
        /// 0…1, the core's measured speed against the fastest; a low even height before a measurement.
        public var height: Double
        public var measured: Bool
        public var isEfficient: Bool
        /// Agents may run on it, so it wears the accent; the person's cores are drawn quiet.
        public var isAgents: Bool
        /// The first thread of a physical core, which a client sets a little apart.
        public var startsCore: Bool
        /// The first efficient core, which a client sets clearly apart from the fast ones.
        public var startsKind: Bool
    }

    /// How tall a bar stands before anything was measured: even, low, so nothing pretends.
    public static let unmeasuredHeight = 0.22

    public static func bars(_ cores: MachineCores) -> [Bar] {
        let agents = Set(cores.agents)
        let ordered = cores.fast.sorted { ($0.core, $0.id) < ($1.core, $1.id) }
            + cores.efficient.sorted { ($0.core, $0.id) < ($1.core, $1.id) }
        var bars: [Bar] = []
        for (index, cpu) in ordered.enumerated() {
            let previous = index > 0 ? ordered[index - 1] : nil
            let score = cores.score(of: cpu.id)
            bars.append(
                Bar(
                    id: cpu.id, height: score.map { max(0.06, min(1, $0)) } ?? unmeasuredHeight,
                    measured: score != nil, isEfficient: cpu.isEfficient,
                    isAgents: agents.isEmpty || agents.contains(cpu.id),
                    startsCore: previous.map { $0.core != cpu.core } ?? true,
                    startsKind: previous.map { $0.isEfficient != cpu.isEfficient } ?? false))
        }
        return bars
    }

    /// The server times one core after another, so while it works a client sweeps a light across
    /// the bars at that pace: the picture shows what the machine is doing, not a spinner.
    public static let scanStep: Duration = .milliseconds(75)

    /// When a measurement lands, each bar grows to its height a moment after the one before.
    public static let growStagger: Duration = .milliseconds(18)
    public static let growDuration: Duration = .milliseconds(420)

    /// A screen reader's sentence for the whole picture.
    public static func accessibility(_ cores: MachineCores) -> String {
        var parts = [
            groupLabel(efficient: false, cores), groupLabel(efficient: true, cores), detail(cores),
        ]
        if let status = gameStatus(cores) { parts.append(status) }
        if let status = awayStatus(cores) { parts.append(status) }
        if cores.efficientShare != nil { parts.append(measurement(cores)) }
        return parts.joined(separator: ". ")
    }
}

/// `TAILSCODE_CORES_FIXTURE=1` gives the demo machine a hybrid processor (eight fast threads on
/// four cores, eight efficient cores), so the cores section can be looked at with no such machine.
public enum MachineCoresFixture {
    public static let environmentKey = "TAILSCODE_CORES_FIXTURE"

    public static var isEnabled: Bool {
        ProcessInfo.processInfo.environment[environmentKey] != nil
    }

    /// `TAILSCODE_CORES_FIXTURE=away` shows the machine while its person is away,
    /// `TAILSCODE_CORES_FIXTURE=lend` while it lends agents its last fast core with the away
    /// switch on, `TAILSCODE_CORES_FIXTURE=game` while a game runs with the first switch off.
    public static var cores: MachineCores {
        let fast = (0..<8).map { MachineCores.CPU(id: $0, kind: "fast", core: $0 - $0 % 2) }
        let efficient = (8..<16).map { MachineCores.CPU(id: $0, kind: "efficient", core: $0) }
        let mode = ProcessInfo.processInfo.environment[environmentKey]
        let away = mode == "away"
        let lend = mode == "lend" ? 1 : 0
        let playing = mode == "game"
        return MachineCores(
            platform: "linux", cpus: fast + efficient, canYield: true, yielding: !playing,
            agents: away ? Array(0..<16) : Array((8 - lend * 2)..<16),
            away: MachineCores.Away(
                available: true, enabled: away || lend > 0, after: 300, isAway: away,
                since: away ? Date().addingTimeInterval(-1260) : nil, onLock: true, holds: true,
                canIgnoreHolds: true),
            lend: lend, fastCores: 4,
            game: MachineCores.Game(
                enabled: true, playing: playing, title: playing ? "Outer Wilds" : nil,
                since: playing ? Date().addingTimeInterval(-2700) : nil))
    }
}
