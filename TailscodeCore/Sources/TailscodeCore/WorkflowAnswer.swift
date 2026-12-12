import CoreFoundation
import Foundation

/// What a workflow run's result reads as where a person sees it.
///
/// A workflow's answer is whatever its script returns, and a script that fans out and reports per
/// part usually returns a JSON document — an object of findings, or one result per agent. Drawn as
/// it arrives that is a screen of braces, quoted keys and escaped newlines: data, but not something
/// a person can read. This turns it into the reading it was written for. A JSON string is its text,
/// a summary the script named is its summary, and any other document is outlined with its keys as
/// labels, its lists as bullets and its prose as paragraphs — no braces and no quotes around the
/// names. Anything that is not JSON is left exactly as it came, because a result that is already
/// words is already right.
public enum WorkflowAnswer {
    /// What a card can carry of an answer before it stops being a card.
    public static let cardLimit = 600

    /// The result as it should be read, cut to what a card can carry. Nil when there is nothing
    /// to say.
    public static func text(_ result: String?, limit: Int = cardLimit) -> String? {
        guard let reading = reading(from: result, summarised: true) else { return nil }
        guard reading.count > limit else { return reading }
        let head = String(reading.prefix(limit))
        return head.trimmingCharacters(in: .whitespacesAndNewlines) + "…"
    }

    /// The whole result as it should be read, with no card's cut and with no summary standing in
    /// for the document it came from, for the reader behind a card.
    public static func full(_ result: String?) -> String? {
        reading(from: result, summarised: false)
    }

    /// The result as it should be read: prose already, a JSON string decoded, a summary the script
    /// wrote, or the document outlined. The engine's own line is dropped first, because it is not
    /// part of what the script said.
    private static func reading(from result: String?, summarised: Bool) -> String? {
        let raw = withoutEngineLine(result?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "")
        guard !raw.isEmpty else { return nil }
        guard let value = json(raw) else { return raw }
        if let text = value as? String { return trimmed(text) }
        if summarised, let summary = summary(in: value, depth: 0) { return summary }
        if let prose = prose(in: value) { return prose }
        let said = trimmed(outline(value))
        return said.isEmpty ? nil : said
    }

    private static func json(_ text: String) -> Any? {
        guard let data = text.data(using: .utf8) else { return nil }
        return try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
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

    private static func trimmed(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - The prose a document was written as

    /// The summary a script named for the person, under the key every workflow convention gives it.
    /// Only an object's own summary is read at the top; a wrapper object is walked so the shape
    /// `{ "product": { …, "markdown": … } }` still leads with the paragraph the script wrote.
    /// Arrays are not walked, because a fan-out's notes are about a part rather than the whole.
    private static func summary(in value: Any, depth: Int) -> String? {
        guard depth < 4, let object = value as? [String: Any] else { return nil }
        for key in ["markdown", "summary"] {
            if let text = object[key] as? String {
                let said = trimmed(text)
                if said.count >= 40, said.contains(where: \.isWhitespace) { return said }
            }
        }
        for key in object.keys.sorted() {
            if let found = summary(in: object[key] as Any, depth: depth + 1) { return found }
        }
        return nil
    }

    /// An object whose every value is a string, or an array of strings, when its shape is a
    /// passage rather than a record. `{ "plan": … , "detail": … }` reads as the two paragraphs it
    /// holds; `{ "app": "tailscode", "verdict": "fixed" }` keeps its labels and is outlined
    /// instead, because sorting those values into prose loses which word said what.
    private static func prose(in value: Any) -> String? {
        if let object = value as? [String: Any] {
            let strings = object.compactMapValues { $0 as? String }
            guard strings.count == object.count, !strings.isEmpty else { return nil }
            let proseKeys: Set<String> = [
                "plan", "detail", "details", "note", "notes", "summary", "answer", "text",
                "message", "body", "description",
            ]
            let named = strings.keys.contains { proseKeys.contains($0.lowercased()) }
            let written = strings.values.contains {
                $0.contains("\n") && $0.count > 80
            }
            guard named || written else { return nil }
            let said = strings.keys.sorted().compactMap { strings[$0].map(trimmed) }
                .filter { !$0.isEmpty }
            return said.isEmpty ? nil : said.joined(separator: "\n\n")
        }
        if let array = value as? [Any] {
            let strings = array.compactMap { $0 as? String }
            guard strings.count == array.count, !strings.isEmpty else { return nil }
            return strings.map(trimmed).filter { !$0.isEmpty }.joined(separator: "\n\n")
        }
        return nil
    }

    // MARK: - The document as an outline

    private static let titleKeys = ["app", "name", "title", "product", "label", "subject", "id"]
    private static let padding = "  "

    private static func outline(_ value: Any) -> String {
        var lines: [String] = []
        draw(value, at: 0, into: &lines, parentTitle: nil, bulleted: false)
        return lines.joined(separator: "\n")
    }

    private static func draw(
        _ value: Any, at depth: Int, into lines: inout [String], parentTitle: String?,
        bulleted: Bool
    ) {
        if let object = value as? [String: Any] {
            drawObject(object, at: depth, into: &lines, parentTitle: parentTitle)
        } else if let array = value as? [Any] {
            drawList(array, at: depth, into: &lines, bulleted: bulleted)
        } else if let text = value as? String {
            append(text, at: depth, into: &lines)
        } else {
            lines.append(indent(depth) + scalar(value))
        }
    }

    private static func drawObject(
        _ object: [String: Any], at depth: Int, into lines: inout [String], parentTitle: String?
    ) {
        guard !object.isEmpty else { return }
        var heading = parentTitle
        var body = depth
        var keys = ordered(Array(object.keys), in: object)
        if let key = titleKey(in: object), let text = object[key] as? String {
            let said = trimmed(text)
            keys.removeAll { $0 == key }
            if let parentTitle, said.caseInsensitiveCompare(parentTitle) == .orderedSame {
                heading = parentTitle
            } else {
                lines.append(indent(depth) + said)
                heading = said
                body = depth + 1
            }
        }
        for key in keys {
            guard let value = object[key] else { continue }
            let label = humanised(key)
            if let text = value as? String {
                let said = trimmed(text)
                guard !said.isEmpty else { continue }
                if let heading, said.caseInsensitiveCompare(heading) == .orderedSame { continue }
                if said.contains("\n") {
                    lines.append(indent(body) + label)
                    append(said, at: body + 1, into: &lines)
                } else {
                    lines.append(indent(body) + label + ": " + said)
                }
            } else if let array = value as? [Any] {
                guard !array.isEmpty else { continue }
                lines.append(indent(body) + label)
                drawList(array, at: body + 1, into: &lines, bulleted: true)
            } else if let child = value as? [String: Any] {
                guard !child.isEmpty else { continue }
                lines.append(indent(body) + label)
                drawObject(child, at: body + 1, into: &lines, parentTitle: heading)
            } else {
                lines.append(indent(body) + label + ": " + scalar(value))
            }
        }
    }

    private static func drawList(
        _ array: [Any], at depth: Int, into lines: inout [String], bulleted: Bool
    ) {
        for item in array {
            if let text = item as? String {
                let said = trimmed(text)
                guard !said.isEmpty else { continue }
                appendBullet(said, at: depth, into: &lines)
            } else if let object = item as? [String: Any] {
                if !lines.isEmpty, lines.last?.isEmpty == false { lines.append("") }
                var nested: [String] = []
                drawObject(object, at: depth, into: &nested, parentTitle: nil)
                guard let first = nested.first else { continue }
                if bulleted {
                    lines.append(indent(depth) + "• " + trimmed(first))
                    lines.append(contentsOf: nested.dropFirst())
                } else {
                    lines.append(first)
                    lines.append(contentsOf: nested.dropFirst())
                }
            } else if let array = item as? [Any] {
                drawList(array, at: depth + 1, into: &lines, bulleted: bulleted)
            } else {
                lines.append(indent(depth) + "• " + scalar(item))
            }
        }
    }

    private static func appendBullet(_ text: String, at depth: Int, into lines: inout [String]) {
        var first = true
        for raw in text.components(separatedBy: "\n") {
            let line = trimmed(raw)
            if line.isEmpty { continue }
            if first {
                lines.append(indent(depth) + "• " + line)
                first = false
            } else {
                lines.append(indent(depth + 1) + line)
            }
        }
    }

    private static func append(_ text: String, at depth: Int, into lines: inout [String]) {
        for raw in text.components(separatedBy: "\n") {
            let line = trimmed(raw)
            if line.isEmpty {
                if lines.last?.isEmpty == false { lines.append("") }
            } else {
                lines.append(indent(depth) + line)
            }
        }
    }

    /// The order a record reads in: what it is and how it went first, then its lists, then the
    /// long notes and result logs, then whatever is still nested. Alphabetical alone put a build
    /// log above a verdict, which is the order a machine stores rather than the order a person
    /// reads.
    private static func ordered(_ keys: [String], in object: [String: Any]) -> [String] {
        keys.sorted { left, right in
            let one = rank(object[left])
            let other = rank(object[right])
            guard one == other else { return one < other }
            return left.localizedStandardCompare(right) == .orderedAscending
        }
    }

    private static func rank(_ value: Any?) -> Int {
        if let text = value as? String {
            let said = trimmed(text)
            return said.count > 100 || said.contains("\n") ? 3 : 0
        }
        if value is NSNumber { return 0 }
        if value is [Any] { return 2 }
        if value is [String: Any] { return 4 }
        return 5
    }

    private static func titleKey(in object: [String: Any]) -> String? {
        for key in titleKeys {
            guard let text = object[key] as? String else { continue }
            let said = trimmed(text)
            if !said.isEmpty, said.count <= 140 { return key }
        }
        return nil
    }

    private static func humanised(_ key: String) -> String {
        var words: [String] = []
        var current = ""
        for character in key {
            if character == "_" || character == "-" || character.isWhitespace {
                if !current.isEmpty { words.append(current) }
                current = ""
                continue
            }
            if character.isUppercase, let last = current.last, last.isLowercase || last.isNumber {
                words.append(current)
                current = String(character)
            } else {
                current.append(character)
            }
        }
        if !current.isEmpty { words.append(current) }
        let sentence = words.enumerated().map { index, word -> String in
            if word.count > 1, word.allSatisfy(\.isUppercase) { return word }
            if index == 0 {
                return word.prefix(1).uppercased() + word.dropFirst().lowercased()
            }
            return word.lowercased()
        }.joined(separator: " ")
        return sentence.isEmpty ? key : sentence
    }

    private static func scalar(_ value: Any) -> String {
        guard let number = value as? NSNumber else {
            if value is NSNull { return "none" }
            return String(describing: value)
        }
        if CFGetTypeID(number) == CFBooleanGetTypeID() { return number.boolValue ? "yes" : "no" }
        let double = number.doubleValue
        if double == double.rounded(), abs(double) < 1e15 { return String(Int64(double)) }
        return number.stringValue
    }

    private static func indent(_ depth: Int) -> String {
        String(repeating: padding, count: max(0, depth))
    }
}
