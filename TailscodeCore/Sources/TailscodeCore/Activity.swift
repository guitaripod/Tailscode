import CodingAgentKit
import Foundation

/// The tempo everything that is not idle moves at, in one place so three clients breathe together.
///
/// A period and a floor are design, not implementation: a running turn swells slowly and never
/// goes dark, because a badge that reaches zero reads as a dropped frame rather than a heartbeat.
/// The numbers are shared so the same state moves at the same speed on a phone, a GTK desk and a
/// Mac — a list of live rows that pulse at three different rates reads as three different states.
public enum ActivityTuning {
    public static let breathPeriod: TimeInterval = 1.9
    public static let breathFloor: Double = 0.34
    public static let heartbeatPeriod: TimeInterval = 1.6
    public static let heartbeatFloor: Double = 0.42
    public static let sweepPeriod: TimeInterval = 1.05
    /// A swell or a turn measured in seconds needs no more than this many frames of it a second.
    /// Every client steps its clock at this rate; a skipped frame skips nothing, because the
    /// arithmetic reads absolute time.
    public static let frameRate: Double = 30
    /// One frame of the tempo, in seconds. Kept here rather than divided out in three clients,
    /// because a client that computes its own is a client that can disagree about the rate.
    public static var frameInterval: TimeInterval { 1 / frameRate }
    /// How early a display tick may be and still count as this tempo's next frame.
    ///
    /// A client that gates its panel's own tick can only ever draw on a multiple of the refresh
    /// interval, and 1/30 s falls exactly on a 60 Hz and a 120 Hz boundary — where a clock
    /// quantised to microseconds measures two ticks as 33333 µs against a budget of 33333.33 and
    /// refuses the frame it was owed, so the mark falls to every third tick and runs at 20. The
    /// slack is a fraction of a frame: wide enough that a boundary tick counts, far too narrow to
    /// let the tick below it through.
    public static let frameSlack: TimeInterval = 0.0005
    /// How much a breathing badge grows at the top of its swell. Small on purpose: scale is the
    /// second voice of the same fact, and a badge that visibly jumps steals the eye from the row.
    public static let lift: Double = 0.08

    /// Whether a display tick is the frame this tempo owes, given when the last one was drawn.
    ///
    /// Only a client that has to gate a full-rate frame clock by hand needs this; one that can ask
    /// its compositor for a rate (`CAFrameRateRange`) is already being handed the right ticks. Both
    /// roads answer to ``frameRate``, and this one answers to ``frameSlack`` as well, so a panel
    /// whose tick lands on the boundary draws thirty frames a second rather than twenty.
    ///
    /// The tempo is a grid rather than an interval: a tick draws when it is the first to land in a
    /// new slot of `1 / rate` seconds of absolute time. Every mark on screen asks about the same
    /// slots, so they all draw on the same display tick — five breathing badges and a reveal at
    /// thirty frames a second are thirty frames a second, where an interval measured from each
    /// mark's own last frame let them settle onto alternate ticks of a 60 Hz panel and paint the
    /// window sixty times. ``frameSlack`` keeps a tick quantised just short of a slot's start in
    /// that slot.
    public static func wantsFrame(
        at time: TimeInterval, lastDrawn: TimeInterval, rate: Double = frameRate
    ) -> Bool {
        guard rate > 0, time.isFinite else { return false }
        guard lastDrawn.isFinite else { return true }
        return frameSlot(at: time, rate: rate) != frameSlot(at: lastDrawn, rate: rate)
    }

    /// Which slot of the tempo's grid a moment falls in.
    public static func frameSlot(at time: TimeInterval, rate: Double = frameRate) -> Int64 {
        Int64((time * rate + frameSlack * rate).rounded(.down))
    }
}

/// A repeating swell, evaluated from a clock rather than stepped from a frame count, so a badge
/// that misses frames stays in time instead of falling behind.
///
/// `beats` is how many times the swell peaks inside one period: one is breathing, two is a
/// heartbeat. Everything comes back inside `floor...1`, so a caller can hand it straight to an
/// opacity without clamping.
public struct ActivityPulse: Sendable, Equatable {
    public let period: TimeInterval
    public let floor: Double
    public let beats: Int

    public init(period: TimeInterval, floor: Double, beats: Int = 1) {
        self.period = max(0.05, period)
        self.floor = min(max(0, floor), 1)
        self.beats = max(1, beats)
    }

    public func phase(at time: TimeInterval) -> Double {
        let turns = time / period
        return turns - turns.rounded(.down)
    }

    public func intensity(at time: TimeInterval) -> Double {
        let p = phase(at: time)
        let swell = beats == 1 ? Self.breath(p) : Self.beat(p, count: beats)
        return floor + (1 - floor) * swell
    }

    /// One slow raised cosine: brightest at the top of the period, dimmest halfway through, and
    /// smooth across the seam — a swell that stepped at the wrap would tick.
    private static func breath(_ phase: Double) -> Double {
        0.5 + 0.5 * cos(2 * Double.pi * phase)
    }

    /// Two quick beats and then a rest, which is what attention sounds like. Each beat is a
    /// cosine bump that reaches zero at its own edges, so the gap between them is real silence
    /// rather than a shallower swell.
    private static func beat(_ phase: Double, count: Int) -> Double {
        let width = 0.09
        let spacing = 0.17
        var peak = 0.0
        for index in 0..<count {
            let centre = 0.08 + Double(index) * spacing
            let distance = abs(phase - centre) / width
            guard distance < 1 else { continue }
            peak = max(peak, 0.5 + 0.5 * cos(Double.pi * distance))
        }
        return peak
    }
}

/// How a state moves. The motion is part of the meaning: work breathes, a question that is waiting
/// on you knocks twice, something being turned over sweeps, something waiting its time runs its sand,
/// and anything settled — failed, offline,
/// idle — holds perfectly still, because stillness is how a reader tells "stopped" from "slow".
public enum ActivityMotion: Sendable, Equatable {
    case still
    case breath(ActivityPulse)
    case heartbeat(ActivityPulse)
    case sweep(period: TimeInterval)
    /// Sand running out and the glass turning over (``Hourglass``): something that waits its time
    /// and goes on without anybody.
    case hourglass(period: TimeInterval)

    public static let working = ActivityMotion.breath(
        ActivityPulse(period: ActivityTuning.breathPeriod, floor: ActivityTuning.breathFloor))
    public static let attention = ActivityMotion.heartbeat(
        ActivityPulse(
            period: ActivityTuning.heartbeatPeriod, floor: ActivityTuning.heartbeatFloor, beats: 2))
    public static let turning = ActivityMotion.sweep(period: ActivityTuning.sweepPeriod)
    public static let waiting = ActivityMotion.hourglass(period: Hourglass.period)

    public var isAnimated: Bool { self != .still }

    /// What the badge's ink is worth at this instant, in `0...1`. A sweep keeps full opacity — it
    /// says what it has to say by turning — and stillness is always fully lit.
    public func intensity(at time: TimeInterval) -> Double {
        switch self {
        case .still, .sweep, .hourglass: return 1
        case .breath(let pulse), .heartbeat(let pulse): return pulse.intensity(at: time)
        }
    }

    /// The swell expressed as size rather than light, for clients that can afford to scale a
    /// layer. Anchored at 1 so a still badge is exactly its own size and nothing reflows.
    public func scale(at time: TimeInterval) -> Double {
        guard case .breath(let pulse) = self else { return 1 }
        let swell = (pulse.intensity(at: time) - pulse.floor) / max(0.0001, 1 - pulse.floor)
        return 1 + ActivityTuning.lift * swell
    }

    /// Radians, for a client that can rotate. A sweep turns all the time and an hourglass at the end
    /// of each round; everything else would spin a meaning it does not have.
    public func rotation(at time: TimeInterval) -> Double {
        if case .hourglass(let period) = self { return Hourglass.pose(at: time, period: period).rotation }
        guard case .sweep(let period) = self else { return 0 }
        let turns = time / max(0.05, period)
        return 2 * Double.pi * (turns - turns.rounded(.down))
    }

    /// The frame a text client draws this instant. A cycle of glyphs is how a terminal-shaped
    /// widget sweeps; every cycle in this file is one advance wide, so the label never re-measures.
    public func frame(at time: TimeInterval, of cycle: [String]) -> String? {
        guard !cycle.isEmpty, case .sweep(let period) = self else { return nil }
        let turns = time / max(0.05, period)
        let phase = turns - turns.rounded(.down)
        return cycle[min(cycle.count - 1, Int(phase * Double(cycle.count)))]
    }

    /// Motion is an amplifier of a fact, never the fact itself, so switching it off must lose
    /// nothing: the glyph, the word and the colour all still say what is happening.
    public func honoring(reduceMotion: Bool) -> ActivityMotion {
        reduceMotion ? .still : self
    }
}

/// The four things a non-idle state can mean, which is fewer than the states themselves: work in
/// flight, something waiting on the person, something that broke, and something merely noted.
/// Every client resolves these to its own palette slot, and no client invents a fifth.
public enum ActivityTone: String, Sendable, CaseIterable {
    case live
    case attention
    case danger
    case quiet

    /// The class the glyph column wears on the GTK client.
    public var glyphCSS: String {
        switch self {
        case .live: return "glyph-running"
        case .attention: return "glyph-needs"
        case .danger: return "glyph-error"
        case .quiet: return "glyph-pending"
        }
    }

    /// The class the status band wears on the GTK client.
    public var bandCSS: String {
        switch self {
        case .live: return "seg-live"
        case .attention: return "seg-warn"
        case .danger: return "seg-error"
        case .quiet: return "seg-dim"
        }
    }
}

/// One state's whole visual identity: the symbol an Apple client draws, the glyph a text client
/// draws, the frames it sweeps through if it sweeps, the class it wears, its meaning and its
/// motion. Authored once here so a running turn looks like a running turn on every desk.
public struct ActivityIcon: Sendable, Equatable {
    public let symbol: String
    public let glyph: String
    public let cycle: [String]
    public let tone: ActivityTone
    public let motion: ActivityMotion
    public let glyphCSS: String
    public let bandCSS: String

    public init(
        symbol: String, glyph: String, cycle: [String] = [], tone: ActivityTone,
        motion: ActivityMotion, glyphCSS: String? = nil, bandCSS: String? = nil
    ) {
        self.symbol = symbol
        self.glyph = glyph
        self.cycle = cycle
        self.tone = tone
        self.motion = motion
        self.glyphCSS = glyphCSS ?? tone.glyphCSS
        self.bandCSS = bandCSS ?? tone.bandCSS
    }

    /// The glyph to draw at this instant: a sweeping icon hands back its current frame, everything
    /// else its one still glyph.
    public func glyph(at time: TimeInterval, reduceMotion: Bool = false) -> String {
        guard !reduceMotion else { return glyph }
        return motion.frame(at: time, of: cycle) ?? glyph
    }

    /// Where a sweep is drawn rather than cycled: the ring a client paints for `.turning`.
    public static let sweepCycle = ["◐", "◓", "◑", "◒"]

    /// The mark a row wears while the work it names is still open — a tool call out on the
    /// machine, an agent still out on its errand. It turns rather than breathes: a row in a
    /// transcript is a record of something, and a record that pulsed would compete with the answer
    /// being written above it.
    public static let openWork = ActivityIcon(
        symbol: "circle.dotted", glyph: "◐", cycle: sweepCycle, tone: .live, motion: .turning)

    /// The mark of nothing happening. A row doing nothing still holds its column, so idle has a
    /// face here rather than each list inventing its own dot.
    public static let idle = ActivityIcon(symbol: "circle", glyph: "·", tone: .quiet, motion: .still)

    /// A workflow agent that has finished its errand. Still, green, the same face a done tool wears.
    public static let finished = ActivityIcon(
        symbol: "checkmark.circle.fill", glyph: "✓", tone: .live, motion: .still)

    /// Work that broke. Still, because a fault is a record and a record does not move.
    public static let failed = ActivityIcon(
        symbol: "xmark.circle.fill", glyph: StatusMark.failed, tone: .danger, motion: .still)

    /// Work that was ended rather than finished — a timeout, a teardown, someone pressing stop.
    /// Quiet rather than red: nothing broke, and a mark that shouts claims a fault nobody proved.
    public static let stopped = ActivityIcon(
        symbol: "stop.circle", glyph: "■", tone: .quiet, motion: .still)

    /// The mark one workflow agent wears, read against the run it belongs to rather than against
    /// its own record alone: turning while it is out, a tick when it is done, idle before it
    /// starts, and settled the moment the run around it is over.
    ///
    /// An agent's record goes on claiming it is active for as long as its sidecar's window lasts,
    /// which outlives the run by up to half an hour. Nothing corrects it afterwards, because the
    /// per-second restate that would re-ask is itself gated on the run being live — so an ended
    /// card would sweep a row of agents under a header that says the work stopped, forever. The
    /// run outranks the agent: work cannot still be in flight inside a run that is over. An agent
    /// that never reported finishing wears the ended mark, which is neither a tick it did not earn
    /// nor a fault nobody pinned on it.
    public static func workflowAgent(_ agent: WorkflowAgent, in run: WorkflowRun) -> ActivityIcon {
        if agent.isCompleted { return .finished }
        guard run.isLive else { return .stopped }
        return agent.isActive ? .openWork : .idle
    }

    /// The mark a whole run wears, so the card's own header cannot disagree with the agent rows
    /// under it. A run is the one piece of work whose launching call answers in milliseconds while
    /// the work itself takes minutes, so nothing about the tool row can be read as its progress:
    /// only the state settles it, and every settled state here holds perfectly still.
    public static func workflowRun(_ run: WorkflowRun) -> ActivityIcon {
        switch run.state {
        case .launching, .running: return .openWork
        case .finished: return .finished
        case .stopped: return .stopped
        case .failed: return .failed
        }
    }
}

/// The one-column marks written into prose — a goal met, an agent finished, a thing still being
/// worked at. Authored beside the icons so a ✓ inside a sentence is the ✓ the inbox row wears.
public enum StatusMark {
    public static let done = "✓"
    public static let failed = "✗"
    public static let pursued = "⦿"
    public static let idle = "·"
    public static let open = "◐"
    /// One column for "this is a branch", so a band segment reads as a repository rather than as
    /// another number. Text clients have no symbol set to fall back on.
    public static let branch = "⑂"
    /// A clock face for a moment ahead — when a window will run out.
    public static let clock = "◷"
    /// The glass whose sand runs, for work that waits for memory.
    public static let hourglass = "⧗"
    /// A snowflake for a prompt cache that has lapsed.
    public static let cold = "❅"
    /// A section sign for the chapters a conversation has been through.
    public static let chapters = "§"
    /// Two corners drawn in, for a compaction the conversation went through, where the text clients
    /// have no symbol for the seam.
    public static let compaction = "⇲"
}

extension ToolStatus {
    /// What the row's mark is doing. Only a running call has an activity: a finished one is a
    /// record, and a record that keeps moving reads as work that never ended.
    public var activityIcon: ActivityIcon? {
        self == .running ? .openWork : nil
    }

    /// The same mark, held by the turn. A call the transcript still records as running inside a
    /// turn that has ended — stopped mid-tool, a result that never came back — is a stale record,
    /// not work, and a record that keeps moving reads as work that never ended.
    public func activityIcon(turnOpen: Bool) -> ActivityIcon? {
        turnOpen ? activityIcon : nil
    }
}

/// What a session that is not idle is doing, named once so no client has to guess from a boolean.
///
/// The list is deliberately longer than "busy": the difference between a turn that is thinking, a
/// turn whose tool is out on the machine, and a turn that stopped to ask you something is the
/// difference between waiting, watching and being needed — and a UI that renders all three as one
/// spinner has thrown away the only thing the reader wanted to know.
public enum ActivityKind: Sendable, Equatable {
    /// A turn is open and this device cannot see inside it — the answer a listing gives about
    /// another machine's conversation, and the only honest one until a stream is watching it.
    case working
    case thinking
    case writing
    case usingTool(name: String, kind: ToolCallSummary.Kind)
    case delegating(active: Int)
    /// No turn is open, and the machine is still working for this conversation: a command the
    /// model started and stepped back from, an agent it backgrounded. The prompt is free, and the
    /// agent speaks again on its own when the work ends — so it breathes like work, because it is,
    /// and never reads as a conversation that finished.
    case inBackground(tasks: Int)
    /// Work between turns the machine has found stuck: a shell past the budget the model gave it
    /// that has spent no CPU time and written nothing for a whole window. Still in flight — the
    /// process is resident and the row stays with the live ones — but it is not going to speak
    /// again on its own, so it wears attention rather than life and holds still rather than
    /// breathing. The server ends such shells itself unless told not to; a person can end one from
    /// any client.
    case stalled(tasks: Int)
    /// The machine ended this conversation's work to free memory. Nothing runs, and the turn is not
    /// over: with `picksUp` the server goes on with it by itself, so the sand runs; without it the
    /// server has tried and given up, and the glass stands still and asks for the person.
    case pending(picksUp: Bool)
    /// The turn is open and waiting on its provider between attempts: the last request was refused
    /// or failed and the server will ask again on its own. Nothing is being written and nobody here
    /// has to do anything, so it turns over like a reconnect rather than breathing like work.
    case retrying(attempt: Int)
    case compacting
    case needsApproval
    case needsAnswer
    case queued(Int)
    case connecting
    case reconnecting
    case failed
    case offline

    /// One of each, for anything that has to prove it has an answer for every state — a client's
    /// stylesheet, a test, a screenshot of the whole vocabulary. Carries sample numbers where a
    /// state has one, because a count of zero is not a state anybody sees.
    public static let everyState: [ActivityKind] = [
        .working, .thinking, .writing, .usingTool(name: "Bash", kind: .shell),
        .delegating(active: 3), .inBackground(tasks: 1), .stalled(tasks: 1),
        .pending(picksUp: true), .pending(picksUp: false), .retrying(attempt: 2), .compacting,
        .needsApproval, .needsAnswer, .queued(2), .connecting, .reconnecting, .failed, .offline,
    ]

    public var icon: ActivityIcon {
        switch self {
        case .working:
            return ActivityIcon(symbol: "circle.fill", glyph: "●", tone: .live, motion: .working)
        case .thinking:
            return ActivityIcon(symbol: "brain", glyph: "●", tone: .live, motion: .working)
        case .writing:
            return ActivityIcon(
                symbol: "text.alignleft", glyph: "▮", tone: .live, motion: .working)
        case .usingTool(_, let kind):
            return ActivityIcon(
                symbol: Self.symbol(forTool: kind), glyph: Self.glyph(forTool: kind), tone: .live,
                motion: .working)
        case .delegating:
            return ActivityIcon(symbol: "person.2", glyph: "▸", tone: .live, motion: .working)
        case .inBackground:
            return ActivityIcon(symbol: "timer", glyph: "◔", tone: .live, motion: .working)
        case .stalled:
            return ActivityIcon(
                symbol: "exclamationmark.circle", glyph: "◔", tone: .attention, motion: .still)
        case .pending(let picksUp):
            return ActivityIcon(
                symbol: Hourglass.symbol, glyph: StatusMark.hourglass, tone: picksUp ? .live : .attention,
                motion: picksUp ? .waiting : .still)
        case .retrying:
            return ActivityIcon(
                symbol: "arrow.triangle.2.circlepath", glyph: "◐", cycle: ActivityIcon.sweepCycle,
                tone: .attention, motion: .turning)
        case .compacting:
            return ActivityIcon(
                symbol: "rectangle.compress.vertical", glyph: "◐", cycle: ActivityIcon.sweepCycle,
                tone: .attention, motion: .turning)
        case .needsApproval:
            return ActivityIcon(
                symbol: "hand.raised", glyph: "⏸", tone: .attention, motion: .attention)
        case .needsAnswer:
            return ActivityIcon(
                symbol: "questionmark.bubble", glyph: "?", tone: .attention, motion: .attention)
        case .queued:
            return ActivityIcon(symbol: "clock", glyph: "⋯", tone: .quiet, motion: .still)
        case .connecting:
            return ActivityIcon(
                symbol: "antenna.radiowaves.left.and.right", glyph: "◐",
                cycle: ActivityIcon.sweepCycle, tone: .quiet, motion: .turning)
        case .reconnecting:
            return ActivityIcon(
                symbol: "arrow.clockwise", glyph: "◐", cycle: ActivityIcon.sweepCycle,
                tone: .attention, motion: .turning)
        case .failed:
            return ActivityIcon(
                symbol: "exclamationmark.triangle", glyph: "✗", tone: .danger, motion: .still)
        case .offline:
            return ActivityIcon(
                symbol: "wifi.slash", glyph: "⚠", tone: .quiet, motion: .still,
                bandCSS: "seg-offline")
        }
    }

    /// The shortest true thing to write next to the icon. A tool says its own name, because
    /// "Bash" tells the reader more in four characters than "Working" does in seven.
    public var title: String {
        switch self {
        case .working: return Localized.text("Live")
        case .thinking: return Localized.text("Thinking")
        case .writing: return Localized.text("Writing")
        case .usingTool(let name, _): return name
        case .delegating(let active): return Localized.text("%@ agents", "\(active)")
        case .inBackground(let tasks):
            return tasks == 1
                ? Localized.text("Background task")
                : Localized.text("%@ background tasks", "\(tasks)")
        case .stalled(let tasks):
            return tasks == 1
                ? Localized.text("Stuck background task")
                : Localized.text("%@ stuck background tasks", "\(tasks)")
        case .pending: return Localized.text("Pending")
        case .retrying: return Localized.text("Retrying")
        case .compacting: return Localized.text("Compacting")
        case .needsApproval: return Localized.text("Needs you")
        case .needsAnswer: return Localized.text("Needs an answer")
        case .queued(let count): return Localized.text("%@ queued", "\(count)")
        case .connecting: return Localized.text("Connecting")
        case .reconnecting: return Localized.text("Reconnecting")
        case .failed: return Localized.text("Failed")
        case .offline: return Localized.text("Offline")
        }
    }

    /// How a status band writes it. The band is a row of instruments rather than a sentence, so it
    /// speaks in lower case — except a tool, which keeps the name the machine actually ran. A
    /// fan-out says only "agents", because the band's own agents counter is the next fact along and
    /// two counts of the same number read as two different numbers at a glance.
    public var bandWord: String {
        switch self {
        case .working: return Localized.text("live")
        case .thinking: return Localized.text("thinking")
        case .writing: return Localized.text("writing")
        case .usingTool(let name, _): return PeerReading.tool(named: name) ?? name
        case .delegating: return Localized.text("agents")
        case .inBackground(let tasks): return Localized.text("%@ in background", "\(tasks)")
        case .stalled(let tasks): return Localized.text("%@ stuck", "\(tasks)")
        case .pending: return Localized.text("pending")
        case .retrying(let attempt): return Localized.text("retry %@", "\(attempt)")
        case .compacting: return Localized.text("compacting")
        case .needsApproval: return Localized.text("needs you")
        case .needsAnswer: return Localized.text("answer")
        case .queued(let count): return Localized.text("%@ queued", "\(count)")
        case .connecting: return Localized.text("connecting")
        case .reconnecting: return Localized.text("reconnecting")
        case .failed: return Localized.text("failed")
        case .offline: return Localized.text("offline")
        }
    }

    /// The sentence a screen reader says. Motion and colour are both invisible to it, so this
    /// carries the whole state in words — including who the turn is waiting on.
    public var spoken: String {
        switch self {
        case .working: return Localized.text("A turn is running")
        case .thinking: return Localized.text("Thinking")
        case .writing: return Localized.text("Writing the answer")
        case .usingTool(let name, _): return PeerReading.tool(named: name) ?? Localized.text("Running %@", name)
        case .delegating(let active): return Localized.text("%@ agents working", "\(active)")
        case .inBackground(let tasks):
            return tasks == 1
                ? Localized.text(
                    "A background task is running on the machine; the agent continues when it finishes")
                : Localized.text(
                    "%@ background tasks are running on the machine; the agent continues when they finish",
                    "\(tasks)")
        case .stalled(let tasks):
            return tasks == 1
                ? Localized.text(
                    "A background task is stuck on the machine: nothing has moved for a long time. Stop it, or wait")
                : Localized.text(
                    "%@ background tasks are stuck on the machine: nothing has moved for a long time. Stop them, or wait",
                    "\(tasks)")
        case .pending(let picksUp):
            return picksUp
                ? Localized.text("Paused to free memory. It goes on by itself once there is room")
                : Localized.text("Stopped to free memory. It does not go on by itself any more")
        case .retrying(let attempt):
            return Localized.text(
                "Waiting on the provider: attempt %@ failed and the server is trying again",
                "\(attempt)")
        case .compacting: return Localized.text("Compacting the conversation")
        case .needsApproval: return Localized.text("Waiting for your approval")
        case .needsAnswer: return Localized.text("Waiting for your answer")
        case .queued(let count): return Localized.text("%@ messages queued", "\(count)")
        case .connecting: return Localized.text("Connecting")
        case .reconnecting: return Localized.text("Reconnecting")
        case .failed: return Localized.text("The last turn failed")
        case .offline: return Localized.text("The server is not answering")
        }
    }

    /// Whether work is actually open on the other machine — a turn, or the background work a
    /// process carries between turns. A failure and an unreachable server are states worth drawing,
    /// but nothing is running in either.
    public var isInFlight: Bool {
        switch self {
        case .working, .thinking, .writing, .usingTool, .delegating, .inBackground, .stalled,
            .retrying, .compacting, .needsApproval, .needsAnswer:
            return true
        case .pending, .queued, .connecting, .reconnecting, .failed, .offline:
            return false
        }
    }

    /// Whether the turn has stopped and is waiting on the person at this device — the one state
    /// the app exists to surface quickly.
    public var wantsYou: Bool {
        self == .needsApproval || self == .needsAnswer
    }

    /// What the agent reached out and touched, as a symbol. Apple clients draw it; the tone is
    /// deliberately not per-kind, because under a theme everything a tool does is one meaning.
    public static func symbol(forTool kind: ToolCallSummary.Kind) -> String {
        switch kind {
        case .shell: return "terminal"
        case .fileEdit, .fileWrite: return "pencil.line"
        case .fileRead: return "doc.text"
        case .fileSearch: return "magnifyingglass"
        case .webSearch, .webFetch: return "globe"
        case .taskTracking: return "checklist"
        case .subagent, .workflow: return "person.2"
        case .skill: return "wand.and.stars"
        case .question: return "questionmark.bubble"
        case .other: return "wrench.and.screwdriver"
        }
    }

    /// The slot a tool's colour comes from, named here so the meaning is decided once: everything
    /// the agent reached out and touched is `info`, a standing capability is `accent`, a question
    /// is `attention`, and a tool nobody classified stays muted rather than borrowing a meaning.
    public enum ToolTintSlot: Sendable, Equatable {
        case info
        case accent
        case attention
        case muted
    }

    public static func tintSlot(forTool kind: ToolCallSummary.Kind) -> ToolTintSlot {
        switch kind {
        case .shell, .fileEdit, .fileWrite, .fileRead, .fileSearch, .webSearch, .webFetch,
            .subagent, .workflow:
            return .info
        case .taskTracking, .skill: return .accent
        case .question: return .attention
        case .other: return .muted
        }
    }

    /// Every kind of tool the vocabulary draws, for whatever has to prove it has an answer for each:
    /// the band's glyph slot measures the mark of every one. A kind added to the Kit belongs here as
    /// well as in the switches below, which the compiler already insists on.
    public static let toolKinds: [ToolCallSummary.Kind] = [
        .shell, .fileRead, .fileEdit, .fileWrite, .fileSearch, .webSearch, .webFetch,
        .taskTracking, .subagent, .workflow, .skill, .question, .other,
    ]

    /// The same reading for a client that draws text: one column wide, so a band that swaps tools
    /// mid-turn never shifts the words beside it.
    public static func glyph(forTool kind: ToolCallSummary.Kind) -> String {
        switch kind {
        case .shell: return "❯"
        case .fileEdit, .fileWrite: return "✎"
        case .fileRead: return "▤"
        case .fileSearch: return "⌕"
        case .webSearch, .webFetch: return "⊕"
        case .taskTracking: return "☑"
        case .subagent, .workflow: return "▸"
        case .skill: return "✦"
        case .question: return "?"
        case .other: return "⚒"
        }
    }

    /// What the turn is doing right now, read from the conversation itself rather than from a
    /// boolean the caller kept. Order is the order a reader cares about: a turn that stopped to
    /// ask is the headline, then the tool that is out on the machine, then whether the answer has
    /// started arriving. Nil when nothing is running — a settled conversation has no activity, and
    /// saying "idle" in a badge is worse than saying nothing.
    public static func inFlight(in state: ConversationState) -> ActivityKind? {
        inFlight(in: state, running: runningCall(in: state))
    }

    /// The same reading for a caller that has already walked back through the turn and holds the
    /// tool it found, so the walk is made once and only for a turn that is running.
    static func inFlight(
        in state: ConversationState, running call: @autoclosure () -> ToolCall?
    ) -> ActivityKind? {
        if state.compaction?.isRunning == true { return .compacting }
        if !state.pendingPermissions.isEmpty { return .needsApproval }
        if !state.pendingQuestions.isEmpty { return .needsAnswer }
        guard state.status == .running else { return nil }
        if let retry = state.retry { return .retrying(attempt: retry.attempt) }
        if let call = call() {
            return .usingTool(name: call.name, kind: call.cachedKind)
        }
        if let last = state.messages.last, last.role == .assistant, last.completedAt == nil,
            case .text(let text)? = last.parts.last?.kind, !text.isEmpty
        {
            return .writing
        }
        return .thinking
    }

    /// The tool that is open at this moment, searched back only as far as the last thing the
    /// person said — a call still marked running from three turns ago is a stale record, not work.
    private static func runningCall(in state: ConversationState) -> ToolCall? {
        TurnScan.read(state.messages, wantsStart: false).runningCall
    }
}
