import Foundation

/// Which line of models an id belongs to and where on that line it stands, read from the id
/// alone: `glm-5.4` is the GLM line at 5.4, `deepseek-v4-pro` DeepSeek Pro at 4,
/// `claude-opus-5-5` Claude Opus at 5.5, `qwen3.5-coder-30b-a3b` Qwen Coder 30B-A3B at 3.5.
///
/// The family is the id's words without their order, so `claude-3-5-sonnet` and
/// `claude-sonnet-4-5` are one line. A size (`30b`) or a variant (`mini`, `codex`, `air`) is part
/// of the family, so a newer Mini is never offered in place of a Max. Dates and build stamps
/// (four digits or more) and the words a release wears on its way out (`preview`, `latest`) are
/// no part of either, so a dated snapshot stands level with its alias. An id with no version or
/// no word has no line, and is never compared.
public struct ModelLineage: Sendable, Hashable {
    public let family: String
    public let version: [Int]

    private static let passingWords: Set<String> = [
        "preview", "latest", "exp", "experimental", "beta", "alpha", "stable",
    ]

    public static func of(_ modelID: String) -> ModelLineage? {
        let tail = modelID.split(separator: "/").last.map(String.init) ?? modelID
        let tokens = tail.lowercased().split(whereSeparator: { "-_.: @+".contains($0) })
        var words: [String] = []
        var version: [Int] = []
        for token in tokens.map(String.init) {
            if token.allSatisfy(\.isNumber) {
                if token.count < 4, let number = Int(token) { version.append(number) }
                continue
            }
            if passingWords.contains(token) { continue }
            if let (word, number) = numbered(token) {
                if word != "v" { words.append(word) }
                version.append(number)
                continue
            }
            words.append(token)
        }
        guard !words.isEmpty, !version.isEmpty else { return nil }
        return ModelLineage(family: words.sorted().joined(separator: " "), version: version)
    }

    /// Whether this stands further along its line than `other`. Missing places read as zero, so
    /// `6` is past `5.5` and `5.5` level with `5.5.0`.
    public func isNewer(than other: ModelLineage) -> Bool {
        let width = max(version.count, other.version.count)
        for index in 0..<width {
            let mine = index < version.count ? version[index] : 0
            let theirs = index < other.version.count ? other.version[index] : 0
            if mine != theirs { return mine > theirs }
        }
        return false
    }

    /// A word with its release number on its end (`qwen3`, `v4`, `k2`, `o3`), split in two. A
    /// number with letters after it (`30b`, `4o`) is a size or a name and stays whole.
    private static func numbered(_ token: String) -> (String, Int)? {
        guard let firstDigit = token.firstIndex(where: \.isNumber), firstDigit != token.startIndex
        else { return nil }
        let word = token[..<firstDigit]
        let digits = token[firstDigit...]
        guard word.allSatisfy(\.isLetter), digits.allSatisfy(\.isNumber), digits.count < 4,
            let number = Int(digits)
        else { return nil }
        return (String(word), number)
    }
}
