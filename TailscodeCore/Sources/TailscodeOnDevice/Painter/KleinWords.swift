#if canImport(CoreAI)
import Foundation

/// A prompt as the numbers FLUX.2's text encoder, which is Qwen, was taught to read.
enum KleinWords {
    static let pad: Int32 = 151_643
    private static let pattern = try? NSRegularExpression(
        pattern: #"(?i:'s|'t|'re|'ve|'m|'ll|'d)|[^\r\n\p{L}\p{N}]?\p{L}+|\p{N}| ?[^\s\p{L}\p{N}]+[\r\n]*|\s*[\r\n]+|\s+(?!\S)|\s+"#)

    /// The prompt as the one thing a person said in a chat that answers without thinking. A prompt
    /// past the limit loses its end, never the turn that closes it.
    static func ids(of prompt: String, with table: PaintWords, limit: Int) -> [Int32] {
        let open = [151_644] + table.ids(of: "user") + table.ids(of: "\n")
        let pause = table.ids(of: "\n\n")
        let answer = [151_644] + table.ids(of: "assistant") + table.ids(of: "\n")
        let close = [151_645] + table.ids(of: "\n") + answer + [151_667] + pause + [151_668] + pause
        let said = split(prompt).flatMap { table.ids(of: $0) }
        return open + said.prefix(limit - open.count - close.count) + close
    }

    static func split(_ text: String) -> [String] {
        let text = text.precomposedStringWithCanonicalMapping
        guard let pattern else { return [text] }
        let whole = text as NSString
        return pattern.matches(in: text, range: NSRange(location: 0, length: whole.length))
            .map { whole.substring(with: $0.range) }
    }
}
#endif
