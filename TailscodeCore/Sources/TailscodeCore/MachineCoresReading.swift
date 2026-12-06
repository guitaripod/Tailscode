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
        if cores.isAwayNow { return Localized.text("Agents run on every core until you're back.") }
        return cores.yielding
            ? Localized.text("Agents run on the efficient cores. The fast ones stay free for you.")
            : Localized.text("Agents use every core, the fast ones too.")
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

    /// What counts as away, said with the chosen time.
    public static func awayDetail(_ cores: MachineCores) -> String {
        Localized.text(
            "After %@ with no input, or once you lock the screen. A video or game keeping the screen awake counts as you being here.",
            afterLabel(cores.away?.after ?? 300))
    }

    /// The live line: away now, or a machine with nobody signed in to say so; nil while the
    /// person is here, which needs no words.
    public static func awayStatus(_ cores: MachineCores) -> String? {
        guard let away = cores.away, away.enabled, cores.yielding else { return nil }
        if away.isAway {
            guard let since = away.since else { return Localized.text("You're away.") }
            return Localized.text("Away since %@.", since.formatted(date: .omitted, time: .shortened))
        }
        if !away.available {
            return Localized.text("Nobody is signed in to this machine's desktop, so nothing can tell when you leave.")
        }
        return nil
    }

    /// The offered times as the picker shows them: minutes under an hour, then hours.
    public static func afterLabel(_ seconds: Int) -> String {
        seconds < 3600
            ? Localized.text("%@ min", String(max(1, seconds / 60)))
            : Localized.text("%@ h", String(seconds / 3600))
    }

    public static var afterChoices: [Int] { MachineCores.Away.choices }

    /// How often an open card asks again while the second switch is on, so leaving and coming
    /// back show up without a pull.
    public static let awayRefresh: Duration = .seconds(5)
    public static let failed = Localized.text("The machine didn't answer. Try again.")

    /// The label under each kind's bars: how many physical cores, and whose they are while the
    /// fast ones are left free.
    public static func groupLabel(efficient: Bool, _ cores: MachineCores) -> String {
        let count = efficient ? cores.efficientCoreCount : cores.fastCoreCount
        let one = count == 1
        if cores.isAwayNow && !efficient {
            return one
                ? Localized.text("1 fast core · lent to agents")
                : Localized.text("%@ fast cores · lent to agents", String(count))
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

    /// `TAILSCODE_CORES_FIXTURE=away` shows the machine while its person is away.
    public static var cores: MachineCores {
        let fast = (0..<8).map { MachineCores.CPU(id: $0, kind: "fast", core: $0 - $0 % 2) }
        let efficient = (8..<16).map { MachineCores.CPU(id: $0, kind: "efficient", core: $0) }
        let away = ProcessInfo.processInfo.environment[environmentKey] == "away"
        return MachineCores(
            platform: "linux", cpus: fast + efficient, canYield: true, yielding: true,
            agents: away ? Array(0..<16) : Array(8..<16),
            away: MachineCores.Away(
                available: true, enabled: away, after: 300, isAway: away,
                since: away ? Date().addingTimeInterval(-1260) : nil))
    }
}
