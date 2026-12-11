import Foundation

/// Agents sometimes write an HTML line break into their markdown, as a line of its own between
/// paragraphs or inside a sentence. None of the three renderers speaks HTML, so the tag showed as
/// the four characters `<br>`. This reads it the way a markdown viewer would: a line that is only
/// breaks is a blank line, a break inside a line ends that line. Fenced code and inline code
/// spans keep their bytes, because there the tag is what the agent is talking about.
public enum MarkdownBreaks {
    public static func resolve(_ text: String) -> String {
        guard text.range(of: "<br", options: .caseInsensitive) != nil else { return text }
        var fenced = false
        var out: [String] = []
        for line in text.components(separatedBy: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") {
                fenced.toggle()
                out.append(line)
                continue
            }
            if fenced {
                out.append(line)
                continue
            }
            out.append(replacingOutsideCode(line))
        }
        return out.joined(separator: "\n")
    }

    /// One line with each break outside a backtick span turned into a newline, and a line left
    /// with nothing but whitespace once its breaks are gone turned into an empty one.
    private static func replacingOutsideCode(_ line: String) -> String {
        var result = ""
        var rest = Substring(line)
        var inCode = false
        while !rest.isEmpty {
            if rest.first == "`" {
                inCode.toggle()
                result.append("`")
                rest = rest.dropFirst()
                continue
            }
            if !inCode, let length = breakLength(at: rest) {
                result.append("\n")
                rest = rest.dropFirst(length)
                continue
            }
            result.append(rest.removeFirst())
        }
        guard result != line else { return line }
        if result.allSatisfy({ $0 == "\n" || $0 == " " || $0 == "\t" }) { return "" }
        return result.split(separator: "\n", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespaces) == "" ? "" : String($0) }
            .joined(separator: "\n")
    }

    /// The length of a `<br>`, `<br/>` or `<br />` tag at the start of `text`, in any case.
    private static func breakLength(at text: Substring) -> Int? {
        guard text.count >= 4, text.first == "<" else { return nil }
        let head = text.prefix(6).lowercased()
        for tag in ["<br>", "<br/>", "<br />"] where head.hasPrefix(tag) {
            return tag.count
        }
        return nil
    }
}
