import Foundation

/// What a workflow run's result reads as where a person sees it.
///
/// A workflow's answer is whatever its script returns, and a script that returns an object — the
/// usual case for one that fans out and reports per part — hands the card a JSON document with its
/// line breaks escaped inside string values. Drawn as it arrives that is a screen of braces and
/// `\n`, which is not an answer anybody can read. This turns it into the prose it was written as:
/// a JSON string is its text, and an object's string values are its paragraphs, decoded. Anything
/// that is not JSON is left exactly as it came, because a result that is already words is already
/// right.
public enum WorkflowAnswer {
    /// What a card can carry of an answer before it stops being a card.
    public static let cardLimit = 600

    /// The result as it should be read, cut to what a card can carry. Nil when there is nothing
    /// to say.
    public static func text(_ result: String?, limit: Int = cardLimit) -> String? {
        guard let parsed = paragraphs(from: result) else { return nil }
        guard parsed.count > limit else { return parsed }
        let head = String(parsed.prefix(limit))
        return head.trimmingCharacters(in: .whitespacesAndNewlines) + "…"
    }

    /// The whole result as it should be read, with no card's cut, for the reader behind a card.
    public static func full(_ result: String?) -> String? {
        paragraphs(from: result)
    }

    /// The result as paragraphs: an object's string values in the order their keys sort, an array's
    /// string members in order, a JSON string as itself, and anything else as it arrived.
    ///
    /// A finished script's output carries the engine's own line after its answer (`workflow
    /// discovery-core: 1 agents, 0 failed, 1460.9s`), which is not part of what the script said.
    /// Left in, it made every answer fail the JSON read and come back as a document of braces; the
    /// line is dropped first, and a result that was only that line has nothing to say.
    private static func paragraphs(from result: String?) -> String? {
        let raw = withoutEngineLine(result?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "")
        guard !raw.isEmpty else { return nil }
        guard let data = raw.data(using: .utf8),
            let value = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
        else { return raw }
        if let text = value as? String { return trimmed(text) }
        if let object = value as? [String: Any] {
            let said = object.keys.sorted().compactMap { key -> String? in
                guard let text = object[key] as? String else { return nil }
                return trimmed(text)
            }
            if !said.isEmpty { return said.joined(separator: "\n\n") }
            return pretty(value)
        }
        if let array = value as? [Any] {
            let said = array.compactMap { $0 as? String }.map(trimmed)
            if said.count == array.count, !said.isEmpty { return said.joined(separator: "\n\n") }
            return pretty(value)
        }
        return raw
    }

    private static func trimmed(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// The engine's account of a run, which it writes under whatever the script answered:
    /// `workflow <name>: <n> agents, <n> failed, <seconds>s`. Matched on the last line only, so a
    /// script that happens to talk about a workflow keeps its words.
    private static func withoutEngineLine(_ text: String) -> String {
        var lines = text.components(separatedBy: .newlines)
        while let last = lines.last, trimmed(last).isEmpty { lines.removeLast() }
        guard let last = lines.last, isEngineLine(last) else { return trimmed(lines.joined(separator: "\n")) }
        lines.removeLast()
        return trimmed(lines.joined(separator: "\n"))
    }

    private static func isEngineLine(_ line: String) -> Bool {
        let pattern = #"^\s*workflow\s+\S.*:\s+\d+\s+agents?,\s+\d+\s+failed,\s+[0-9.]+s\s*$"#
        guard let expression = try? NSRegularExpression(pattern: pattern) else { return false }
        let range = NSRange(line.startIndex..<line.endIndex, in: line)
        return expression.firstMatch(in: line, range: range) != nil
    }

    /// A result with no prose in it is still shown, with the line breaks a reader can follow rather
    /// than the escapes a decoder wrote.
    private static func pretty(_ value: Any) -> String? {
        guard JSONSerialization.isValidJSONObject(value),
            let data = try? JSONSerialization.data(
                withJSONObject: value, options: [.prettyPrinted]),
            let text = String(data: data, encoding: .utf8)
        else { return nil }
        return text
    }
}
