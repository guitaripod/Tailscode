import Foundation

/// What an agent is at, as one line under a chat's name.
///
/// An agent usually says what it left running in a few words of its own. When it says nothing the
/// server passes on the command itself, which may be a script of twenty lines, and a line break in a
/// row's caption makes that row as tall as the script and pushes every other chat off the list.
extension AgentPlain {
    /// Longer than any description an agent writes, and more than a row has room for.
    private static let captionLimit = 120
    private static let lineLimit = 240

    /// `raw` as a caption: words that already are one stay as they are, and a script is said in plain
    /// words, or by the first of its lines that does something when the rules do not know all of it.
    static func caption(_ raw: String) -> String {
        let isScript = raw.utf8.contains(0x0A) && raw.trimmingCharacters(in: .whitespacesAndNewlines).contains("\n")
        guard isScript || (raw.utf8.count > captionLimit && looksLikeShell(raw)) else { return oneLine(raw) }
        let said = command(raw, tense: .running)
        let vague = [Localized.text("Running a command"), Localized.text("Running a script")]
        let isUnderstood = said.rewritable == nil && !vague.contains(where: said.text.contains)
        return isUnderstood ? oneLine(said.text) : leadingAct(raw)
    }

    /// The text with every run of blank space and control characters as one space, cut where no row
    /// could show more. Text that is one line already comes back untouched.
    static func oneLine(_ text: String) -> String {
        let isASCII = text.utf8.allSatisfy { $0 < 0x80 }
        let isPlain = text.utf8.allSatisfy { $0 >= 0x20 && $0 != 0x7F } && (isASCII || !text.contains(where: \.isNewline))
        guard !isPlain || text.utf8.count > lineLimit else { return text }
        let head = text.prefix(lineLimit * 4)
        let line = head.split { $0.isWhitespace || $0.unicodeScalars.allSatisfy { $0.properties.generalCategory == .control } }
            .joined(separator: " ")
        return line.count > lineLimit ? String(line.prefix(lineLimit - 1)) + "…" : line
    }

    private static func looksLikeShell(_ text: String) -> Bool {
        text.hasPrefix("cd ") || [" && ", " | ", "; ", " > "].contains { text.contains($0) }
    }

    /// The first line that does something, without the walk to a folder in front of it or the document
    /// fed to it, and with an ellipsis for what follows.
    private static func leadingAct(_ script: String) -> String {
        let lines = script.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let acts = lines.lazy.map(withoutWalk).filter { !$0.isEmpty && !isPreamble($0) }
        guard var act = acts.first ?? lines.first else { return command(script, tense: .running).text }
        if let document = act.range(of: "<<") {
            act = String(act[..<document.lowerBound])
            while let last = act.last, last == " " || last == "-" { act.removeLast() }
        }
        let shown = oneLine(act)
        return lines.count > 1 && !shown.hasSuffix("…") ? shown + " …" : shown
    }

    private static func withoutWalk(_ line: String) -> String {
        guard line.hasPrefix("cd ") else { return line }
        for joint in ["&&", ";"] {
            if let range = line.range(of: joint) {
                return line[range.upperBound...].trimmingCharacters(in: .whitespaces)
            }
        }
        return ""
    }

    private static func isPreamble(_ line: String) -> Bool {
        line.hasPrefix("#") || line.hasPrefix("set -") || line.hasPrefix("export ")
            || line.range(of: #"^\w+=\S*$"#, options: .regularExpression) != nil
    }
}
