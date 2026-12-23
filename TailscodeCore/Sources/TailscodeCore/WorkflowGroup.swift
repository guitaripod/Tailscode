import CodingAgentKit
import Foundation

/// The workflows of one turn that are over, as the one line a transcript spends on them.
///
/// A long turn hands work to workflows again and again: one that translated an app's texts six
/// times over left six finished cards stacked under its Megatron, each with a time of day over it,
/// and nothing else on the screen. A finished run is a record, so the records of one turn rest
/// together, and each is its own card again once the line is opened. A run still out keeps its own
/// card, because it is news.
public struct WorkflowGroup: Sendable, Hashable, Identifiable {
    /// Named after the turn's first workflow, finished or not, so runs that end in another order
    /// than they began change what the line says and never which line it is.
    public let id: String
    /// The Workflow calls it holds, in the order they were made.
    public let callIDs: [String]

    public init(id: String, callIDs: [String]) {
        self.id = id
        self.callIDs = callIDs
    }

    /// The fewest finished runs that fold. One is a card already.
    public static let fewest = 2
}

/// A turn's workflow line as a transcript of rows holds it: the group, and each run's call under
/// the key its own row had, so a card a reader opened is the same card inside the line.
public struct FoldedWorkflows: Sendable, Hashable {
    public struct Member: Sendable, Hashable {
        public let key: String
        public let call: ToolCall

        public init(key: String, call: ToolCall) {
            self.key = key
            self.call = call
        }
    }

    public let group: WorkflowGroup
    public let members: [Member]

    public init(group: WorkflowGroup, members: [Member]) {
        self.group = group
        self.members = members
    }

    /// Whether the line stands open: the reader opened it, or had opened a run it now holds, and a
    /// card being read is never folded out of sight because its run ended.
    public func isOpen(_ isExpanded: (String) -> Bool) -> Bool {
        isExpanded(group.id) || members.contains { isExpanded($0.key) }
    }

    /// What the line says, from the runs a client has folded so far.
    public func reading(_ runs: [String: WorkflowRun]) -> WorkflowGroupReading {
        WorkflowGroupReading(group, runs: members.compactMap { runs[$0.call.id] })
    }
}

/// Which of a turn's workflows fold into its line. The line stands where the first of them stood,
/// which under a Megatron is right below its card and its pictures.
public enum TurnWorkflowGathering {
    /// The line each finished run of a conversation rests in, by its Workflow call. A call that
    /// answers nothing keeps its own card. A turn ends at the person's next words, or where the
    /// harness reported background work back and the agent took a turn on it. `scans` is what the
    /// chat found in these messages last time.
    public static func groups(
        in messages: some Sequence<ChatMessage>, scans: TranscriptScans? = nil
    ) -> [String: WorkflowGroup] {
        let scans = scans ?? TranscriptScans()
        var groups: [String: WorkflowGroup] = [:]
        var first: String?
        var over: [String] = []
        func close() {
            defer {
                first = nil
                over = []
            }
            guard over.count >= WorkflowGroup.fewest, let first else { return }
            let group = WorkflowGroup(id: "workflows:\(first)", callIDs: over)
            for call in over { groups[call] = group }
        }
        for (index, message) in messages.enumerated() {
            let found = scans.workflows.scan(of: message, at: index, Scan.init)
            if found.opensTurn {
                close()
                continue
            }
            for call in found.calls {
                first = first ?? call.id
                if call.isOver { over.append(call.id) }
            }
        }
        close()
        return groups
    }

    /// The runs a message launched, and whether the message begins a turn.
    struct Scan {
        let opensTurn: Bool
        var calls: [(id: String, isOver: Bool)] = []

        init(_ message: ChatMessage) {
            opensTurn = message.role == .user || message.opensHarnessTurn
            guard !opensTurn else { return }
            for part in message.parts {
                guard case .tool(let call) = part.kind, call.cachedKind == .workflow else { continue }
                calls.append((call.id, WorkflowRunAssembly.isOver(call)))
            }
        }
    }

    /// `rows` with every turn's finished runs in one line, for a client that folds rows it has
    /// already made. The messages are read only when there are two runs to fold.
    /// - Parameter member: the run a row is the card of, or nil for any other row.
    public static func gathered<Row>(
        _ rows: [Row], messages: some Sequence<ChatMessage>, member: (Row) -> FoldedWorkflows.Member?,
        line: (FoldedWorkflows) -> Row
    ) -> [Row] {
        var members: [String: FoldedWorkflows.Member] = [:]
        for row in rows {
            if let member = member(row) { members[member.call.id] = member }
        }
        guard members.count >= WorkflowGroup.fewest else { return rows }
        let groups = groups(in: messages)
        guard !groups.isEmpty else { return rows }
        var placed = Set<String>()
        return rows.compactMap { row in
            guard let call = member(row)?.call.id, let group = groups[call] else { return row }
            guard placed.insert(group.id).inserted else { return nil }
            return line(
                FoldedWorkflows(group: group, members: group.callIDs.compactMap { members[$0] }))
        }
    }
}

/// What a turn's workflow line says, once for the three clients.
public struct WorkflowGroupReading: Sendable, Equatable {
    /// "6 workflows".
    public let title: String
    /// "44 agents · 1h02m", with what did not finish after it: "44 agents · 1h02m · 1 stopped".
    public let detail: String
    /// The runs by name, for the line under the title where a client has room and for a screen
    /// reader: "translate-strings, dutch-catalog and 4 more".
    public let names: String
    public let icon: ActivityIcon

    /// - Parameter runs: the group's runs, in order. A run the client has not read yet is left out
    ///   and the title still counts it.
    public init(_ group: WorkflowGroup, runs: [WorkflowRun]) {
        title = Localized.text("%lld workflows", group.callIDs.count)
        var parts: [String] = []
        let agents = runs.reduce(0) { $0 + $1.agents.count }
        if agents > 0 { parts.append(agents == 1 ? Localized.text("1 agent") : Localized.text("%lld agents", agents)) }
        let time = Self.time(of: runs)
        if time > 0 { parts.append(WorkflowRun.duration(time)) }
        var stopped = 0
        var failed = 0
        for run in runs {
            switch run.state {
            case .stopped: stopped += 1
            case .failed: failed += 1
            case .launching, .running, .finished: break
            }
        }
        if stopped > 0 { parts.append(Localized.text("%lld stopped", stopped)) }
        if failed > 0 { parts.append(Localized.text("%lld failed", failed)) }
        detail = parts.joined(separator: " \u{00B7} ")
        names = Self.names(of: runs)
        icon = Self.icon(runs: runs.count, stopped: stopped, failed: failed)
    }

    /// The mark is the ending most of the line shares: one run that broke among six is a word on the
    /// line and never its colour.
    private static func icon(runs: Int, stopped: Int, failed: Int) -> ActivityIcon {
        guard runs > 0, stopped + failed == runs else { return .finished }
        return failed == runs ? .failed : .stopped
    }

    /// How long workflows were running: two that ran side by side count the time once.
    static func time(of runs: [WorkflowRun]) -> TimeInterval {
        let spans = runs.compactMap { run -> (from: Date, to: Date)? in
            guard let from = run.startedAt, let to = run.finishedAt, to > from else { return nil }
            return (from, to)
        }.sorted { $0.from < $1.from }
        var total: TimeInterval = 0
        var end = Date.distantPast
        for span in spans {
            total += max(0, span.to.timeIntervalSince(max(span.from, end)))
            end = max(end, span.to)
        }
        return total
    }

    private static func names(of runs: [WorkflowRun]) -> String {
        var seen = Set<String>()
        let names = runs.map(\.name).filter { seen.insert($0).inserted }
        guard names.count > 3 else { return names.joined(separator: ", ") }
        return Localized.text(
            "%@ and %lld more", names.prefix(2).joined(separator: ", "), names.count - 2)
    }

    /// What a screen reader hears.
    public var spoken: String {
        [title, detail, names].filter { !$0.isEmpty }.joined(separator: ", ")
    }
}
