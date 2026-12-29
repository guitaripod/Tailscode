import CodingAgentKit
import Foundation

/// Where each peer run's card sits in the lead's transcript (docs/model-swarm.md §7.1): at the
/// `peer_start` call that began it. The bridge cannot name that call, because an MCP tool is never
/// told its call's id, so the transcript is read for it: a finished call names its runs in its
/// answer (`astra#1 started on arch (work).`), and a run no answer names yet belongs to the newest
/// call still going that begins its kind. A question to another chat sits at its `chat_ask` call the
/// same way (docs/chat-links.md). A run no call here names, while no call is going, began at a call this page
/// of the transcript does not hold.
public struct PeerSeating: Sendable, Hashable {
    /// The runs each `peer_start` call began, in the order the call started them.
    public var byCall: [String: [PeerRun]]
    /// Runs whose call this transcript does not hold, drawn after the last message.
    public var unseated: [PeerRun]

    public static let empty = PeerSeating(byCall: [:], unseated: [])
}

public enum PeerSeat {
    /// The peer tools as the lead's harness names them: `mcp__tailscode__peer_start` in Claude
    /// Code, `tailscode_peer_start` in opencode, the bare name elsewhere.
    public static let tools: Set<String> = [
        "peer_start", "peer_wait", "peer_read", "peer_send", "peer_stop", "peer_apply", "chat_ask", "chat_read",
    ]

    /// The tool a call names, when it is one of the peer tools.
    public static func tool(_ name: String) -> String? {
        let lowered = name.lowercased()
        return tools.first { lowered == $0 || lowered.hasSuffix("_" + $0) }
    }

    /// Whether a call starts peer runs or asks another chat, so a card sits under it.
    public static func starts(_ call: ToolCall) -> Bool { startsRuns(tool(call.name)) }

    private static func startsRuns(_ tool: String?) -> Bool { tool == "peer_start" || tool == "chat_ask" }

    /// Whether a call reads one of the person's other chats, which stays a row of its own.
    public static func reads(_ call: ToolCall) -> Bool { tool(call.name) == "chat_read" }

    /// Whether a call asks one of the person's other chats.
    static func asks(_ call: ToolCall) -> Bool { tool(call.name) == "chat_ask" }

    /// The chat a `chat_read` or `chat_ask` call names, as the agent wrote it, without its `@`.
    public static func chat(of call: ToolCall) -> String? {
        guard case .object(let input) = call.input, case .string(let chat) = input["chat"] else { return nil }
        let name = chat.hasPrefix("@") ? String(chat.dropFirst()) : chat
        return name.isEmpty ? nil : name
    }

    /// The chat a `chat_read` or `chat_ask` call names, as a person knows it: by the title its answer
    /// opens with, and until there is one by the handle's own words.
    static func title(of call: ToolCall) -> String? {
        let edges = reads(call) ? (opening: "The chat \"", closing: "\" on ") : (opening: ": \"", closing: "\" ")
        if let output = call.output?.prefix(while: { !$0.isNewline }), let open = output.range(of: edges.opening),
            let close = output.range(of: edges.closing, range: open.upperBound..<output.endIndex)
        {
            return String(output[open.upperBound..<close.lowerBound])
        }
        return chat(of: call).map { $0.contains(" ") ? $0 : $0.replacingOccurrences(of: "-", with: " ") }
    }

    /// Whether a call is one the lead makes about runs already going. These draw inside the run's
    /// card, never as rows of their own, so a lead that waits five times does not bury the cards.
    public static func folds(_ call: ToolCall) -> Bool {
        guard let tool = tool(call.name) else { return false }
        return !startsRuns(tool) && tool != "chat_read"
    }

    /// The run a call about runs names, from its `run` argument.
    public static func run(of call: ToolCall) -> String? {
        guard folds(call), case .object(let input) = call.input, case .string(let run) = input["run"] else { return nil }
        return run
    }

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

    /// Each run seated at its call, from the calls in transcript order.
    public static func seat(_ runs: [PeerRun], calls: [ToolCall]) -> PeerSeating {
        let starts = calls.filter(starts)
        guard !runs.isEmpty else { return .empty }
        guard !starts.isEmpty else { return PeerSeating(byCall: [:], unseated: runs) }
        var seating = PeerSeating.empty
        var waiting: [PeerRun] = []
        for run in runs {
            if let call = starts.last(where: { names($0, run.run) }) {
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
                seating.unseated.append(run)
            }
        }
        for (call, seated) in seating.byCall {
            seating.byCall[call] = seated.sorted { ($0.startedAt, $0.run) < ($1.startedAt, $1.run) }
        }
        return seating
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
