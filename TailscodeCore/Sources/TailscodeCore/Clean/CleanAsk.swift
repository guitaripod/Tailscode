import Foundation

/// What a model is asked to tidy one reply, at one stop. Edited asks which numbered sentences are
/// filler and never takes words from the model; the shorter stops ask for the reply rewritten in
/// so many words. Code, tables and questions are never sent: they are carried around the model's
/// words whole.
public struct CleanAsk: Sendable, Equatable {
    /// The most characters of a reply a model is given.
    public static let budget = 12_000

    public enum Shape: Sendable, Equatable {
        /// The sentences a model may drop, numbered from one in the order they are listed.
        case drop(sentences: [String])
        case rewrite(ceiling: Int)

        /// What an answer of this shape holds.
        fileprivate var answer: [String: Any] {
            switch self {
            case .drop: ["drop": ["type": "array", "items": ["type": "integer"]] as [String: Any]]
            case .rewrite: ["text": ["type": "string"]]
            }
        }
    }

    public let level: CleanLevel
    public let shape: Shape
    public let system: String
    public let user: String

    /// The ask for a reply already read into blocks, its questions taken out; nil when there is
    /// nothing a model could do better than the rules.
    public static func make(
        blocks: [CleanBlock], level: CleanLevel, rules: String, language: String? = Localized.language
    ) -> CleanAsk? {
        guard level > .everyWord else { return nil }
        let prose = blocks.filter { !$0.isVerbatim && $0.kind != .rule }
        let speech = language.map { " Write in \($0)." } ?? ""
        let reader = rules.isEmpty ? "" : "\nThe reader's own rules, which win over these: \(rules)"
        if level == .edited {
            var sentences: [String] = []
            for block in prose where !block.isHeading {
                for sentence in CleanText.sentences(block.body) where !Self.isProtected(sentence) {
                    sentences.append(sentence)
                }
            }
            guard sentences.count >= 3 else { return nil }
            var listed = ""
            for (index, sentence) in sentences.enumerated() {
                let line = "[\(index + 1)] \(CleanText.plain(sentence))\n"
                if listed.count + line.count > budget { break }
                listed += line
            }
            let system = """
                You edit a coding agent's reply for a reader in a hurry. You get its sentences, numbered. \
                Answer with JSON {"drop": [numbers]} naming only sentences that are filler: an opener, \
                narration of what the agent is about to do, the question restated, a recap of what was \
                already said, a pleasantry, a hedge or a closing offer. Never drop a sentence that \
                carries a fact, a result, a decision, a risk or a reason. When unsure, keep it.\(reader)
                """
            return CleanAsk(level: level, shape: .drop(sentences: sentences), system: system, user: listed)
        }
        let ceiling = level.wordCeiling ?? 120
        let text = CleanText.plain(CleanText.markdown(prose))
        guard CleanText.words(text) > ceiling else { return nil }
        let form: String
        switch level {
        case .briefing:
            form = "One or two sentences with the verdict, then at most five short bullets starting with \"- \"."
        case .telegram:
            form = "One or two plain sentences. No bullets."
        default:
            form = "One line of at most \(ceiling) words. No bullets."
        }
        let system = """
            Rewrite a coding agent's reply so a busy reader gets it in \(ceiling) words or fewer. Keep the \
            agent's own voice. Lead with the outcome or the verdict. \(form) Use only what the reply says: \
            no new numbers, names, files or claims, and any number or file you mention exactly as written. \
            Leave out questions to the reader, they are shown separately. No preamble, no heading, no \
            closing offer. Answer with JSON {"text": "..."}.\(speech)\(reader)
            """
        return CleanAsk(level: level, shape: .rewrite(ceiling: ceiling), system: system, user: String(text.prefix(budget)))
    }

    /// A sentence no model may drop: it asks something, or it carries a fact.
    static func isProtected(_ sentence: String) -> Bool {
        CleanText.plain(sentence).trimmingCharacters(in: .whitespaces).hasSuffix("?") || !CleanFacts(sentence).isEmpty
    }

    /// The most tokens the answer may take.
    public var answerTokens: Int {
        switch shape {
        case .drop: 160
        case .rewrite(let ceiling): max(80, ceiling * 3)
        }
    }

    /// The JSON body of the chat completion: no thinking (`QuietAsk`), the answer held to its shape.
    public func body(model: String) -> Data {
        let body: [String: Any] = [
            "model": model, "stream": false, "temperature": 0.2, "max_tokens": answerTokens,
            "response_format": QuietAsk.held(to: shape.answer),
            "messages": [
                ["role": "system", "content": system],
                ["role": "user", "content": user],
            ],
        ]
        return QuietAsk.body(body)
    }

    /// What the model answered, read out of a chat completion.
    public func read(completion data: Data) -> CleanAnswer? {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let choices = object["choices"] as? [[String: Any]],
            let message = choices.first?["message"] as? [String: Any],
            let content = message["content"] as? String
        else { return nil }
        let usage = object["usage"] as? [String: Any]
        return read(
            content, promptTokens: usage?["prompt_tokens"] as? Int, answerTokens: usage?["completion_tokens"] as? Int)
    }

    /// What the model answered, from its own words: the first JSON object in them.
    public func read(_ text: String, promptTokens: Int? = nil, answerTokens: Int? = nil) -> CleanAnswer? {
        let plain = ImageGenBrief.stripThinking(text)
        guard let open = plain.firstIndex(of: "{"), let close = plain.lastIndex(of: "}"), open < close,
            let object = try? JSONSerialization.jsonObject(with: Data(plain[open...close].utf8)) as? [String: Any]
        else { return nil }
        switch shape {
        case .drop(let sentences):
            let raw = object["drop"] as? [Any] ?? []
            let numbers = raw.compactMap { ($0 as? Int) ?? ($0 as? String).flatMap { Int($0) } }
            let drop = Set(numbers.filter { $0 >= 1 && $0 <= sentences.count }.map { sentences[$0 - 1] })
            return CleanAnswer(drop: drop, text: nil, promptTokens: promptTokens, answerTokens: answerTokens)
        case .rewrite:
            guard let text = object["text"] as? String, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            else { return nil }
            return CleanAnswer(drop: [], text: text, promptTokens: promptTokens, answerTokens: answerTokens)
        }
    }
}

/// A model's answer to a `CleanAsk`: sentences to drop, or the reply rewritten.
public struct CleanAnswer: Sendable, Equatable {
    public let drop: Set<String>
    public let text: String?
    public let promptTokens: Int?
    public let answerTokens: Int?

    public init(drop: Set<String>, text: String?, promptTokens: Int?, answerTokens: Int?) {
        self.drop = drop
        self.text = text
        self.promptTokens = promptTokens
        self.answerTokens = answerTokens
    }
}

extension Localized {
    /// The language the app speaks, by its English name, which is what a model is told to write in.
    public static var language: String? { NeuralGistAsk.appLanguage }
}
