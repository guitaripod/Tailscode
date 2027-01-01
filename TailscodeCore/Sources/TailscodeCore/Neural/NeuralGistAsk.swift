import Foundation

/// What a model is asked so that it tells a turn in short, and how its answer is read. The log it
/// is given is the turn's own account: the notes the agent wrote, whole enough to carry their
/// meaning, and each run of work between two notes as the one line the account already says for
/// it. Reasoning, tool output and pictures are never sent, what looks like a secret is taken out,
/// and the instruction is fixed, so a person can read exactly what is asked.
///
/// The answer is checked rather than trusted: a stage ends where an item of the account ends, the
/// stages rise and the last one ends at the last step read, more stages than a turn that long is
/// worth are folded into their heavier neighbours, and anything that cannot be read that way is no
/// answer at all.
///
/// A turn whose log is longer than one ask holds is read a stretch at a time. The stages already
/// told stand, their words are given as the story so far, and the log holds only the steps after
/// them, so no step is ever left out and a turn of a thousand steps costs no more to tell again
/// than one of a hundred.
public struct NeuralGistAsk: Sendable, Equatable {
    /// The longest log sent, in characters. A model on a laptop holds a few thousand tokens.
    public static let logBudget = 14_000
    /// The shortest log a model that keeps saying its context is full is sent before it is left be.
    public static let smallestBudget = 3_000
    /// How long a note and a run of work may be, from a log that fits as it is to one that is cut
    /// close: a long turn loses the ends of its lines before it is read a stretch at a time.
    static let lineLimits: [(note: Int, work: Int)] = [(280, 300), (180, 200), (110, 130)]
    /// How many things one run of work says before the ones in its middle are only counted.
    static let workClauses = 6
    static let titleLimit = 64
    static let nowLimit = 150
    static let stageLimit = 60

    public let system: String
    public let user: String
    /// The last step the log holds.
    public let stepCount: Int
    public let running: Bool
    /// The first step the log holds: 1, or the one after the stages that stand.
    public let from: Int
    /// How many steps the turn has.
    public let total: Int
    /// The stages told earlier that stand as they are, in front of the ones this ask is for.
    public let kept: [NeuralGist.Stage]
    /// The most stages the log is told in.
    let most: Int
    /// The step numbers an item of the account ends at, rising: where a stage may end.
    public let ends: [Int]
    /// The stages fixed before the model is asked, when it is asked only to name them. A small
    /// model on a phone finds a stage's end badly (one stage of three steps and the next of a
    /// hundred) but names a part it is shown well. Nil when the model finds the stages itself.
    public let parts: [NeuralGist.Stage]?

    /// The turn goes on after the last step of the log.
    public var isPartial: Bool { stepCount < total }

    /// What the sentence that says where a session stands is told to say. A finished one answers
    /// the person who asked, because its last step is a note, a commit or some tidying and never
    /// what they were waiting for.
    private static func nowRule(running: Bool, isPartial: Bool) -> String {
        let rule = "now: one plain sentence with one fact in it, at most 12 words. "
        if isPartial {
            return rule + "The session goes on after this log: say what the work had come to by the end of it, in the past tense."
        }
        return rule
            + (running
                ? "The session is still running: say which part of what the person asked for is being worked on at the end of the log, in the present tense."
                : "The session is finished: answer the person. Say what is different for them now or what was found out, taken from what it answered at the end. Never the last small step, a note it wrote or tidying up.")
    }

    /// No example telling is given: a small model hands an example's stages back as the session's.
    ///
    /// `from` is the first step of the log where the steps before it were told already, and
    /// `isPartial` says the session goes on after the log's end.
    public static func system(
        stages: ClosedRange<Int>, stepCount: Int, running: Bool, language: String?, from: Int = 1,
        isPartial: Bool = false
    ) -> String {
        let covered = from == 1 && !isPartial
            ? "the session in order, \(howMany(stages)) that together cover every step."
            : "steps \(from) to \(stepCount) in order, \(howMany(stages)) that together cover every step of the log."
        let earlier = from == 1
            ? "If stages told earlier are listed, keep a told stage's words and last step where it still fits, and merge early told stages as the story grows."
            : toldRule
        var text = """
            You turn the log of one working session of a coding agent into a short story for the person who asked for the work. They read it at a glance on a phone and were not watching.
            Answer with JSON only, in exactly this shape:
            {"title": "...", "now": "...", "stages": [{"says": "...", "to": 0}]}
            title: what the person wants from the session, 3 to 7 words, no period.
            \(nowRule(running: running, isPartial: isPartial))
            stages: \(covered) "to" is the number of the last step of the stage, and the last stage's "to" is always \(stepCount). "says" is a headline of 3 to 6 words, at most 40 characters, starting with a verb in the past tense and never naming the agent.\(lastStage(running: running, isPartial: isPartial))
            Each stage says what came of it: what was found, built, fixed or decided, and in which app or feature. Testing, committing, installing and tidying up belong to the stage they finished; they are a stage of their own only when they took most of its steps.
            \(earlier)
            \(plainRule)
            """
        if let language, !language.isEmpty, language.lowercased() != "english" {
            text += "\nWrite the title, now and says in \(language)."
        }
        return text
    }

    private static func howMany(_ stages: ClosedRange<Int>) -> String {
        if stages.upperBound == 1 { return "exactly 1 stage" }
        let count = stages.lowerBound == stages.upperBound
            ? "exactly \(stages.upperBound)" : "\(stages.lowerBound) to \(stages.upperBound)"
        return "\(count) stages of roughly similar weight"
    }

    /// The tense of the stage a log ends in: going on in a running turn, and over where the turn
    /// goes on past what is read, or its words would stay "Testing" with a thousand steps after them.
    private static func lastStage(running: Bool, isPartial: Bool) -> String {
        if isPartial { return " Every stage is over, the last one too, so none starts with a verb ending in -ing." }
        return running ? " The last stage is in progress and starts with a verb ending in -ing." : ""
    }

    private static func lastPart(running: Bool, isPartial: Bool) -> String {
        if isPartial { return " Every part is over, the last one too, so no name starts with a verb ending in -ing." }
        return running ? " The last part is still going on, so its name starts with a verb ending in -ing." : ""
    }

    /// What the stages in front of a stretch are to the model that tells it.
    private static let toldRule =
        "The story so far tells the steps before this log. Never tell those again: every stage is about steps of the log. Keep the title so far where it still fits."

    private static let plainRule = """
        Keep the one thing that matters in each and drop lists, numbers and side details.
        Use everyday words, never file names, commands, flags or code. Use only what the log says. Never invent a result.
        Good: a finding, a fix or a new thing by its name. Bad: "Explored the code", "Ran tests", "Committed and pushed".
        """

    /// The ask for a turn's account as it stands. Nil for a turn too short to be worth telling
    /// or one with nothing in it a model could read.
    ///
    /// A turn the agent never spoke in has no stages of its own to find: opencode answers once at
    /// the end and writes no note between its calls, so every stage ending the model might write
    /// snaps to an item that does not exist, the stages fold into one, and a turn of two hundred
    /// steps is told in a single line. Such a turn is asked for its parts instead, exactly as the
    /// device's own model is, and the same fixed parts it names stand on the rail.
    public static func make(
        account: NeuralAccount, stepCount: Int, running: Bool, prompt: String?, answer: String?,
        told: NeuralGist?, language: String? = NeuralGistAsk.appLanguage, budget: Int = NeuralGistAsk.logBudget
    ) -> NeuralGistAsk? {
        guard NeuralGistPolicy.worthTelling(stepCount: stepCount) else { return nil }
        if NeuralGistOutline.make(
            account: account, stepCount: stepCount, running: running, prompt: nil, answer: nil,
            at: .distantPast) == nil
        {
            return makeParted(
                account: account, stepCount: stepCount, running: running, prompt: prompt,
                answer: answer, told: told, language: language, budget: budget)
        }
        guard let reading = reading(account, stepCount: stepCount, told: told, budget: budget) else { return nil }
        let bounds = reading.bounds
        var user = opening(reading, running: running, prompt: prompt)
        if reading.isWhole {
            let heavy = heavyStages(of: told, stepCount: stepCount, most: bounds.upperBound)
            if !heavy.isEmpty { user += "Stages told earlier:\n" + listed(heavy) }
            user += "Log (\(stepCount) steps):\n"
        } else {
            user += soFar(reading, told: told)
            user += "Log (steps \(reading.from)-\(reading.to) of \(stepCount)):\n"
        }
        user += reading.lines.map(\.text).joined(separator: "\n")
        user += closing(reading, running: running, answer: answer)
        return NeuralGistAsk(
            system: system(
                stages: bounds, stepCount: reading.to, running: running, language: language, from: reading.from,
                isPartial: !reading.reachesEnd),
            user: user, stepCount: reading.to, running: running, from: reading.from, total: stepCount,
            kept: reading.kept, most: bounds.upperBound, ends: reading.ends, parts: nil)
    }

    /// What one ask reads of a turn, and what stands in front of it.
    struct Reading {
        let kept: [NeuralGist.Stage]
        let from: Int
        let to: Int
        let total: Int
        let lines: [Line]
        /// The step numbers an item of the account ends at inside the log.
        let ends: [Int]

        var reachesEnd: Bool { to == total }
        var isWhole: Bool { from == 1 && reachesEnd }
        var bounds: ClosedRange<Int> {
            isWhole
                ? NeuralGistPolicy.stageBounds(stepCount: total)
                : NeuralGistPolicy.stageBounds(stretch: to - from + 1, of: total)
        }
    }

    /// One line of the log, and the steps it stands for.
    struct Line {
        let from: Int
        let to: Int
        let isNote: Bool
        let text: String
    }

    /// The whole turn while its log fits the budget, with its lines cut closer when they must be.
    /// A longer one is read from the first step no standing stage covers: to its end where that
    /// fits, and otherwise as far as an even share of what is left reaches, ending where the agent
    /// said something next, since that is where a stage begins.
    static func reading(
        _ account: NeuralAccount, stepCount: Int, told: NeuralGist?, budget: Int
    ) -> Reading? {
        let ends = ends(of: account, stepCount: stepCount)
        guard !ends.isEmpty else { return nil }
        if let lines = fitting(account.items, from: 1, stepCount: stepCount, budget: budget) {
            guard !lines.isEmpty else { return nil }
            return Reading(kept: [], from: 1, to: stepCount, total: stepCount, lines: lines, ends: ends)
        }
        let kept = (told?.standing ?? []).filter { $0.to < stepCount }
        let from = (kept.last?.to ?? 0) + 1
        let room = max(budget - listed(kept).count, budget / 2)
        func reading(_ lines: [Line], to: Int) -> Reading {
            Reading(
                kept: kept, from: from, to: to, total: stepCount, lines: lines,
                ends: ends.filter { $0 >= from && $0 < to } + [to])
        }
        if let lines = fitting(account.items, from: from, stepCount: stepCount, budget: room) {
            return reading(lines, to: stepCount)
        }
        let lines = log(account.items, from: from, stepCount: stepCount, limits: lineLimits[lineLimits.count - 1])
        let all = size(lines)
        let share = all / ((all + room - 1) / room)
        var used = 0
        var cut = 0
        var nearest = Int.max
        for (index, line) in lines.enumerated() {
            used += line.text.count + 1
            if used > room, index > 0 { break }
            let beforeNote = index + 1 < lines.count && lines[index + 1].isNote
            let off = abs(used - share) + (beforeNote ? 0 : share / 4)
            if off < nearest {
                nearest = off
                cut = index
            }
        }
        let read = Array(lines.prefix(cut + 1))
        return reading(read, to: read.count == lines.count ? stepCount : read[cut].to)
    }

    /// The log from a step on at the longest lines that fit the budget, or nil when none do.
    private static func fitting(
        _ items: [NeuralAccount.Item], from: Int, stepCount: Int, budget: Int
    ) -> [Line]? {
        for limit in lineLimits {
            let lines = log(items, from: from, stepCount: stepCount, limits: limit)
            if size(lines) <= budget { return lines }
        }
        return nil
    }

    private static func size(_ lines: [Line]) -> Int { lines.reduce(0) { $0 + $1.text.count + 1 } }

    private static func ends(of account: NeuralAccount, stepCount: Int) -> [Int] {
        var ends: [Int] = []
        for item in account.items {
            if let end = lastNumber(of: item), end <= stepCount, end > (ends.last ?? 0) { ends.append(end) }
        }
        if let last = ends.last, last != stepCount { ends.append(stepCount) }
        return ends
    }

    private static func opening(_ reading: Reading, running: Bool, prompt: String?) -> String {
        var text = ""
        if let prompt = prompt?.trimmingCharacters(in: .whitespacesAndNewlines), !prompt.isEmpty {
            text += "What the person asked: " + oneLine(PlainModel.redact(prompt, limit: 400)) + "\n"
        }
        guard reading.reachesEnd else { return text + "The session goes on after this part of its log.\n" }
        return text + (running ? "The session is still running.\n" : "The session is finished.\n")
    }

    private static func closing(_ reading: Reading, running: Bool, answer: String?) -> String {
        guard !running, reading.reachesEnd,
            let answer = answer?.trimmingCharacters(in: .whitespacesAndNewlines), !answer.isEmpty
        else { return "" }
        return "\nWhat it answered at the end: " + oneLine(PlainModel.redact(answer, limit: 600))
    }

    /// The story in front of a stretch, which the model reads and does not tell again.
    private static func soFar(_ reading: Reading, told: NeuralGist?) -> String {
        guard let told, !reading.kept.isEmpty else { return "" }
        return "Title so far: \(told.title)\nThe story so far:\n" + listed(reading.kept)
    }

    private static func listed(_ stages: [NeuralGist.Stage]) -> String {
        stages.map { "- steps \($0.from)-\($0.to): \($0.says)\n" }.joined()
    }

    /// What a model that names stages it is given is told: the shape of its answer is held by the
    /// runtime that asks it, so this says only what each field means.
    public static func partedSystem(
        count: Int, running: Bool, language: String?, from: Int = 1, isPartial: Bool = false
    ) -> String {
        var text = """
            You turn the log of one working session of a coding agent into a short story for the person who asked for the work. They read it at a glance on a phone and were not watching. The log is split into \(count) numbered parts.
            Answer with JSON only, in exactly this shape:
            {"title": "...", "now": "...", "stages": ["...", "..."]}
            title: what the person wants from the session, 3 to 7 words.
            \(nowRule(running: running, isPartial: isPartial))
            stages: exactly \(count) names, one for each part in order. Each is a headline of 3 to 6 words, at most 40 characters, starts with a verb in the past tense and says what came of that part: what was found, built, fixed or decided, and in which app or feature.\(lastPart(running: running, isPartial: isPartial))
            Never name who did the work: no agent, team, assistant or developer.\(from > 1 ? "\n" + toldRule : "")
            \(plainRule)
            """
        if let language, !language.isEmpty, language.lowercased() != "english" {
            text += "\nWrite the title, now and stages in \(language)."
        }
        return text
    }

    /// The ask for a model that names stages rather than finding them: a model on a phone. The
    /// stages are where the agent spoke, as the outline has them, with a stage that holds most of
    /// the turn cut at a run of work near its middle; in a turn the agent hardly spoke in, the
    /// turn cut into even runs. The log is shown part by part, so no part is named blind.
    public static func makeParted(
        account: NeuralAccount, stepCount: Int, running: Bool, prompt: String?, answer: String?,
        told: NeuralGist? = nil, language: String? = NeuralGistAsk.appLanguage, budget: Int = NeuralGistAsk.logBudget
    ) -> NeuralGistAsk? {
        guard NeuralGistPolicy.worthTelling(stepCount: stepCount) else { return nil }
        let headings = partHeading * NeuralGistPolicy.stageBounds(stepCount: stepCount).upperBound
        guard
            let reading = reading(
                account, stepCount: stepCount, told: told, budget: max(budget - headings, budget / 2))
        else { return nil }
        let parts = parts(account: account, reading: reading, running: running && reading.reachesEnd)
        guard parts.count >= 2 || !reading.isWhole else { return nil }
        var user = opening(reading, running: running, prompt: prompt)
        if reading.isWhole {
            user += "Log (\(stepCount) steps in \(parts.count) parts):\n"
        } else {
            user += soFar(reading, told: told)
            user += "Log (steps \(reading.from)-\(reading.to) of \(stepCount) in \(parts.count) parts):\n"
        }
        user += parted(reading.lines, parts: parts).joined(separator: "\n")
        user += closing(reading, running: running, answer: answer)
        return NeuralGistAsk(
            system: partedSystem(
                count: parts.count, running: running, language: language, from: reading.from,
                isPartial: !reading.reachesEnd),
            user: user, stepCount: reading.to, running: running, from: reading.from, total: stepCount,
            kept: reading.kept, most: parts.count, ends: reading.ends, parts: parts)
    }

    /// About what a part's heading takes of the log.
    private static let partHeading = 30

    /// Where the parts of what is read begin and end: the outline's stages, the heaviest cut in two
    /// at the run of work nearest its middle while it holds more than twice an even share, or even
    /// runs where the agent spoke too little to have stages. A run with no item ending inside it —
    /// an opencode turn whose model said nothing in the log — is cut at its middle, since a part is
    /// a name for a stretch of steps and not a boundary the account itself has to have.
    static func parts(account: NeuralAccount, reading: Reading, running: Bool) -> [NeuralGist.Stage] {
        let bounds = reading.bounds
        var parts = folded(
            NeuralGistOutline.stages(of: account, from: reading.from, to: reading.to), keepLast: running,
            most: bounds.upperBound)
        if parts.count < 2 { parts = [NeuralGist.Stage(says: "", from: reading.from, to: reading.to)] }
        let share = Double(reading.to - reading.from + 1) / Double(bounds.upperBound)
        while parts.count < bounds.upperBound {
            guard let heaviest = parts.indices.max(by: { parts[$0].stepCount < parts[$1].stepCount }) else { break }
            let part = parts[heaviest]
            let wanted = parts.count < bounds.lowerBound || Double(part.stepCount) > 2 * share
            let middle = (part.from + part.to) / 2
            let nearest = reading.ends.filter { $0 >= part.from && $0 < part.to }.min {
                abs($0 - middle) < abs($1 - middle)
            }
            guard wanted, let cut = nearest ?? (part.from < part.to ? middle : nil) else { break }
            parts.replaceSubrange(
                heaviest...heaviest,
                with: [
                    NeuralGist.Stage(says: part.says, from: part.from, to: cut),
                    NeuralGist.Stage(says: part.says, from: cut + 1, to: part.to),
                ])
        }
        return parts
    }

    /// The log's lines under a heading for each part.
    static func parted(_ lines: [Line], parts: [NeuralGist.Stage]) -> [String] {
        parts.enumerated().flatMap { index, part in
            ["PART \(index + 1) (steps \(part.from)-\(part.to)):"]
                + lines.filter { part.contains(max($0.from, parts[0].from)) }.map(\.text)
        }
    }

    /// The JSON body of the chat completion. A model that can think first is asked not to, and
    /// one that can be held to the shape of its answer is.
    public func body(model: String) -> Data {
        let body: [String: Any] = [
            "model": model, "stream": false, "temperature": 0.2, "max_tokens": 600,
            "response_format": QuietAsk.held(to: shape),
            "messages": [
                ["role": "system", "content": system],
                ["role": "user", "content": user],
            ],
        ]
        return QuietAsk.body(body)
    }

    /// The telling its answer is held to: a title, a sentence, and exactly one name for each part the log was
    /// cut into, or the stages the model cuts itself.
    private var shape: [String: Any] {
        let words: [String: Any] = ["type": "string"]
        guard let parts else {
            let stage = QuietAsk.object(["says": words, "to": ["type": "integer"]])
            return ["title": words, "now": words, "stages": ["type": "array", "items": stage] as [String: Any]]
        }
        let names: [String: Any] = ["type": "array", "items": words, "minItems": parts.count, "maxItems": parts.count]
        return ["title": words, "now": words, "stages": names]
    }

    /// What was written, read out of a chat completion's body. Nil when it is not a telling.
    public func read(
        completion data: Data, writer: String, place: String, at date: Date = Date()
    ) -> NeuralGist? {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let choices = object["choices"] as? [[String: Any]],
            let message = choices.first?["message"] as? [String: Any],
            let content = message["content"] as? String
        else { return nil }
        return read(content, writer: writer, place: place, at: date)
    }

    /// What was written, read out of the model's own words: the first JSON object in them, with
    /// thinking and a code fence around it passed over.
    public func read(_ text: String, writer: String, place: String, at date: Date = Date()) -> NeuralGist? {
        let plain = ImageGenBrief.stripThinking(text)
        guard let open = plain.firstIndex(of: "{"), let close = plain.lastIndex(of: "}"), open < close,
            let object = try? JSONSerialization.jsonObject(with: Data(plain[open...close].utf8))
                as? [String: Any]
        else { return nil }
        let title = Self.clean(object["title"] as? String, limit: Self.titleLimit, period: false)
        let now = Self.clean(object["now"] as? String, limit: Self.nowLimit, period: true)
        if let parts {
            return readParted(object["stages"], parts: parts, title: title, now: now, writer: writer, place: place, at: date)
        }
        let listed = (object["stages"] ?? object["chapters"]) as? [[String: Any]] ?? []
        let shift = counted(from: listed.compactMap { ($0["to"] as? NSNumber)?.intValue }.max() ?? 0)
        var stages: [NeuralGist.Stage] = []
        var previous = from - 1
        for entry in listed {
            let says = Self.clean(entry["says"] as? String, limit: Self.stageLimit, period: false)
            guard !says.isEmpty, let raw = (entry["to"] as? NSNumber)?.intValue, raw + shift >= from else { continue }
            let end = snap(raw + shift)
            guard end > previous else { continue }
            stages.append(NeuralGist.Stage(says: says, from: previous + 1, to: end))
            previous = end
        }
        guard !title.isEmpty, !now.isEmpty, let last = stages.last else { return nil }
        if last.to != stepCount {
            stages[stages.count - 1] = NeuralGist.Stage(says: last.says, from: last.from, to: stepCount)
        }
        return telling(title: title, now: now, stages: stages, writer: writer, place: place, at: date)
    }

    /// The stages read here behind the ones that stand. Where the turn is worth fewer than both
    /// come to, it is the standing ones that fold, so what just happened keeps its own words.
    private func telling(
        title: String, now: String, stages: [NeuralGist.Stage], writer: String, place: String, at date: Date
    ) -> NeuralGist {
        let fresh = Self.folded(stages, keepLast: running && !isPartial, most: most)
        let worth = NeuralGistPolicy.stageBounds(stepCount: total).upperBound
        let standing = Self.folded(kept, keepLast: false, most: max(worth - fresh.count, 1))
        return NeuralGist(
            title: title, now: now, stages: standing + fresh, stepCount: stepCount, running: running,
            isPartial: isPartial, writer: writer, place: place, writtenAt: date)
    }

    /// What is added to a stage's last step where a model counted a stretch from one: every step it
    /// wrote is then before the log's first.
    private func counted(from highest: Int) -> Int { highest > 0 && highest < from ? from - 1 : 0 }

    /// A telling of stages that were given: a name for each part, in order, or no telling.
    private func readParted(
        _ listed: Any?, parts: [NeuralGist.Stage], title: String, now: String, writer: String, place: String,
        at date: Date
    ) -> NeuralGist? {
        let names = (listed as? [Any] ?? []).map { entry in
            Self.clean((entry as? String) ?? ((entry as? [String: Any])?["says"] as? String), limit: Self.stageLimit, period: false)
        }
        guard !title.isEmpty, !now.isEmpty, names.count == parts.count, !names.contains(where: \.isEmpty) else {
            return nil
        }
        let stages = zip(parts, names).map { NeuralGist.Stage(says: $1, from: $0.from, to: $0.to) }
        return telling(title: title, now: now, stages: stages, writer: writer, place: place, at: date)
    }

    /// The end of the account item a step falls in, so a stage never cuts a run of work in two.
    func snap(_ number: Int) -> Int {
        let bounded = min(max(number, 1), stepCount)
        return ends.first { $0 >= bounded } ?? stepCount
    }

    /// More stages than a surface has rows for, folded: the lightest neighbouring pair becomes one
    /// stage under the heavier one's words, until they fit. A running turn's last stage keeps its
    /// own words, since it is the one that says what is happening.
    static func folded(
        _ stages: [NeuralGist.Stage], keepLast: Bool, most: Int = NeuralGistPolicy.mostStages
    ) -> [NeuralGist.Stage] {
        var held = stages
        while held.count > max(most, 1) {
            var best = 0
            var lightest = Int.max
            for index in 0..<(held.count - 1) {
                let weight = held[index].stepCount + held[index + 1].stepCount
                if weight < lightest {
                    lightest = weight
                    best = index
                }
            }
            let first = held[best]
            let second = held[best + 1]
            let lastPair = best + 1 == held.count - 1
            let says = (keepLast && lastPair) || second.stepCount > first.stepCount ? second.says : first.says
            held.replaceSubrange(best...(best + 1), with: [NeuralGist.Stage(says: says, from: first.from, to: second.to)])
        }
        return held
    }

    /// The told stages worth showing the model again: the ones that carry a fair share of the
    /// turn. A light early stage is left out, so the model tells that part again and it merges
    /// into its neighbours as the story grows.
    static func heavyStages(of told: NeuralGist?, stepCount: Int, most: Int) -> [NeuralGist.Stage] {
        guard let told, told.stages.count > 1 else { return [] }
        let floor = Double(stepCount) / Double(2 * max(most, 1))
        return told.stages.dropLast().filter { Double($0.stepCount) >= floor }
    }

    static func lastNumber(of item: NeuralAccount.Item) -> Int? {
        switch item {
        case .said(let said): return said.number
        case .thought(let thought): return thought.number
        case .work(let work): return work.numbers.last
        case .ask(let ask): return ask.number
        case .answer: return nil
        }
    }

    static func log(
        _ items: [NeuralAccount.Item], from: Int = 1, stepCount: Int, limits: (note: Int, work: Int)
    ) -> [Line] {
        var lines: [Line] = []
        for item in items {
            guard let end = lastNumber(of: item), end >= from else { continue }
            switch item {
            case .said(let said) where said.number <= stepCount:
                lines.append(
                    Line(
                        from: said.number, to: end, isNote: true,
                        text: "\(said.number). SAID: " + oneLine(PlainModel.redact(said.text, limit: limits.note))))
            case .work(let work):
                guard let first = work.numbers.first, first <= stepCount else { continue }
                let last = min(end, stepCount)
                lines.append(
                    Line(
                        from: first, to: last, isNote: false,
                        text: (first == last ? "\(first)" : "\(first)-\(last)") + ". WORK: "
                            + oneLine(PlainModel.redact(did(work, limit: limits.work), limit: limits.work + 24))))
            case .ask(let ask) where ask.number <= stepCount:
                lines.append(
                    Line(from: ask.number, to: end, isNote: false, text: "\(ask.number). WAITING: " + oneLine(ask.sentence)))
            default:
                continue
            }
        }
        return lines
    }

    /// What a run of work did, in about `limit` characters: how it began and how it ended, with a
    /// count of what is left out between them, and how it went. A long run says its last things
    /// too, because those are the ones it was working towards.
    static func did(_ work: NeuralAccount.Work, limit: Int) -> String {
        let all = work.clauseList.map(\.text)
        var most = min(workClauses, all.count)
        var words = work.words
        while most > 0 {
            let first = (most + 1) / 2
            let left = all.count - most
            let shown = all.prefix(first) + (left > 0 ? ["\(left) more"] : []) + all.suffix(most - first)
            words = shown.joined(separator: "; ")
            if words.count <= limit { break }
            most -= 1
        }
        if work.failedCount > 0 {
            words += " (\(work.failedCount) failed)"
        } else if work.detourCount > 0 {
            words += work.detourCount == 1 ? " (1 error on the way)" : " (\(work.detourCount) errors on the way)"
        }
        return words
    }

    static func oneLine(_ text: String) -> String {
        text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }.joined(separator: " ")
    }

    /// A first word with a capital inside it (iOS, iPhone, macOS, tvOS) is a name, and keeps its
    /// case at the start of a sentence.
    private static func keepsItsCase(_ text: String) -> Bool {
        text.prefix { !$0.isWhitespace }.dropFirst().contains { $0.isUppercase }
    }

    /// A sentence as a surface shows it: one line, no quotes or code marks around it, never
    /// naming the agent, no period on a title, and cut at a word when it runs long.
    static func clean(_ raw: String?, limit: Int, period: Bool) -> String {
        guard let raw else { return "" }
        var text = oneLine(raw).replacingOccurrences(of: "`", with: "")
        text = text.trimmingCharacters(in: CharacterSet(charactersIn: "\"'\u{201C}\u{201D} "))
        for lead in ["The agent is ", "The agent has ", "The agent ", "Agent ", "The team is ", "The team has ", "The team "]
        where text.hasPrefix(lead) {
            text = String(text.dropFirst(lead.count))
            break
        }
        if !period {
            while text.hasSuffix(".") { text.removeLast() }
        }
        if let first = text.first, first.isLowercase, !keepsItsCase(text) {
            text = first.uppercased() + text.dropFirst()
        }
        guard text.count > limit else { return text }
        var cut = String(text.prefix(limit))
        if let space = cut.lastIndex(of: " "), cut.distance(from: cut.startIndex, to: space) > limit / 2 {
            cut = String(cut[..<space])
        }
        return cut.trimmingCharacters(in: CharacterSet(charactersIn: " ,;:")) + "\u{2026}"
    }

    /// The language the app speaks, by its English name, which is what a model is told to write in.
    public static var appLanguage: String? {
        guard let code = Bundle.main.preferredLocalizations.first?.split(separator: "-").first else { return nil }
        return Locale(identifier: "en").localizedString(forLanguageCode: String(code))
    }
}
