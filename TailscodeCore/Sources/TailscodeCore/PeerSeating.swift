import CodingAgentKit
import Foundation

/// Where each peer run's card sits in the lead's transcript (docs/model-swarm.md §7.1): at the
/// `peer_start` call that began it. The bridge cannot name that call, because an MCP tool is never
/// told its call's id, so the transcript is read for it: a finished call names its runs in its
/// answer (`astra#1 started on arch (work).`), and a run no answer names yet belongs to the newest
/// call still going that begins its kind. A question to another chat sits at its `chat_ask` call the
/// same way (docs/chat-links.md). An agent that reaches its tools through one of its own (Oh My Pi writes
/// to `xd://mcp__tailscode_peer_start`) sends the call under that tool's name, so a call is known by what
/// it answered as well.
///
/// A run no call here names stands at the end of the turn it began in, so nothing a person says later
/// has it under it. One that began before this page of the transcript is on the page that holds it.
public struct PeerSeating: Sendable, Hashable {
    /// The runs each `peer_start` call began, in the order the call started them.
    public var byCall: [String: [PeerRun]]
    /// Runs no call here names, by the person's message that came after the turn they began in, each
    /// drawn over that message.
    public var beforePrompt: [String: [PeerRun]]
    /// The ones that belong after the last message: begun in the turn that is the newest, or waiting
    /// for the person.
    public var unseated: [PeerRun]

    public init(byCall: [String: [PeerRun]] = [:], beforePrompt: [String: [PeerRun]] = [:], unseated: [PeerRun] = []) {
        self.byCall = byCall
        self.beforePrompt = beforePrompt
        self.unseated = unseated
    }

    public static let empty = PeerSeating()

    /// The key of the row the runs of `beforePrompt` stand in, and the id of its stand-in call.
    public static func key(before prompt: String) -> String { placedKey + prompt }

    /// The runs a stand-in call's row draws.
    public func placed(at key: String) -> [PeerRun] {
        guard key.hasPrefix(Self.placedKey) else { return [] }
        return beforePrompt[String(key.dropFirst(Self.placedKey.count))] ?? []
    }

    /// `rows` with a row for each run that stands over a person's message, wherever that message is
    /// among them, and over the rule or the heading that opens its turn. Rows it put there before are
    /// taken out first, so the same rows can come again.
    public func placing<Row>(in rows: [Row], key: (Row) -> String, make: (String) -> Row) -> [Row] {
        let bare = rows.contains { key($0).hasPrefix(Self.placedKey) } ? rows.filter { !key($0).hasPrefix(Self.placedKey) } : rows
        guard !beforePrompt.isEmpty else { return bare }
        var left = Set(beforePrompt.keys)
        var placed: [Row] = []
        placed.reserveCapacity(bare.count + left.count)
        for row in bare {
            if !left.isEmpty {
                let own = key(row)
                if let message = left.first(where: { own.hasPrefix($0 + ":") || own.hasSuffix(":" + $0) }) {
                    left.remove(message)
                    placed.append(make(Self.key(before: message)))
                }
            }
            placed.append(row)
        }
        return placed
    }

    private static let placedKey = "peers:before:"
}

extension PeerSeat {
    /// The runs that draw a card. A guest's words are the chat's own messages, so it has one only
    /// while it cannot go on without the person or its machine.
    public static func carded(_ runs: [PeerRun]) -> [PeerRun] {
        runs.filter { $0.speaks != true || $0.state == .waitsForPerson || $0.state == .waitingForMachine }
    }

    /// The guests that wait for the person, by run, which raise their hand over their words
    /// (``ChatVoiceTracker``).
    public static func waiting(_ runs: [PeerRun]) -> Set<String> {
        Set(runs.filter { $0.speaks == true && $0.state == .waitsForPerson }.map(\.run))
    }

    /// Each run seated at its call, from the calls in transcript order, and a run no call names in the
    /// turn of `messages` it began in.
    public static func seat(_ runs: [PeerRun], calls: [ToolCall], in messages: [ChatMessage] = []) -> PeerSeating {
        guard !runs.isEmpty else { return .empty }
        let starts = calls.filter(starts)
        let begun = Dictionary(
            starts.flatMap { call in self.begun(by: call).map { ($0, call) } }, uniquingKeysWith: { first, _ in first })
        var seating = PeerSeating.empty
        var waiting: [PeerRun] = []
        for run in runs {
            if let call = begun[run.run] ?? starts.last(where: { names($0, run.run) }) {
                seating.byCall[call.id, default: []].append(run)
            } else {
                waiting.append(run)
            }
        }
        let going = starts.filter { $0.output?.isEmpty ?? true }
        for run in waiting {
            if let call = going.last(where: { takes($0, run) }) {
                seating.byCall[call.id, default: []].append(run)
            } else {
                place(run, among: messages, in: &seating)
            }
        }
        for (call, seated) in seating.byCall {
            seating.byCall[call] = seated.sorted { ($0.startedAt, $0.run) < ($1.startedAt, $1.run) }
        }
        return seating
    }

    /// Puts a run no call names where it began. One that waits for the person stays at the end, where
    /// the person is, and so does a guest, which is only carded while something keeps it.
    private static func place(_ run: PeerRun, among messages: [ChatMessage], in seating: inout PeerSeating) {
        guard run.speaks != true, !PeerReading.floats(run), let first = messages.first else {
            return seating.unseated.append(run)
        }
        guard run.startedAt >= first.createdAt else {
            if !run.state.isSettled { seating.unseated.append(run) }
            return
        }
        if let next = messages.first(where: { $0.createdAt > run.startedAt && isPrompt($0) }) {
            seating.beforePrompt[next.id, default: []].append(run)
        } else {
            seating.unseated.append(run)
        }
    }

    /// Whether a message is one of the person's that a transcript draws, so a row can stand over it.
    private static func isPrompt(_ message: ChatMessage) -> Bool {
        guard message.role == .user, !message.handsFloorOver else { return false }
        return message.parts.contains { part in
            switch part.kind {
            case .text(let words): return words.contains { !$0.isWhitespace }
            case .file: return true
            default: return false
            }
        }
    }

    /// Whether a call still going may be the one that began a run: a question belongs to the ask
    /// that names its chat, and a model's run to a start.
    private static func takes(_ call: ToolCall, _ run: PeerRun) -> Bool {
        guard let chat = run.chat else { return tool(call.name) == "peer_start" }
        guard tool(call.name) == "chat_ask" else { return false }
        guard let named = self.chat(of: call)?.lowercased() else { return true }
        return [run.handle, chat.title, chat.sessionID].contains { $0.lowercased() == named }
    }

    /// Whether a call's answer names a run as a whole word: `astra#1` and never `astra#10`.
    private static func names(_ call: ToolCall, _ run: String) -> Bool {
        guard let output = call.output, !output.isEmpty else { return false }
        var cursor = output.startIndex
        while let found = output.range(of: run, range: cursor..<output.endIndex) {
            let before = found.lowerBound == output.startIndex ? nil : output[output.index(before: found.lowerBound)]
            let after = found.upperBound == output.endIndex ? nil : output[found.upperBound]
            let open = before.map { !$0.isLetter && !$0.isNumber && $0 != "-" && $0 != "#" } ?? true
            let shut = after.map { !$0.isNumber } ?? true
            if open && shut { return true }
            cursor = found.upperBound
        }
        return false
    }
}
