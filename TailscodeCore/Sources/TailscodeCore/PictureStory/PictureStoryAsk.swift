import Foundation

/// What a model is asked so that it directs a stretch of a turn's pictures, and how its answer is
/// read. It is given the pictures by number, each with its file's name, whether it was made or looked
/// at and what its step was for, and what the agent said in between: never a picture, a path or a
/// tool's output, and what looks like a secret is taken out.
///
/// The answer is checked rather than trusted. Scenes rise and the last one ends at the last picture,
/// more of them than a stretch is worth fold into their lighter neighbours, a picture named outside
/// its scene is not taken, one is put right from another only where the two are versions of one picture
/// (a model pairs a screenshot with a sheet of something else), and what cannot be read that way is no
/// answer at all.
public struct PictureStoryAsk: Sendable, Equatable {
    /// How long what the agent said may be, from a log that fits to one a small context cuts close.
    public static let saidLimits = [240, 150, 80, 40]
    static let titleLimit = 60
    static let nowLimit = 120
    static let saysLimit = 44
    static let sawLimit = 170

    public let system: String
    public let user: String
    /// The pictures the log holds, as places in the turn's order.
    let chapter: ClosedRange<Int>
    let most: Int
    /// The scenes fixed before the model is asked, for one that names scenes well and finds them badly.
    public let parts: [ClosedRange<Int>]?

    /// The ask for a model that finds the scenes itself.
    static func make(
        _ reel: PictureReel, chapter: ClosedRange<Int>, isOpen: Bool, prompt: String?,
        language: String? = NeuralGistAsk.appLanguage, limit: Int = saidLimits[0]
    ) -> PictureStoryAsk {
        let bounds = reel.bounds(chapter)
        let isLast = chapter.upperBound == reel.frames.count - 1
        return PictureStoryAsk(
            system: system(
                count: chapter.count, scenes: bounds, isOpen: isOpen && isLast, isLast: isLast, language: language),
            user: opening(prompt) + "Log:\n" + log(reel, chapter: chapter, limit: limit).joined(separator: "\n"),
            chapter: chapter, most: bounds.upperBound, parts: nil)
    }

    /// The ask for the model inside a phone, which is shown the scenes and names them.
    static func makeParted(
        _ reel: PictureReel, chapter: ClosedRange<Int>, isOpen: Bool, prompt: String?,
        language: String? = NeuralGistAsk.appLanguage, limit: Int = saidLimits[1]
    ) -> PictureStoryAsk {
        let parts = reel.parts(chapter)
        let isLast = chapter.upperBound == reel.frames.count - 1
        let lines = parts.enumerated().flatMap { index, part in
            ["PART \(index + 1):"] + log(reel, chapter: chapter, part: part, limit: limit)
        }
        return PictureStoryAsk(
            system: partedSystem(count: parts.count, isOpen: isOpen && isLast, language: language),
            user: opening(prompt) + lines.joined(separator: "\n"), chapter: chapter, most: parts.count, parts: parts)
    }

    private static func opening(_ prompt: String?) -> String {
        guard let prompt = prompt?.trimmingCharacters(in: .whitespacesAndNewlines), !prompt.isEmpty else { return "" }
        return "What the person asked: " + NeuralGistAsk.oneLine(PlainModel.redact(prompt, limit: 400)) + "\n"
    }

    /// The pictures of `part`, counted from one at the stretch's first, each after what was said before
    /// it. The words that follow the last one are kept with it, since they say what was seen in it.
    private static func log(
        _ reel: PictureReel, chapter: ClosedRange<Int>, part: ClosedRange<Int>? = nil, limit: Int
    ) -> [String] {
        let part = part ?? chapter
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

    private static func system(
        count: Int, scenes: ClosedRange<Int>, isOpen: Bool, isLast: Bool, language: String?
    ) -> String {
        let howMany = scenes.lowerBound == scenes.upperBound
            ? "exactly \(scenes.upperBound) \(scenes.upperBound == 1 ? "scene" : "scenes")"
            : "\(scenes.lowerBound) to \(scenes.upperBound) scenes"
        let goesOn = isLast ? "" : " The work goes on after this log."
        return """
            A coding agent worked through \(count) pictures while doing a job: screenshots it checked, images it made, sheets of many at once. You direct how the person who asked for the job looks back at them. They want to see what it came to, what looked wrong on the way and how it was put right, at a glance on a phone.\(goesOn)
            You cannot see the pictures. You have the log: each PICTURE by its number, and what the agent SAID in between. What it says right after a picture is usually what it saw in it.
            Answer with JSON only, in exactly this shape:
            {"title": "...", "now": "...", "scenes": [{"says": "...", "saw": "...", "to": 0, "show": 0, "before": 0}]}
            title: what the pictures were for, 3 to 6 words, no period.
            \(nowRule(isOpen: isOpen))
            scenes: \(howMany) in order that together cover pictures 1 to \(count). A new scene starts where the agent turns to another thing. "to" is the number of the last picture of the scene; the last scene's "to" is \(count).
            says: a headline of 2 to 6 words, at most 38 characters: the thing being looked at or what became of it.
            saw: one sentence of at most 16 words: what the agent noticed in these pictures and what it did about it. If it noticed nothing, say what they show.
            show: the number of the one picture of the scene that shows where it ended up. Prefer one SHOWN TO THE PERSON, then the last version.
            before: the number of an earlier picture of the same scene in which something was wrong that "show" has right. 0 when nothing was put right.
            \(plainRule)
            """ + inLanguage(language, "the title, now, says and saw")
    }

    private static func partedSystem(count: Int, isOpen: Bool, language: String?) -> String {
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

    /// The JSON body of the chat completion. A model that can think first is asked not to, and one that
    /// can be held to JSON is.
    func body(model: String) -> Data {
        let body: [String: Any] = [
            "model": model, "stream": false, "temperature": 0.2, "max_tokens": 1_200,
            "chat_template_kwargs": ["enable_thinking": false],
            "reasoning_effort": "none",
            "response_format": ["type": "json_object"],
            "messages": [
                ["role": "system", "content": system],
                ["role": "user", "content": user],
            ],
        ]
        return (try? JSONSerialization.data(withJSONObject: body)) ?? Data()
    }

    /// A stretch as a model told it.
    struct Told: Sendable, Equatable, Codable {
        let title: String
        let now: String
        let scenes: [PictureStory.Scene]
    }

    func read(completion data: Data, reel: PictureReel) -> Told? {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let message = (object["choices"] as? [[String: Any]])?.first?["message"] as? [String: Any],
            let content = message["content"] as? String
        else { return nil }
        return read(content, reel: reel)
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
        let scenes = parts.map { named(object["stages"], parts: $0, reel: reel) }
            ?? directed(object["scenes"] as? [[String: Any]] ?? [], reel: reel)
        guard let scenes, !scenes.isEmpty else { return nil }
        return Told(title: title, now: now, scenes: scenes)
    }

    /// The scenes of a model that found them itself.
    private func directed(_ listed: [[String: Any]], reel: PictureReel) -> [PictureStory.Scene]? {
        var scenes: [PictureStory.Scene] = []
        var from = chapter.lowerBound
        for entry in listed {
            let says = NeuralGistAsk.clean(entry["says"] as? String, limit: Self.saysLimit, period: false)
            guard !says.isEmpty, let raw = place(entry["to"]) else { continue }
            let to = min(raw, chapter.upperBound)
            guard to >= from else { continue }
            let part = from...to
            let lead = place(entry["show"]).flatMap { part.contains($0) ? $0 : nil } ?? reel.lead(part)
            let before = place(entry["before"]).flatMap { index in
                part.contains(index) && index < lead && reel.isVersion(index, of: lead) ? index : nil
            }
            let saw = NeuralGistAsk.clean(entry["saw"] as? String, limit: Self.sawLimit, period: true)
            scenes.append(
                PictureStory.Scene(
                    says: says, saw: saw.isEmpty ? nil : saw, from: from, to: to, lead: lead, before: before,
                    isModelWritten: true))
            from = to + 1
        }
        guard let last = scenes.last else { return nil }
        if last.to != chapter.upperBound { scenes[scenes.count - 1] = last.ending(at: chapter.upperBound) }
        return Self.folded(scenes, most: most)
    }

    /// A picture's number in the log as its place in the turn; nil for one the log does not have.
    private func place(_ number: Any?) -> Int? {
        guard let number = (number as? NSNumber)?.intValue ?? (number as? String).flatMap(Int.init), number > 0 else {
            return nil
        }
        return chapter.lowerBound + number - 1
    }

    /// The scenes that were given, by the names a model wrote for them. What was seen in each is the
    /// agent's own word for it, which a small model only ever repeats.
    private func named(_ listed: Any?, parts: [ClosedRange<Int>], reel: PictureReel) -> [PictureStory.Scene]? {
        let names = (listed as? [Any] ?? []).map {
            NeuralGistAsk.clean($0 as? String, limit: Self.saysLimit, period: false)
        }
        guard names.count == parts.count, !names.contains(where: \.isEmpty) else { return nil }
        return zip(parts, names).map { part, name in
            PictureStory.Scene(
                says: name, saw: reel.verdict(part), from: part.lowerBound, to: part.upperBound, lead: reel.lead(part),
                before: nil, isModelWritten: true)
        }
    }

    /// More scenes than a stretch is worth, folded: the lightest neighbouring pair becomes one under the
    /// words and the picture of the heavier.
    static func folded(_ scenes: [PictureStory.Scene], most: Int) -> [PictureStory.Scene] {
        var held = scenes
        while held.count > max(most, 1) {
            let at = (0..<(held.count - 1)).min {
                held[$0].count + held[$0 + 1].count < held[$1].count + held[$1 + 1].count
            }
            guard let at else { break }
            let (first, second) = (held[at], held[at + 1])
            let kept = second.count >= first.count ? second : first
            held.replaceSubrange(
                at...(at + 1),
                with: [
                    PictureStory.Scene(
                        says: kept.says, saw: kept.saw, from: first.from, to: second.to, lead: kept.lead,
                        before: kept.before, isModelWritten: kept.isModelWritten)
                ])
        }
        return held
    }
}
