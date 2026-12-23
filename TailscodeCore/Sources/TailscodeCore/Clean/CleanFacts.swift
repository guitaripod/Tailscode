import Foundation

/// The facts in a piece of prose that a shorter version may never invent and that a person can ask
/// never to lose: numbers, paths and file names, code spans, links, and sentences about errors.
public struct CleanFacts: Sendable, Equatable {
    public var numbers: Set<String>
    public var files: Set<String>
    public var code: Set<String>
    public var links: Set<String>

    public init(_ text: String) {
        self = Self.read.value(of: text) { CleanFacts(reading: $0) }
    }

    private static let read = CleanMemo<CleanFacts>()

    private init(reading text: String) {
        let plain = Self.unnumbered(CleanText.plain(text))
        links = Self.matches(Self.linkPattern, in: plain)
        let unlinked = links.reduce(plain) { $0.replacingOccurrences(of: $1, with: " ") }
        code = Set(Self.matches(Self.codePattern, in: unlinked).map { String($0.dropFirst().dropLast()) })
        files = Self.matches(Self.filePattern, in: unlinked).filter(Self.isFile)
        numbers = Set(Self.matches(Self.numberPattern, in: unlinked).map(Self.normalized))
    }

    /// The text without the numbers that only order a list ("1. ", "2) "): they say where a line
    /// stands, not anything the reply claims, and a shorter version that sets the list as bullets
    /// has lost nothing.
    static func unnumbered(_ text: String) -> String {
        let range = NSRange(text.startIndex..., in: text)
        return listMarker.stringByReplacingMatches(in: text, range: range, withTemplate: "")
    }

    private static let listMarker = try! NSRegularExpression(pattern: #"(?m)^[ \t]*\d{1,3}[.)][ \t]+"#)

    public var isEmpty: Bool { numbers.isEmpty && files.isEmpty && code.isEmpty && links.isEmpty }

    /// Whether everything here also appears in `source`: what a model wrote is held to what the
    /// agent said. A code span may be the name of a file or a number the source wrote plainly.
    public func isCovered(by source: CleanFacts) -> Bool {
        guard numbers.isSubset(of: source.numbers), links.isSubset(of: source.links) else { return false }
        let known = source.files.union(source.code)
        for file in files where !known.contains(file) && !known.contains(where: { $0.hasSuffix(file) }) {
            return false
        }
        for span in code where !known.contains(span) && !source.numbers.contains(Self.normalized(span)) {
            return false
        }
        return true
    }

    /// Whether a sentence holds a fact of a kind the person asked to keep.
    public func holds(_ keeps: Set<CleanKeep>) -> Bool {
        (keeps.contains(.numbers) && !numbers.isEmpty) || (keeps.contains(.files) && !files.isEmpty)
            || (keeps.contains(.links) && !links.isEmpty)
    }

    /// Whether a sentence reports something going wrong: a word only a failure uses, or a looser
    /// one ("broken", "warning") beside the thing that broke, a code span or a file. "It reads as
    /// broken" is an opinion, not an error a person asked to keep.
    public static func isAboutErrors(_ sentence: String) -> Bool {
        errors.value(of: sentence, readsAboutErrors)
    }

    private static let errors = CleanMemo<Bool>()

    private static func readsAboutErrors(_ sentence: String) -> Bool {
        let lower = sentence.lowercased()
        if errorWords.contains(where: { lower.contains($0) }) { return true }
        guard looseErrorWords.contains(where: { lower.contains($0) }) else { return false }
        let facts = CleanFacts(sentence)
        return !facts.code.isEmpty || !facts.files.isEmpty
    }

    private static let errorWords = [
        "error", "fails", "failed", "failing", "failure", "crash", "exception", "panic", "timed out", "timeout",
    ]

    private static let looseErrorWords = ["warning", "broke", "broken", "regression"]

    private static let linkPattern = try! NSRegularExpression(pattern: #"https?://[^\s)\]>"'`]+"#)
    private static let codePattern = try! NSRegularExpression(pattern: #"`[^`\n]{1,200}`"#)
    private static let filePattern = try! NSRegularExpression(
        pattern: #"(?:~|\.{1,2})?(?:/[\w.@+-]+)+/?|\b[\w@+-]+(?:/[\w.@+-]+)+|\b[\w-]+\.[A-Za-z][A-Za-z0-9]{0,7}\b"#)
    private static let numberPattern = try! NSRegularExpression(pattern: #"\d+(?:[.,:]\d+)*"#)

    private static let fileExtensions: Set<String> = [
        "swift", "md", "json", "yml", "yaml", "toml", "plist", "sh", "py", "js", "ts", "tsx", "jsx", "rs", "go", "c",
        "h", "m", "mm", "cpp", "hpp", "java", "kt", "rb", "css", "html", "txt", "log", "xcstrings", "png", "jpg",
        "jpeg", "webp", "gif", "mp4", "mov", "pdf", "csv", "sql", "lock", "xml", "env", "cfg", "ini", "conf",
        "metal", "glsl", "wgsl", "lua", "zig", "dart", "vue", "svelte", "xcodeproj", "xcworkspace", "app", "zip",
    ]

    private static func isFile(_ token: String) -> Bool {
        if token.contains("/") {
            let parts = token.split(separator: "/")
            return token.hasPrefix("/") || token.hasPrefix("~") || token.hasPrefix(".") || parts.count >= 2
                && parts.allSatisfy { !$0.isEmpty } && !parts.allSatisfy({ $0.allSatisfy(\.isLetter) && $0.count < 3 })
        }
        guard let dot = token.lastIndex(of: ".") else { return false }
        return fileExtensions.contains(token[token.index(after: dot)...].lowercased())
    }

    /// A number as it compares: grouping commas out, so "1,944" and "1944" are one fact.
    static func normalized(_ number: String) -> String {
        let digits = number.filter { $0.isNumber || $0 == "." || $0 == ":" || $0 == "," }
        let parts = digits.split(separator: ",")
        if parts.count > 1, parts.dropFirst().allSatisfy({ $0.count == 3 }) { return parts.joined() }
        return digits
    }

    private static func matches(_ pattern: NSRegularExpression, in text: String) -> Set<String> {
        let range = NSRange(text.startIndex..., in: text)
        var found = Set<String>()
        for match in pattern.matches(in: text, range: range) {
            guard let span = Range(match.range, in: text) else { continue }
            var token = String(text[span])
            while let last = token.last, ".,;:".contains(last) { token.removeLast() }
            if !token.isEmpty { found.insert(token) }
        }
        return found
    }
}
