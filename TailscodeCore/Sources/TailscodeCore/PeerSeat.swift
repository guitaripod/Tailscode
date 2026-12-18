import CodingAgentKit
import Foundation

/// Where each peer run's card sits in the lead's transcript (docs/model-swarm.md §7.1): at the
/// `peer_start` call that began it. The bridge cannot name that call, because an MCP tool is never
/// told its call's id, so the transcript is read for it: a finished call names its runs in its
/// answer (`astra#1 started on arch (work).`), and a run no answer names yet belongs to the newest
/// call still going. A run no call here names, while no call is going, began at a call this page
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
    public static let tools: Set<String> = ["peer_start", "peer_wait", "peer_read", "peer_send", "peer_stop", "peer_apply"]

    /// The tool a call names, when it is one of the peer tools.
    public static func tool(_ name: String) -> String? {
        let lowered = name.lowercased()
        return tools.first { lowered == $0 || lowered.hasSuffix("_" + $0) }
    }

    /// Whether a call starts peer runs, so a card sits under it.
    public static func starts(_ call: ToolCall) -> Bool { tool(call.name) == "peer_start" }

    /// Whether a call is one the lead makes about runs already going. These draw inside the run's
    /// card, never as rows of their own, so a lead that waits five times does not bury the cards.
    public static func folds(_ call: ToolCall) -> Bool {
        guard let tool = tool(call.name) else { return false }
        return tool != "peer_start"
    }

    /// The run a call about runs names, from its `run` argument.
    public static func run(of call: ToolCall) -> String? {
        guard folds(call), case .object(let input) = call.input, case .string(let run) = input["run"] else { return nil }
        return run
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
        if let going = starts.last(where: { $0.output?.isEmpty ?? true }) {
            seating.byCall[going.id, default: []].append(contentsOf: waiting)
        } else {
            seating.unseated = waiting
        }
        for (call, seated) in seating.byCall {
            seating.byCall[call] = seated.sorted { ($0.startedAt, $0.run) < ($1.startedAt, $1.run) }
        }
        return seating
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
