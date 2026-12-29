import Foundation

/// What the model inside a device is asked so that it names the scenes of a stretch of a turn's
/// pictures, and how its answer is read. It is given the pictures by number, each with its file's name,
/// whether it was made or looked at and what its step was for, and what the agent said in between: never
/// a picture, a path or a tool's output, and what looks like a secret is taken out.
///
/// The scenes are cut before it is asked, since a model this small finds them badly and names them well.
/// An answer that is not one name a scene is no answer at all.
public struct PictureStoryAsk: Sendable, Equatable {
    /// How long what the agent said may be, from a log that fits to one a small context cuts close.
    public static let saidLimits = [150, 80, 40]
    static let titleLimit = 60
    static let nowLimit = 120
    static let saysLimit = 44
    static let sawLimit = 170

    public let system: String
    public let user: String
    /// The pictures the log holds, as places in the turn's order.
    let chapter: ClosedRange<Int>
    /// The scenes it is asked to name.
    public let parts: [ClosedRange<Int>]

    static func make(
        _ reel: PictureReel, chapter: ClosedRange<Int>, isOpen: Bool, prompt: String?,
        language: String? = NeuralGistAsk.appLanguage, limit: Int = saidLimits[0]
    ) -> PictureStoryAsk {
        let parts = reel.parts(chapter)
        let isLast = chapter.upperBound == reel.frames.count - 1
        let lines = parts.enumerated().flatMap { index, part in
            ["PART \(index + 1):"] + log(reel, chapter: chapter, part: part, limit: limit)
        }
        return PictureStoryAsk(
            system: system(count: parts.count, isOpen: isOpen && isLast, language: language),
            user: opening(prompt) + lines.joined(separator: "\n"), chapter: chapter, parts: parts)
    }

    private static func opening(_ prompt: String?) -> String {
        guard let prompt = prompt?.trimmingCharacters(in: .whitespacesAndNewlines), !prompt.isEmpty else { return "" }
        return "What the person asked: " + NeuralGistAsk.oneLine(PlainModel.redact(prompt, limit: 400)) + "\n"
    }

    /// The pictures of `part`, counted from one at the stretch's first, each after what was said before
    /// it. The words that follow the last one are kept with it, since they say what was seen in it.
    private static func log(
        _ reel: PictureReel, chapter: ClosedRange<Int>, part: ClosedRange<Int>, limit: Int
    ) -> [String] {
        var lines: [String] = []
        func say(_ said: String?) {
            guard let said, !said.isEmpty else { return }
            lines.append("SAID: " + NeuralGistAsk.oneLine(PlainModel.redact(said, limit: limit)))
        }
        for index in part {
            let frame = reel.frames[index]
            say(frame.said)
            lines.append("PICTURE \(index - chapter.lowerBound + 1): " + described(frame.picture))
        }
        if part.upperBound + 1 < reel.frames.count { say(reel.frames[part.upperBound + 1].said) }
        return lines
    }

    private static func described(_ picture: SeenPicture) -> String {
        var words = [PlainModel.redact(picture.name, limit: 90)]
        if picture.versions > 1 { words.append("version \(picture.version) of \(picture.versions)") }
        words.append(picture.isMade ? "made" : "looked at")
        if picture.isShown { words.append("SHOWN TO THE PERSON") }
        if let caption = picture.caption { words.append(NeuralGistAsk.oneLine(PlainModel.redact(caption, limit: 90))) }
        return words.joined(separator: ", ")
    }

    private static func nowRule(isOpen: Bool) -> String {
        isOpen
            ? "now: one plain sentence, at most 14 words, in the present tense: what is being looked at or put right now."
            : "now: one plain sentence, at most 14 words: what the pictures showed in the end."
    }

    private static let plainRule =
        "Use everyday words, never file names, commands or code. Use only what the log says. Never invent a result, and never name who did the work."

    private static func inLanguage(_ language: String?, _ fields: String) -> String {
        guard let language, !language.isEmpty, language.lowercased() != "english" else { return "" }
        return "\nWrite \(fields) in \(language)."
    }

    private static func system(count: Int, isOpen: Bool, language: String?) -> String {
        """
        You turn the log of the pictures a coding agent looked at into a short story for the person who asked for the work. They read it at a glance on a phone and were not watching. The log is split into \(count) numbered parts.
        What the agent SAID right after a PICTURE is what it saw in it.
        Answer with JSON only, in exactly this shape:
        {"title": "...", "now": "...", "stages": ["...", "..."]}
        title: what the pictures are of, 3 to 6 words.
        \(nowRule(isOpen: isOpen))
        stages: exactly \(count) names, one for each part in order. Each is a headline of 3 to 6 words, at most 40 characters, starts with a verb in the past tense and says what came of that part: what looked wrong, was put right or was checked.
        Keep the one thing that matters in each and drop lists, numbers and side details. Never copy a sentence from the log.
        \(plainRule)
        Good: a finding, a fix or a new thing by its name. Bad: "Looked at pictures", "Checked screenshots".
        """ + inLanguage(language, "the title, now and stages")
    }

    /// A stretch as a model told it.
    struct Told: Sendable, Equatable, Codable {
        let title: String
        let now: String
        let scenes: [PictureStory.Scene]
    }

    /// What was written, read out of the model's own words: the first JSON object in them.
    func read(_ text: String, reel: PictureReel) -> Told? {
        let plain = ImageGenBrief.stripThinking(text)
        guard chapter.upperBound < reel.frames.count, let open = plain.firstIndex(of: "{"),
            let close = plain.lastIndex(of: "}"), open < close,
            let object = try? JSONSerialization.jsonObject(with: Data(plain[open...close].utf8)) as? [String: Any]
        else { return nil }
        let title = NeuralGistAsk.clean(object["title"] as? String, limit: Self.titleLimit, period: false)
        let now = NeuralGistAsk.clean(object["now"] as? String, limit: Self.nowLimit, period: true)
        guard !title.isEmpty, !now.isEmpty else { return nil }
        return named(object["stages"], reel: reel).map { Told(title: title, now: now, scenes: $0) }
    }

    /// The scenes that were given, by the names a model wrote for them. What was seen in each is the
    /// agent's own word for it, which a small model only ever repeats.
    private func named(_ listed: Any?, reel: PictureReel) -> [PictureStory.Scene]? {
        let names = (listed as? [Any] ?? []).map {
            NeuralGistAsk.clean($0 as? String, limit: Self.saysLimit, period: false)
        }
        guard names.count == parts.count, !names.contains(where: \.isEmpty) else { return nil }
        return zip(parts, names).map { part, name in
            reel.scene(part, named: name)
        }
    }
}
