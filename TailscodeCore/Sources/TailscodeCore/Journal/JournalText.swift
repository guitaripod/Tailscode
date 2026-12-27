import CodingAgentKit
import Foundation

/// The words that go into an ask and what comes back from it.
public enum JournalText {
    /// A change as a person would say it: no `feat(ios):` in front, and only its first sentence
    /// where a commit's subject runs on.
    public static func plain(_ subject: String, limit: Int = 180) -> String {
        var text = Substring(subject.trimmingCharacters(in: .whitespacesAndNewlines))
        if let mark = text.prefixMatch(of: /[a-z]{2,12}(\([^)]{1,40}\))?!?:\s+/.ignoresCase()) {
            text = text[mark.range.upperBound...]
        }
        let raised = text.prefix(1).uppercased() + text.dropFirst()
        return clip(raised, limit)
    }

    /// The heart of a change, for a row nobody writes a line for: up to where its subject turns to
    /// explaining itself.
    public static func lead(_ subject: String, limit: Int = 110) -> String {
        let text = plain(subject, limit: 400)
        let end = text.firstRange(of: /(: |; | - | – | — |\. )/)?.lowerBound ?? text.endIndex
        let head = text[..<end].trimmingCharacters(in: .whitespaces)
        return clip(head.count >= 12 ? head : text, limit)
    }

    /// Cut at the end of a word, with the mark that says something was.
    public static func clip(_ text: String, _ limit: Int) -> String {
        guard text.count > limit else { return text }
        let cut = text.prefix(limit)
        let end = cut.lastIndex(where: \.isWhitespace) ?? cut.endIndex
        return cut[..<end].trimmingCharacters(in: CharacterSet(charactersIn: " ,;:-–—")) + "…"
    }

    /// The few changes that stand for all of them: spread over the whole of the work, each once.
    public static func spread(_ subjects: [String], _ count: Int) -> [String] {
        var seen = Set<String>()
        let different = subjects.filter { $0.count > 8 && seen.insert($0.lowercased()).inserted }
        guard different.count > count, count > 1 else { return Array(different.prefix(count)) }
        return (0..<count).map { different[$0 * (different.count - 1) / (count - 1)] }
    }

    /// A title without what an agent that named it left in it, for the model alone: the page shows
    /// the title the lists show.
    static func called(_ title: String) -> String {
        guard let mark = title.prefixMatch(of: /(brief |short )?title[^:]{0,40}:\s*/.ignoresCase()) else { return title }
        let rest = title[mark.range.upperBound...]
        return rest.isEmpty ? title : String(rest)
    }

    static func prose(_ message: ChatMessage) -> String {
        message.text.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: " \t#*->`|")) }
            .filter { !$0.isEmpty }.joined(separator: " ")
    }

    /// What the model wrote, if it can stand on the page: one line, no marks around it, and no
    /// number it was not given. A small model makes numbers up, and a wrong one on a page people
    /// go by is worse than no sentence.
    public static func proven(_ written: String, by evidence: String, as part: JournalAsk.Part) -> String? {
        var text = written.replacing(/\s+/, with: " ")
            .trimmingCharacters(in: CharacterSet(charactersIn: " \n\"“”'`*#-"))
        guard text.count >= 4, text.contains(where: \.isLetter) else { return nil }
        let given = Set(numbers(in: evidence))
        guard numbers(in: text).allSatisfy(given.contains) else { return nil }
        switch part {
        case .headline:
            while let last = text.last, ".,:;".contains(last) { text.removeLast() }
            guard text.count <= 90 else { return nil }
        case .piece, .lede:
            guard text.count <= 320 else { return nil }
            if let last = text.last, last.isLetter || last.isNumber || last == ")" { text += "." }
        case .names: break
        }
        return text.prefix(1).uppercased() + text.dropFirst()
    }

    static let namesShown = 5

    /// The names a page is about: only words the titles hold, each once, and not one that merely
    /// says another at more length.
    static func names(_ found: [String], by evidence: String) -> [String] {
        let given = Set(words(in: evidence))
        var kept: [String] = []
        for name in found {
            let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
            let own = words(in: name)
            guard !own.isEmpty, name.count <= 28, own.allSatisfy(given.contains),
                !kept.contains(where: { other in
                    let others = words(in: other)
                    return own.starts(with: others) || others.starts(with: own)
                })
            else { continue }
            kept.append(name.prefix(1).uppercased() + name.dropFirst())
        }
        return Array(kept.prefix(namesShown))
    }

    private static func words(in text: String) -> [String] {
        text.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }

    static func numbers(in text: String) -> [String] {
        text.matches(of: /\d+/).map { String($0.output) }
    }
}
