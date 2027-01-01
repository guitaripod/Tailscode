import Foundation

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

/// A small language model on the same tailnet, asked to turn three words into the paragraph this
/// image model was trained behind.
///
/// Qwen-Image-2.1 never saw short prompts: a rewriter expanded every ask into one long description
/// of the finished frame, and that is what reached the transformer. The studio can teach that
/// shape (``ImageGenBrief``) but a person who types "cat astronaut" wants the picture, not a
/// lesson — so if the machine that paints also serves an OpenAI-shaped chat endpoint, the studio
/// borrows it for a second and writes the paragraph itself.
///
/// Anything OpenAI-shaped answers: Ollama, llama-swap, llama.cpp's own server, LM Studio, vLLM.
public struct ImageGenHelper: Sendable, Equatable, Codable {
    /// Base address of the OpenAI-shaped API, e.g. `http://127.0.0.1:8081`.
    public var address: String
    /// Which model answers. The endpoint's own name for it, as `/v1/models` lists it.
    public var model: String
    /// What the endpoint calls the model for a person, when it has a better name than the id —
    /// llama-swap lists "Qwen 3.8 27B · NVFP4" beside `qwen38-nvfp4`. Nil where the id is the name.
    public var label: String?
    /// Whether the studio may use it. A helper is remembered even while it is off, so turning it
    /// back on costs no setup.
    public var enabled: Bool
    /// Whether a person picked this one from the list, as opposed to the studio filing the best
    /// it found. A found helper is replaced by a better find; a chosen one is kept until the
    /// person chooses again. Nil on a record written before the distinction existed.
    public var chosenByHand: Bool?

    public init(
        address: String, model: String, label: String? = nil, enabled: Bool = true,
        chosenByHand: Bool? = nil
    ) {
        self.address = address.hasSuffix("/") ? String(address.dropLast()) : address
        self.model = model
        self.label = label
        self.enabled = enabled
        self.chosenByHand = chosenByHand
    }

    public var isChosenByHand: Bool { chosenByHand == true }

    /// Which model this is, whatever it is called, whoever chose it and what it is switched on for.
    public var identity: String { address + "|" + model }

    public var host: String { URLComponents(string: address)?.host ?? address }

    public var displayHost: String {
        if isOnDevice { return BriefDevice.model?.place ?? NeuralGistDeviceWords.appleIntelligence }
        guard let parts = URLComponents(string: address), let host = parts.host else {
            return address
        }
        guard let port = parts.port else { return host }
        return "\(host):\(port)"
    }

    /// The model as a person would say it: the display name's first segment where the endpoint
    /// gave one, else the id up to its tag.
    public var name: String {
        if let label, let first = label.split(separator: "·").first {
            let trimmed = first.trimmingCharacters(in: .whitespaces)
            if !trimmed.isEmpty { return trimmed }
        }
        return model.split(separator: ":").first.map(String.init) ?? model
    }

    /// What the chip says: the model, short enough to sit beside the other decisions.
    public var chip: String {
        let name = self.name
        return name.count > 18 ? String(name.prefix(16)) + "…" : name
    }
}

/// One rewrite, asked and read back. The failure cases are all sentences rather than codes,
/// because this runs behind a chip and whatever goes wrong has to fit beside it.
public struct ImageGenEnhancer: Sendable {
    public enum Failure: Error, Sendable, Equatable {
        case unreachable
        case refused(String)
        case unreadable
        case cancelled

        public var reason: String {
            switch self {
            case .unreachable: return Localized.text("The prompt helper is not answering")
            case .refused(let detail): return detail
            case .unreadable:
                return Localized.text("The prompt helper answered with something unreadable")
            case .cancelled: return Localized.text("Rewrite stopped")
            }
        }
    }

    public let helper: ImageGenHelper
    private let session: URLSession

    public init(helper: ImageGenHelper, session: URLSession = .shared) {
        self.helper = helper
        self.session = session
    }

    /// The rules the helper writes to, which are Qwen's own cut to one turn. They live beside
    /// ``ImageGenBrief`` so the studio teaches exactly what the helper writes.
    public static var systemPrompt: String { ImageGenBrief.expansionSystem }

    /// Rewrites one brief and hands back the whole answer at once: the paragraph and the shape
    /// it wants, which is a suggestion the caller may take or leave.
    public func enhance(
        _ brief: String, context: ImageGenRewriteContext = ImageGenRewriteContext()
    ) async throws -> (prompt: String, aspect: ImageGenAspect?) {
        try await stream(brief, context: context, onText: { _ in })
    }

    /// Rewrites one brief and reports the paragraph as it is written. `onText` is handed the
    /// whole paragraph so far, decoded out of the JSON the model is streaming, each time a
    /// token lands; the return value is the finished reading, shape included.
    public func stream(
        _ brief: String, context: ImageGenRewriteContext = ImageGenRewriteContext(),
        onText: @escaping @Sendable (String) -> Void
    ) async throws -> (prompt: String, aspect: ImageGenAspect?) {
        let trimmed = brief.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw Failure.unreadable }
        return try await stream(ImageGenRewriteAsk(brief: trimmed, context: context), onText: onText)
    }

    /// The same stream for any ask that answers in the expansion's JSON — the image brief and
    /// the video brief share the reader, and differ only in what they tell the model.
    public func stream(
        _ ask: ImageGenRewriteAsk, onText: @escaping @Sendable (String) -> Void
    ) async throws -> (prompt: String, aspect: ImageGenAspect?) {
        if helper.isOnDevice { return try await writeOnDevice(ask, onText: onText) }
        guard let url = URL(string: helper.address + "/v1/chat/completions") else {
            throw Failure.unreachable
        }
        let body: [String: Any] = [
            "model": helper.model,
            "messages": [
                ["role": "system", "content": ask.system],
                ["role": "user", "content": ask.user],
            ],
            "temperature": 0.7,
            "max_tokens": 1600,
            "stream": true,
        ]
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 180
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        request.httpBody = QuietAsk.body(body)
        var answer = ""
        var shown = ""
        for try await piece in ChatCompletionStream.open(request, session: session) {
            answer += piece
            let partial = ImageGenBrief.partialExpansion(answer)
            if partial != shown {
                shown = partial
                onText(partial)
            }
        }
        guard let read = ImageGenBrief.readExpansion(answer) else {
            let plain = ImageGenBrief.stripThinking(answer)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !plain.hasPrefix("{"), ImageGenBrief.words(in: plain) >= ImageGenBrief.thinWordCount else {
                throw Failure.unreadable
            }
            return (plain, nil)
        }
        return read
    }

    /// The same from the model inside this device, which is asked in its own way and never over a network.
    private func writeOnDevice(
        _ ask: ImageGenRewriteAsk, onText: @escaping @Sendable (String) -> Void
    ) async throws -> (prompt: String, aspect: ImageGenAspect?) {
        guard let model = BriefDevice.model, let brief = ask.device else { throw Failure.unreachable }
        do {
            return try await DeviceBriefWriter(model: model).write(brief, onText: onText)
        } catch let failure as BriefDeviceFailure {
            throw Failure.refused(failure.reason)
        } catch is CancellationError {
            throw Failure.cancelled
        } catch {
            throw Failure.refused(BriefDeviceFailure.silent.reason)
        }
    }
}

/// One question to the helper: the rules it writes to and the brief with everything around it.
/// The image studio and the video forge each compose their own, and the same enhancer streams
/// either, because both answer in the same one-line JSON.
public struct ImageGenRewriteAsk: Sendable, Equatable {
    public let system: String
    public let user: String
    /// What the person asked to change, when the ask is a revision of a paragraph already
    /// written; carried so the card can say so.
    public let instruction: String?
    /// The same question for the model inside the device.
    public let device: DeviceBrief?

    public init(system: String, user: String, instruction: String? = nil, device: DeviceBrief? = nil) {
        self.system = system
        self.user = user
        self.instruction = instruction
        self.device = device
    }

    public init(brief: String, context: ImageGenRewriteContext) {
        self.init(
            system: ImageGenBrief.expansionSystem,
            user: ImageGenBrief.expansionAsk(brief, context: context),
            instruction: context.instruction, device: DeviceBrief(brief: brief, context: context))
    }
}

/// What the helper is told beside the brief: which engine paints, whether the shape is already
/// decided, how many pictures the words address, what to keep out of the frame, and — for a
/// second pass — what to change about the paragraph it wrote last time.
public struct ImageGenRewriteContext: Sendable, Equatable {
    public var engine: ImageGenEngine
    /// The shape the person chose by hand, which the helper must keep. Nil lets it choose.
    public var aspect: ImageGenAspect?
    public var referenceCount: Int
    public var negative: String
    /// What to change, when the person is asking for a revision rather than a first draft.
    public var instruction: String?
    /// The paragraph a revision starts from.
    public var previous: String?

    public init(
        engine: ImageGenEngine = .quality, aspect: ImageGenAspect? = nil, referenceCount: Int = 0,
        negative: String = "", instruction: String? = nil, previous: String? = nil
    ) {
        self.engine = engine
        self.aspect = aspect
        self.referenceCount = referenceCount
        self.negative = negative
        self.instruction = instruction
        self.previous = previous
    }

    public var isRevision: Bool {
        guard let instruction, let previous else { return false }
        return !instruction.trimmingCharacters(in: .whitespaces).isEmpty
            && !previous.trimmingCharacters(in: .whitespaces).isEmpty
    }
}

/// The streamed half of an OpenAI-shaped chat completion, read as it arrives. A delegate rather
/// than `URLSession.bytes`, because the delegate road is the one every Foundation has. An
/// endpoint that ignores `stream` and answers whole is read whole at the end, so a server that
/// never learned to stream still answers.
final class ChatCompletionStream: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    private let continuation: AsyncThrowingStream<String, Error>.Continuation
    private let onUsage: (@Sendable (Int) -> Void)?
    private let onWriting: (@Sendable () -> Void)?
    private let running = Running()
    private let lock = NSLock()
    private var status: Int?
    private var streaming = false
    private var pending = Data()
    private var whole = Data()
    private var finished = false

    private init(
        continuation: AsyncThrowingStream<String, Error>.Continuation, onUsage: (@Sendable (Int) -> Void)?,
        onWriting: (@Sendable () -> Void)?
    ) {
        self.continuation = continuation
        self.onUsage = onUsage
        self.onWriting = onWriting
    }

    /// `onUsage` is handed the completion's token count when the server reports one, which it does
    /// in a last chunk when asked with `stream_options.include_usage`. `onWriting` is called for every
    /// piece of writing, a thought the stream leaves out among them, since that count has them in it.
    static func open(
        _ request: URLRequest, session base: URLSession, onUsage: (@Sendable (Int) -> Void)? = nil,
        onWriting: (@Sendable () -> Void)? = nil
    ) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { continuation in
            let reader = ChatCompletionStream(continuation: continuation, onUsage: onUsage, onWriting: onWriting)
            let session = URLSession(
                configuration: base.configuration, delegate: reader, delegateQueue: nil)
            continuation.onTermination = { _ in
                reader.running.stop()
                session.finishTasksAndInvalidate()
            }
            reader.running.start(QuietAsk.adapted(request), on: session)
        }
    }

    /// The request that is out, which a stream that ends cancels whichever it is.
    private final class Running: @unchecked Sendable {
        private let lock = NSLock()
        private var task: URLSessionTask?
        private var asked: URLRequest?
        private var stopped = false

        var request: URLRequest? { lock.withLock { asked } }

        func start(_ request: URLRequest, on session: URLSession) {
            let next = session.dataTask(with: request)
            let goes = lock.withLock { () -> Bool in
                task = next
                asked = request
                return !stopped
            }
            if goes { next.resume() } else { next.cancel() }
        }

        func stop() {
            let held = lock.withLock { () -> URLSessionTask? in
                stopped = true
                return task
            }
            held?.cancel()
        }
    }

    func urlSession(
        _ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
        completionHandler: @escaping (URLSession.ResponseDisposition) -> Void
    ) {
        lock.lock()
        let http = response as? HTTPURLResponse
        status = http?.statusCode
        let type = (http?.value(forHTTPHeaderField: "Content-Type") ?? "").lowercased()
        streaming = type.contains("text/event-stream")
        lock.unlock()
        completionHandler(.allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        lock.lock()
        defer { lock.unlock() }
        guard status == 200, streaming else {
            whole.append(data)
            return
        }
        pending.append(data)
        while let newline = pending.firstIndex(of: 0x0A) {
            let line = pending[pending.startIndex..<newline]
            pending.removeSubrange(pending.startIndex...newline)
            handle(line: String(decoding: line, as: UTF8.self))
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        lock.lock()
        defer { lock.unlock() }
        guard !finished else { return }
        if error == nil, status != 200, let asked = running.request,
            let louder = QuietAsk.louder(asked, refused: whole)
        {
            whole = Data()
            running.start(louder, on: session)
            return
        }
        finished = true
        if let error {
            let cancelled = (error as NSError).code == NSURLErrorCancelled
            continuation.finish(
                throwing: cancelled
                    ? ImageGenEnhancer.Failure.cancelled : ImageGenEnhancer.Failure.unreachable)
            return
        }
        guard status == 200 else {
            let detail = (try? JSONSerialization.jsonObject(with: whole)) as? [String: Any]
            let message = (detail?["error"] as? [String: Any])?["message"] as? String
            continuation.finish(
                throwing: ImageGenEnhancer.Failure.refused(
                    message ?? Localized.text("The prompt helper refused the request")))
            return
        }
        if !streaming {
            if let text = Self.wholeContent(whole) {
                continuation.yield(text)
                continuation.finish()
            } else {
                continuation.finish(throwing: ImageGenEnhancer.Failure.unreadable)
            }
            return
        }
        if !pending.isEmpty { handle(line: String(decoding: pending, as: UTF8.self)) }
        continuation.finish()
    }

    private func handle(line raw: String) {
        let line = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard line.hasPrefix("data:") else { return }
        let payload = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
        guard payload != "[DONE]", !payload.isEmpty else { return }
        guard let data = payload.data(using: .utf8),
            let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return }
        if let tokens = ((object["usage"] as? [String: Any])?["completion_tokens"] as? NSNumber)?.intValue {
            onUsage?(tokens)
        }
        guard let choices = object["choices"] as? [[String: Any]],
            let delta = choices.first?["delta"] as? [String: Any]
        else { return }
        if ["content", "reasoning", "reasoning_content"].contains(where: { (delta[$0] as? String)?.isEmpty == false }) {
            onWriting?()
        }
        guard let content = delta["content"] as? String, !content.isEmpty else { return }
        continuation.yield(content)
    }

    private static func wholeContent(_ data: Data) -> String? {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let choices = object["choices"] as? [[String: Any]],
            let message = choices.first?["message"] as? [String: Any],
            let text = message["content"] as? String
        else { return nil }
        return text
    }
}
