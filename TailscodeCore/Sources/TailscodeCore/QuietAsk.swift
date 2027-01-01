import Foundation

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

/// Asking a model that can think first to write at once instead, which every ask of the person's own
/// model does: thinking spends the tokens the answer was given, and what comes back is empty.
///
/// No one word says it to every server. Ollama thinks at any `reasoning_effort` but `none`, a chat
/// template on vLLM may take `low` at the least and refuse the ask for `none`, and a strict server may
/// not know the field. So `none` goes first, a refusal of it is answered with the next word, and what
/// a model took is remembered for as long as the app runs. A model that would not take `none` thinks
/// whatever it is told, so its answer is given `thinkingRoom` on top of what the ask allowed.
public enum QuietAsk {
    private enum Step: Int {
        case none
        case low
        case unsaid

        var next: Step? { Step(rawValue: rawValue + 1) }
    }

    private static let effort = "reasoning_effort"
    private static let limit = "max_tokens"
    /// Tokens for the thoughts of a model that cannot be told not to have them. The answer still ends
    /// where it ends.
    static let thinkingRoom = 2_000
    private static let lock = NSLock()
    nonisolated(unsafe) private static var learned: [String: Step] = [:]

    /// The fields every ask carries.
    static var fields: [String: Any] {
        ["chat_template_kwargs": ["enable_thinking": false], effort: "none"]
    }

    /// An ask's body with the quiet fields in it. Its keys are sorted because a server that holds an answer to a
    /// shape has the model write the fields in the order they are listed, which must not change from one launch to
    /// the next.
    static func body(_ fields: [String: Any]) -> Data {
        (try? JSONSerialization.data(
            withJSONObject: fields.merging(Self.fields) { asked, _ in asked }, options: .sortedKeys)) ?? Data()
    }

    /// The `response_format` that holds an answer to an object of exactly these properties, which a small model
    /// needs to answer in the shape it was asked for every time.
    static func held(to properties: [String: Any]) -> [String: Any] {
        ["type": "json_schema", "json_schema": ["name": "answer", "strict": true, "schema": object(properties)] as [String: Any]]
    }

    /// An object of exactly these properties, every one of them there.
    static func object(_ properties: [String: Any]) -> [String: Any] {
        ["type": "object", "properties": properties, "required": properties.keys.sorted(), "additionalProperties": false]
    }

    /// Sends an ask the way its model is known to take it, and again one word louder each time the
    /// server refuses the word.
    public static func data(for request: URLRequest, session: URLSession) async throws -> (data: Data, status: Int?) {
        var request = adapted(request)
        while true {
            let (data, response) = try await session.data(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode
            guard let status, !(200..<300).contains(status), let louder = louder(request, refused: data) else {
                return (data, status)
            }
            request = louder
        }
    }

    /// The ask with the word its model took last time.
    static func adapted(_ request: URLRequest) -> URLRequest {
        guard let (body, key) = read(request), body[effort] as? String == "none",
            let step = lock.withLock({ learned[key] })
        else { return request }
        return rewritten(request, body, as: step)
    }

    /// The ask with the next word, which is remembered for its model. Nil when the refusal is about
    /// something else or there is no word left to drop.
    static func louder(_ request: URLRequest, refused data: Data) -> URLRequest? {
        guard says(data), let (body, key) = read(request), let word = body[effort] as? String,
            let next = (word == "none" ? Step.none : .low).next
        else { return nil }
        lock.withLock { learned[key] = next }
        return rewritten(request, body, as: next)
    }

    /// Whether an error body is a server refusing how hard it was asked to think.
    static func says(_ data: Data) -> Bool {
        guard !NeuralGistTooLong.says(data) else { return false }
        let text = String(decoding: data.prefix(2_000), as: UTF8.self).lowercased()
        return text.contains("reasoning") || text.contains("support thinking")
    }

    /// For a check: as if no model had been asked yet.
    static func forget() { lock.withLock { learned.removeAll() } }

    private static func read(_ request: URLRequest) -> (body: [String: Any], key: String)? {
        guard let data = request.httpBody,
            let body = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any], let url = request.url
        else { return nil }
        return (body, url.absoluteString + "|" + (body["model"] as? String ?? ""))
    }

    private static func rewritten(_ request: URLRequest, _ body: [String: Any], as step: Step) -> URLRequest {
        var body = body
        if step != .none, body[effort] as? String == "none", let allowed = (body[limit] as? NSNumber)?.intValue {
            body[limit] = allowed + thinkingRoom
        }
        switch step {
        case .none: body[effort] = "none"
        case .low: body[effort] = "low"
        case .unsaid: body[effort] = nil
        }
        var request = request
        request.httpBody = try? JSONSerialization.data(withJSONObject: body)
        return request
    }
}
