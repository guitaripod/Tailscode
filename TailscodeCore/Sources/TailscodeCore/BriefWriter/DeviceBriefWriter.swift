import Foundation

/// Has the model inside the device write a brief out, and makes sure of what a model this small forgets: the
/// words to be read in the picture, the style the person named, the marks of the pictures it starts from.
///
/// A picture from words takes two questions. The first sorts the idea, because a logo and a landscape are
/// described in different ways, and the second writes. Everything else takes one.
struct DeviceBriefWriter: Sendable {
    let model: any BriefDeviceModel

    func write(
        _ brief: DeviceBrief, onText: @escaping @Sendable (String) -> Void
    ) async throws -> (prompt: String, aspect: ImageGenAspect?) {
        guard !brief.words.isEmpty else { throw BriefDeviceFailure.silent }
        let language = model.language(of: brief.revision?.instruction ?? brief.words)
        if language?.isRead == false { throw BriefDeviceFailure.language }
        var sorting = DeviceBriefSorting.unknown
        if brief.making == .picture, brief.revision == nil, !brief.isFull {
            let answers = await model.choose(
                system: DeviceBriefPrompt.sorting, user: "The idea: " + brief.words, questions: DeviceBriefPrompt.questions)
            try Task.checkCancellation()
            sorting = answers.map { .read($0, of: brief.words) } ?? .unknown
        }
        let reading = DeviceBriefReading(brief.words, quoted: brief.quoted, isEnglish: Self.isEnglish(language))
        if let isDesign = reading.isDesign, sorting.kind != .diagram { sorting.kind = isDesign ? .design : .scene }
        let aspect = brief.hasShape ? nil : sorting.aspect
        if sorting.kind == .diagram {
            let words = Self.sentence(brief.words) + " " + DeviceBriefPrompt.diagram
            onText(words)
            return (words, aspect)
        }
        let ask = Self.ask(brief, sorting: sorting, reading: reading, language: language)
        var written = ""
        for try await piece in model.write(system: ask.system, user: ask.user) {
            written = Self.plain(piece)
            onText(written)
        }
        try Task.checkCancellation()
        guard ImageGenBrief.words(in: written) >= 6 else { throw BriefDeviceFailure.silent }
        if !Self.isEnglish(language) { sorting.style = nil }
        let lettered = Self.lettered(brief, sorting: sorting, reading: reading)
        return (Self.whole(written, brief: brief, lettered: lettered, style: sorting.style), aspect)
    }

    /// The question for what is made, with the few facts the words do not say, each on a line of its own.
    static func ask(
        _ brief: DeviceBrief, sorting: DeviceBriefSorting, reading: DeviceBriefReading, language: BriefLanguage?
    ) -> (system: String, user: String) {
        var lines: [String] = []
        let system: String
        if let revision = brief.revision {
            system = DeviceBriefPrompt.revise
            lines = ["The description: " + revision.previous, "What must change: " + revision.instruction]
        } else {
            switch brief.making {
            case .edit:
                system = DeviceBriefPrompt.edit
                lines = ["The change: " + brief.words]
            case .clip(let seconds, let opensOnPicture, let soundIsWritten):
                system = DeviceBriefPrompt.clip
                lines = ["The idea: " + brief.words, "The clip lasts \(seconds) seconds."]
                if opensOnPicture {
                    lines.append(
                        "It begins on a picture the user has and you cannot see: say only what moves, and nothing about how things look.")
                }
                if soundIsWritten { lines.append("Leave the last sentence out: what is heard is written already.") }
            case .picture where brief.isFull:
                system = DeviceBriefPrompt.full
                lines = ["The description: " + brief.words]
            case .picture:
                system = sorting.kind == .design ? DeviceBriefPrompt.design(reading.lettering) : DeviceBriefPrompt.scene
                lines = ["The idea: " + reading.subject]
                opening(sorting, isEnglish: isEnglish(language)).map { lines.append($0) }
            }
            let lettered = Self.lettered(brief, sorting: sorting, reading: reading)
            if !lettered.isEmpty {
                lines.append(
                    "These words are lettered in it, spelled exactly so: "
                        + lettered.map { "\"\($0)\"" }.joined(separator: " "))
            }
        }
        if !brief.avoid.isEmpty { lines.append("Never mention this, it must not be there: " + brief.avoid) }
        if let language, !isEnglish(language) {
            lines.append("The user writes in \(language.english). Answer in English, and translate every word that is not a name.")
        }
        return (system, lines.joined(separator: "\n"))
    }

    /// The words that must be readable in it. A name without quotation marks counts for a design alone: a
    /// photograph of somebody called Anna has no lettering.
    private static func lettered(
        _ brief: DeviceBrief, sorting: DeviceBriefSorting, reading: DeviceBriefReading
    ) -> [String] {
        guard brief.quoted.isEmpty, case .exactly(let names) = reading.lettering, sorting.kind == .design,
            brief.making == .picture, !brief.isFull
        else { return brief.quoted }
        return names
    }

    /// How the description of a picture is to begin. An idea that names no medium is a photograph, which the
    /// model is told rather than left to decide: it took a cat in space for a cartoon.
    private static func opening(_ sorting: DeviceBriefSorting, isEnglish: Bool) -> String? {
        guard sorting.kind == .scene else { return nil }
        guard let style = sorting.style else { return "Begin with the words \"A photograph of\"." }
        return isEnglish ? "Begin with its medium or style: \(style)." : "Begin with the English word for \(style)."
    }

    /// Whether the words are English as far as anybody can tell. Style words in another language are translated,
    /// so they are not looked for in what was written.
    private static func isEnglish(_ language: BriefLanguage?) -> Bool { language.map { $0.english == "English" } ?? true }

    /// The answer as one paragraph, without the marks an older model writes for a quotation mark.
    static func plain(_ written: String) -> String {
        DeviceChatMarks.plain(written)
            .replacingOccurrences(of: "**", with: "")
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// The paragraph with what the person fixed and the model left out.
    private static func whole(_ written: String, brief: DeviceBrief, lettered: [String], style: String?) -> String {
        if case .edit = brief.making { return wholeEdit(written, brief: brief) }
        guard brief.revision == nil else { return written }
        var words = written
        let missing = lettered.filter { words.range(of: $0) == nil }
        if !missing.isEmpty {
            words = sentence(words) + " The writing in it reads "
                + missing.map { "\"\($0)\"" }.joined(separator: " and ") + "."
        }
        let styles = (style ?? "").split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        let unsaid = styles.filter { !$0.isEmpty && words.range(of: $0, options: .caseInsensitive) == nil }
        if !unsaid.isEmpty { words = sentence(words) + " Style: " + unsaid.joined(separator: ", ") + "." }
        return words
    }

    /// A change with the rest of the picture held still. One that lost a mark or a word to be read is given back
    /// in the person's own words, because an edit that names the wrong picture is worse than a short one.
    private static func wholeEdit(_ written: String, brief: DeviceBrief) -> String {
        let source = brief.revision.map { $0.previous } ?? brief.words
        let keepsMarks = DeviceBrief.marks(in: source).isSubset(of: DeviceBrief.marks(in: written))
        let keepsWords = brief.revision != nil || brief.quoted.allSatisfy { written.range(of: $0) != nil }
        let words = keepsMarks && keepsWords ? written : source
        let holdsRest = ["else stays", "else remains", "else unchanged"].contains {
            words.range(of: $0, options: .caseInsensitive) != nil
        }
        return holdsRest ? words : sentence(words) + " " + DeviceBriefPrompt.rest
    }

    /// The words with a capital at their front and an end to them.
    static func sentence(_ words: String) -> String {
        let trimmed = words.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let first = trimmed.first, let last = trimmed.last else { return trimmed }
        let begun = first.uppercased() + trimmed.dropFirst()
        return ".!?。！？".contains(last) || ["\"", "”", "»", "」"].contains(last) && ".!?".contains(trimmed.dropLast().last ?? " ")
            ? begun : begun + "."
    }
}
