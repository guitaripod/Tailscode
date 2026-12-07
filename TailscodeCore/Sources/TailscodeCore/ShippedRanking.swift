import CodingAgentKit
import Foundation

/// What the person's own model is asked so that it picks the commit they mean, and how its answer
/// is read.
///
/// Matching finds every commit that says the words; a person types the complaint, not the commit
/// ("the pill wraps on the small phone"), and a model that reads the candidates can tell which
/// change that is. It is given the person's words and, for each candidate, the commit's subject,
/// a few of the file names it touched and the conversation's title: what a repository's log would
/// show anyone. Nothing of a conversation's reasoning, tool output or pictures is sent, anything
/// shaped like a secret is taken out, and the instruction is fixed.
///
/// The answer is checked rather than trusted: a number that names no candidate is dropped, the
/// order is only ever a reordering of what matching found, and a reason that cannot be read is no
/// reason at all.
public struct ShippedAsk: Sendable, Equatable {
    public static let mostCandidates = 14
    static let subjectLimit = 240
    static let whyLimit = 130

    public let system: String
    public let user: String
    public let count: Int

    public static func system(language: String?) -> String {
        var text = """
            A person is looking for the past working session that made a change. You get what they typed and a numbered list of commits.
            Answer with JSON only, in exactly this shape:
            {"best": [0], "why": "..."}
            best: the numbers of the commits that plausibly are the one they mean, most likely first, at most 3. An empty list if none fits.
            why: one plain sentence of at most 16 words saying what the first one changed that matches, never a file name, a number or code. Empty if best is empty.
            Use only what the list says. Never invent a commit.
            Example: {"best": [4, 1], "why": "It changed how the model pill wraps on a narrow screen."}
            """
        if let language, !language.isEmpty, language.lowercased() != "english" {
            text += "\nWrite why in \(language)."
        }
        return text
    }

    /// Nil when there is nothing to choose between.
    public static func make(
        query: String, rows: [ShippedSearch.Row], language: String? = NeuralGistAsk.appLanguage
    ) -> ShippedAsk? {
        let candidates = Array(rows.prefix(mostCandidates))
        guard candidates.count > 1 else { return nil }
        var user = "They typed: " + NeuralGistAsk.oneLine(PlainModel.redact(query, limit: 300)) + "\nCommits:\n"
        for (index, row) in candidates.enumerated() {
            let names = row.commit.paths.prefix(4).map { ($0 as NSString).lastPathComponent }
            var line = "\(index + 1). "
                + NeuralGistAsk.oneLine(PlainModel.redact(row.commit.subject, limit: subjectLimit))
            if !names.isEmpty { line += " [files: " + names.joined(separator: ", ") + "]" }
            let title = row.commit.title.trimmingCharacters(in: .whitespacesAndNewlines)
            if !title.isEmpty {
                line += " (session: " + NeuralGistAsk.oneLine(PlainModel.redact(title, limit: 80)) + ")"
            }
            user += line + "\n"
        }
        return ShippedAsk(system: system(language: language), user: user, count: candidates.count)
    }

    public func body(model: String) -> Data {
        let body: [String: Any] = [
            "model": model, "stream": false, "temperature": 0.1, "max_tokens": 160,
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

    public struct Verdict: Sendable, Equatable {
        /// Indices into the candidates, most likely first.
        public let order: [Int]
        public let why: String?

        public init(order: [Int], why: String?) {
            self.order = order
            self.why = why
        }
    }

    public func read(completion data: Data) -> Verdict? {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let choices = object["choices"] as? [[String: Any]],
            let message = choices.first?["message"] as? [String: Any],
            let content = message["content"] as? String
        else { return nil }
        return read(content)
    }

    public func read(_ text: String) -> Verdict? {
        let plain = ImageGenBrief.stripThinking(text)
        guard let open = plain.firstIndex(of: "{"), let close = plain.lastIndex(of: "}"), open < close,
            let object = try? JSONSerialization.jsonObject(with: Data(plain[open...close].utf8))
                as? [String: Any],
            let listed = object["best"] as? [Any]
        else { return nil }
        var order: [Int] = []
        for entry in listed {
            guard let number = (entry as? NSNumber)?.intValue ?? (entry as? String).flatMap(Int.init),
                (1...count).contains(number), !order.contains(number - 1)
            else { continue }
            order.append(number - 1)
        }
        guard !order.isEmpty else { return Verdict(order: [], why: nil) }
        let why = NeuralGistAsk.clean(object["why"] as? String, limit: Self.whyLimit, period: true)
        return Verdict(order: Array(order.prefix(3)), why: why.isEmpty ? nil : why)
    }

    /// The rows in the model's order: its picks first, the rest as matching left them, and its
    /// sentence on the first. No pick leaves the rows exactly as they were.
    public static func apply(_ verdict: Verdict, to rows: [ShippedSearch.Row]) -> [ShippedSearch.Row] {
        guard !verdict.order.isEmpty else { return rows }
        var picked = verdict.order.compactMap { rows.indices.contains($0) ? rows[$0] : nil }
        guard !picked.isEmpty else { return rows }
        picked[0].why = verdict.why
        let chosen = Set(picked.map(\.id))
        return picked + rows.filter { !chosen.contains($0.id) }
    }
}

/// The model inside the device picking among commits, where the platform has one (Apple
/// Intelligence on an iPhone, an iPad or a Mac). It is the same model that tells turns in short,
/// handed to `NeuralGistDesk.useDevice`, so it is installed once and paced by the same rules.
public protocol ShippedDeviceReader: NeuralGistDeviceModel {
    /// The commits the ask numbers, read by the device's own model: the same words a person's own
    /// model is given, answered in the same shape and checked the same way (`ShippedAsk.read`).
    /// Nil when it wrote nothing that could be read.
    func pick(_ ask: ShippedAsk) async -> ShippedAsk.Verdict?
}

/// Whether the person's model may put the commit they mean first. On unless turned off, and it
/// changes nothing until a model is filed: the switch is the person's way to say never.
public enum ShippedSetting {
    public static let key = "tailscode.shipped.rank"
    static let offerKey = "tailscode.shipped.offer"
    public static var didChange: Notification.Name { ImageGenStore.didChange }

    public static var isOn: Bool { UserDefaults.standard.string(forKey: key) != "off" }

    public static func set(_ on: Bool) {
        UserDefaults.standard.set(on ? "on" : "off", forKey: key)
        StoreNotice.post(didChange)
    }

    /// The person said not now to the offer: it is not made again.
    public static var offerDeclined: Bool {
        UserDefaults.standard.string(forKey: offerKey) == "declined"
    }

    public static func declineOffer() {
        UserDefaults.standard.set("declined", forKey: offerKey)
    }

    static let inviteKey = "tailscode.shipped.invite"

    /// The person said not now to setting up a model of their own from the search: it is not
    /// asked again there. The Your model page still is where one is set up.
    public static var inviteDeclined: Bool {
        UserDefaults.standard.string(forKey: inviteKey) == "declined"
    }

    public static func declineInvite() {
        UserDefaults.standard.set("declined", forKey: inviteKey)
        StoreNotice.post(didChange)
    }
}
