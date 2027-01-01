import Foundation

/// Inline Markdown read down to its words.
public enum DocumentText {
    public static func plain(_ text: String) -> String {
        var out = ""
        var rest = Substring(text)
        var previous: Character?
        func say(_ character: Character) {
            out.append(character)
            previous = character
        }
        while let first = rest.first {
            switch first {
            case "\\":
                rest = rest.dropFirst()
                if let next = rest.first {
                    say(next)
                    rest = rest.dropFirst()
                }
            case "`":
                let ticks = rest.prefix { $0 == "`" }
                let after = rest.dropFirst(ticks.count)
                if let close = after.range(of: String(ticks)) {
                    out += after[..<close.lowerBound]
                    previous = after[..<close.lowerBound].last ?? previous
                    rest = after[close.upperBound...]
                } else {
                    out += ticks
                    rest = after
                }
            case "!" where rest.dropFirst().first == "[":
                rest = rest.dropFirst()
            case "[":
                guard let link = MarkdownLink.leading(rest) else {
                    say(first)
                    rest = rest.dropFirst()
                    continue
                }
                let words = plain(link.label)
                out += words
                previous = words.last ?? previous
                rest = link.rest
            case "*", "~":
                rest = rest.dropFirst(rest.prefix { $0 == first }.count)
            case "_":
                let marks = rest.prefix { $0 == "_" }
                let next = rest.dropFirst(marks.count).first
                let inside = (previous?.isLetter ?? false || previous?.isNumber ?? false)
                    && (next?.isLetter ?? false || next?.isNumber ?? false)
                if inside { out += marks }
                rest = rest.dropFirst(marks.count)
            default:
                say(first)
                rest = rest.dropFirst()
            }
        }
        return out
    }

    /// A heading's address, made the way GitHub makes one.
    public static func anchor(_ heading: String) -> String {
        var out = ""
        for character in heading.lowercased() {
            if character.isLetter || character.isNumber || character == "-" || character == "_" {
                out.append(character)
            } else if character == " " {
                out.append("-")
            }
        }
        return out
    }
}

/// `[label](target)` and `![label](target)` read by hand, for the brackets a label may hold itself.
struct MarkdownLink {
    let label: String
    let target: String
    let rest: Substring

    /// The link `text` begins with at its `[`.
    static func leading(_ text: Substring) -> MarkdownLink? {
        guard text.first == "[", let close = closing(text, "[", "]") else { return nil }
        let label = text[text.index(after: text.startIndex)..<close]
        let after = text[text.index(after: close)...]
        guard after.first == "(", let end = closing(after, "(", ")") else { return nil }
        var target = after[after.index(after: after.startIndex)..<end].trimmingCharacters(in: .whitespaces)[...]
        if target.hasPrefix("<"), let bracket = target.firstIndex(of: ">") {
            target = target[target.index(after: target.startIndex)..<bracket]
        } else if let space = target.firstIndex(where: \.isWhitespace) {
            target = target[..<space]
        }
        return MarkdownLink(label: String(label), target: String(target), rest: after[after.index(after: end)...])
    }

    private static func closing(_ text: Substring, _ open: Character, _ close: Character) -> Substring.Index? {
        var depth = 0
        var escaped = false
        for index in text.indices {
            let character = text[index]
            if escaped {
                escaped = false
            } else if character == "\\" {
                escaped = true
            } else if character == open {
                depth += 1
            } else if character == close {
                depth -= 1
                if depth == 0 { return index }
            }
        }
        return nil
    }
}
