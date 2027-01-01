import CodingAgentKit
import Foundation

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

    /// Whether a call starts peer runs or asks another chat, so a card sits under it. Asked of every
    /// call in a transcript, so an answer is read no further than its opening.
    public static func starts(_ call: ToolCall) -> Bool { startsRuns(tool(call.name)) || !begun(by: call).isEmpty }

    /// The runs a call says it started, a line each and first of all: `astra#1 started on arch (work).`
    /// A log or a transcript that quotes such a line does not open with it.
    static func begun(by call: ToolCall) -> [String] {
        guard let output = call.output, output.utf8.prefix(80).contains(UInt8(ascii: "#")) else { return [] }
        var runs: [String] = []
        for line in String(output.prefix(1_200)).split(separator: "\n") {
            guard let run = begun(in: line) else { break }
            runs.append(run)
        }
        return runs
    }

    private static func begun(in line: Substring) -> String? {
        guard let space = line.firstIndex(of: " ") else { return nil }
        let run = line[..<space]
        let says = line[space...]
        guard let mark = run.lastIndex(of: "#"), mark != run.startIndex, mark != run.index(before: run.endIndex),
            run[run.index(after: mark)...].allSatisfy(\.isNumber),
            run[..<mark].allSatisfy({ $0.isLetter || $0.isNumber || $0 == "-" || $0 == "." || $0 == "_" })
        else { return nil }
        let started = says.hasPrefix(" started on ") && says.hasSuffix(").")
        guard started || says.hasPrefix(" could not start: ") || says.hasPrefix(" waits for ") else { return nil }
        return String(run)
    }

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
}
