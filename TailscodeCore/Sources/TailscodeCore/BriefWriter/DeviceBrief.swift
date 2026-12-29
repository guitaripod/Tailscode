import Foundation

/// What the model inside the device is told about something to be made. It is far less than a large model is
/// told, because a small one follows a few plain rules well and many of them badly.
public struct DeviceBrief: Sendable, Equatable {
    public enum Making: Sendable, Equatable {
        case picture
        /// A change to pictures that exist, so many of them.
        case edit(pictures: Int)
        case clip(seconds: Int, opensOnPicture: Bool, soundIsWritten: Bool)
    }

    public let words: String
    public let making: Making
    /// Whether the shape is the person's already, and none is to be suggested.
    public let hasShape: Bool
    public let avoid: String
    /// What must change about a description that stands already.
    public let revision: Revision?

    public struct Revision: Sendable, Equatable {
        public let instruction: String
        public let previous: String

        public init(instruction: String, previous: String) {
            self.instruction = instruction
            self.previous = previous
        }
    }

    public init(
        words: String, making: Making, hasShape: Bool = false, avoid: String = "", revision: Revision? = nil
    ) {
        self.words = words.trimmingCharacters(in: .whitespacesAndNewlines)
        self.making = making
        self.hasShape = hasShape
        self.avoid = avoid.trimmingCharacters(in: .whitespacesAndNewlines)
        self.revision = revision
    }

    public init(brief: String, context: ImageGenRewriteContext) {
        self.init(
            words: brief, making: context.referenceCount > 0 ? .edit(pictures: context.referenceCount) : .picture,
            hasShape: context.aspect != nil, avoid: context.negative,
            revision: context.isRevision
                ? Revision(instruction: context.instruction ?? "", previous: context.previous ?? "") : nil)
    }

    public init(brief: String, context: ForgeRewriteContext) {
        self.init(
            words: brief,
            making: .clip(
                seconds: context.seconds, opensOnPicture: context.frame != nil,
                soundIsWritten: !context.sound.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty),
            hasShape: true, avoid: context.negative,
            revision: context.isRevision
                ? Revision(instruction: context.instruction ?? "", previous: context.previous ?? "") : nil)
    }

    /// Whether the words already say most of what there is to say. They are then put in order and nothing is
    /// made up. Counted in characters too, for languages that put no space between words.
    var isFull: Bool { ImageGenBrief.words(in: words) >= 40 || words.count >= 260 }

    /// The words to be read in the picture, as the person put them in quotation marks of any language.
    var quoted: [String] { Self.quoted(in: words) }

    static func quoted(in words: String) -> [String] {
        let pattern = #"["“„«「『]\s*([^"“”„«»「」『』\n]{1,120}?)\s*["”“»」』]"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        var found: [String] = []
        for match in regex.matches(in: words, range: NSRange(words.startIndex..., in: words)) {
            guard let range = Range(match.range(at: 1), in: words) else { continue }
            let quote = String(words[range])
            if !quote.isEmpty, !found.contains(quote) { found.append(quote) }
        }
        return found
    }

    /// The marks the words call pictures by: `<image1>`.
    static func marks(in words: String) -> Set<String> {
        guard let regex = try? NSRegularExpression(pattern: "<image\\d+>") else { return [] }
        return Set(
            regex.matches(in: words, range: NSRange(words.startIndex..., in: words))
                .compactMap { Range($0.range, in: words).map { String(words[$0]) } })
    }
}
