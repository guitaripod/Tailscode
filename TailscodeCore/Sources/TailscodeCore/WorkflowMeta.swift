import CodingAgentKit
import Foundation

/// One `phase()` group a workflow script declares in its `meta`, in the order the script lists it.
public struct WorkflowPhase: Sendable, Hashable, Identifiable {
    public let index: Int
    public let title: String
    public let detail: String?
    public let model: String?

    public var id: Int { index }

    public init(index: Int, title: String, detail: String? = nil, model: String? = nil) {
        self.index = index
        self.title = title
        self.detail = detail
        self.model = model
    }
}

/// The `export const meta = {…}` header every workflow script opens with. The block is a JavaScript
/// literal rather than JSON — unquoted keys, single quotes, trailing commas — so it is read with a
/// scanner that takes what it recognises and leaves the rest, never a parser that fails whole.
public struct WorkflowMeta: Sendable, Hashable {
    public let name: String?
    public let summary: String?
    public let phases: [WorkflowPhase]

    public init(name: String?, summary: String? = nil, phases: [WorkflowPhase] = []) {
        self.name = name
        self.summary = summary
        self.phases = phases
    }

    /// The name a script gives itself in its `meta`, read from the head of the script only: a
    /// step's line asks this of every workflow call while a turn streams, and the script below the
    /// header can run to thousands of lines. A script that names nothing is a workflow without a
    /// name, never its own source text.
    public static func scriptName(_ script: String) -> String? {
        guard let name = parse(script: String(script.prefix(scriptHead)))?.name else { return nil }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private static let scriptHead = 4_000

    /// What a Workflow call is named: by the call itself, by its script's `meta`, or by the file a
    /// saved script is run from. Nil when it says none of them.
    public static func name(of call: ToolCall) -> String? {
        for value in [
            field(call, "name"), field(call, "script").flatMap(scriptName),
            field(call, "scriptPath").flatMap(ToolCallSummary.savedScriptName),
        ] {
            if let value { return value }
        }
        return nil
    }

    /// The run that first launched the script saved at `path`, from the file's name.
    static func runID(ofScriptAt path: String) -> String? {
        guard let file = path.split(separator: "/").last,
            let mark = file.range(of: "-wf_", options: .backwards)
        else { return nil }
        let id = file[file.index(after: mark.lowerBound)...].prefix { $0 != "." }
        return id.isEmpty ? nil : String(id)
    }

    /// What a run was handed to work on, when its arguments name it in a word or two.
    static func subject(of call: ToolCall) -> String? {
        guard case .object(let fields)? = call.input, var args = fields["args"] else { return nil }
        if case .string(let written) = args {
            guard let data = written.data(using: .utf8),
                let read = try? JSONDecoder().decode(JSONValue.self, from: data)
            else { return short(written) }
            args = read
        }
        guard case .object(let named) = args else { return nil }
        for key in ["app", "slug", "name", "title", "target", "project", "topic", "subject"] {
            if case .string(let value)? = named[key], let short = short(value) { return short }
        }
        return nil
    }

    private static func short(_ value: String) -> String? {
        let text = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, text.count <= 32, !text.contains("\n"), !text.contains("/") else { return nil }
        return text
    }

    private static func field(_ call: ToolCall, _ key: String) -> String? {
        guard let value = call.input?[key]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines),
            !value.isEmpty
        else { return nil }
        return value
    }

    public static func parse(script: String) -> WorkflowMeta? {
        guard let body = metaBody(in: script) else { return nil }
        return WorkflowMeta(
            name: value(of: "name", in: body),
            summary: value(of: "description", in: body),
            phases: phases(in: body))
    }

    /// The braces of the `meta` object literal, matched by depth so a brace inside one of its
    /// strings or a nested phase entry does not end the block early.
    private static func metaBody(in script: String) -> Substring? {
        guard let marker = script.range(of: "meta"),
            let open = script[marker.upperBound...].firstIndex(of: "{")
        else { return nil }
        var depth = 0
        var quote: Character?
        var escaped = false
        var index = open
        while index < script.endIndex {
            let character = script[index]
            if escaped {
                escaped = false
            } else if character == "\\" {
                escaped = true
            } else if let open = quote {
                if character == open { quote = nil }
            } else if character == "'" || character == "\"" || character == "`" {
                quote = character
            } else if character == "{" {
                depth += 1
            } else if character == "}" {
                depth -= 1
                if depth == 0 { return script[script.index(after: open)..<index] }
            }
            index = script.index(after: index)
        }
        return nil
    }

    /// A `key: 'value'` pair at any depth of the block, honouring both quote styles and backslash
    /// escapes. Multi-line template strings keep their newlines; the caller decides how to show one.
    private static func value(of key: String, in body: Substring) -> String? {
        var search = body.startIndex
        while let found = body.range(of: key, range: search..<body.endIndex) {
            search = found.upperBound
            var index = found.upperBound
            while index < body.endIndex, body[index] == " " { index = body.index(after: index) }
            guard index < body.endIndex, body[index] == ":" else { continue }
            index = body.index(after: index)
            while index < body.endIndex, body[index] == " " || body[index] == "\n" {
                index = body.index(after: index)
            }
            guard index < body.endIndex else { return nil }
            let opener = body[index]
            guard opener == "'" || opener == "\"" || opener == "`" else { continue }
            var text = ""
            var escaped = false
            index = body.index(after: index)
            while index < body.endIndex {
                let character = body[index]
                if escaped {
                    text.append(character == "n" ? "\n" : character)
                    escaped = false
                } else if character == "\\" {
                    escaped = true
                } else if character == opener {
                    return text
                } else {
                    text.append(character)
                }
                index = body.index(after: index)
            }
            return text
        }
        return nil
    }

    private static func phases(in body: Substring) -> [WorkflowPhase] {
        guard let list = arrayBody(of: "phases", in: body) else { return [] }
        return objectBodies(in: list).enumerated().compactMap { index, entry in
            guard let title = value(of: "title", in: entry) else { return nil }
            return WorkflowPhase(
                index: index, title: title, detail: value(of: "detail", in: entry),
                model: value(of: "model", in: entry))
        }
    }

    private static func arrayBody(of key: String, in body: Substring) -> Substring? {
        guard let found = body.range(of: "\(key):") ?? body.range(of: "\(key) :"),
            let open = body[found.upperBound...].firstIndex(of: "[")
        else { return nil }
        var depth = 0
        var index = open
        while index < body.endIndex {
            if body[index] == "[" { depth += 1 }
            if body[index] == "]" {
                depth -= 1
                if depth == 0 { return body[body.index(after: open)..<index] }
            }
            index = body.index(after: index)
        }
        return nil
    }

    private static func objectBodies(in list: Substring) -> [Substring] {
        var bodies: [Substring] = []
        var depth = 0
        var start: Substring.Index?
        var index = list.startIndex
        while index < list.endIndex {
            if list[index] == "{" {
                if depth == 0 { start = list.index(after: index) }
                depth += 1
            } else if list[index] == "}" {
                depth -= 1
                if depth == 0, let open = start { bodies.append(list[open..<index]) }
            }
            index = list.index(after: index)
        }
        return bodies
    }
}

/// What the Workflow tool answers with the moment it hands the run to the background: the ids that
/// name the run everywhere else, so a card can bind the agents and the completion to the call.
public struct WorkflowLaunch: Sendable, Hashable {
    public let runID: String?
    public let taskID: String?
    public let transcriptDirectory: String?
    /// The script's own description, which the answer repeats, so a run launched from a saved
    /// script still says what it is for.
    public let summary: String?

    public init(
        runID: String? = nil, taskID: String? = nil, transcriptDirectory: String? = nil,
        summary: String? = nil
    ) {
        self.runID = runID
        self.taskID = taskID
        self.transcriptDirectory = transcriptDirectory
        self.summary = summary
    }

    public var isEmpty: Bool { runID == nil && taskID == nil }

    public static func parse(output: String) -> WorkflowLaunch {
        WorkflowLaunch(
            runID: field("Run ID:", in: output),
            taskID: field("Task ID:", in: output),
            transcriptDirectory: field("Transcript dir:", in: output),
            summary: field("Summary:", in: output))
    }

    private static func field(_ label: String, in output: String) -> String? {
        guard let range = output.range(of: label) else { return nil }
        let rest = output[range.upperBound...]
        let line = rest.prefix { $0 != "\n" }.trimmingCharacters(in: .whitespaces)
        return line.isEmpty ? nil : line
    }
}
