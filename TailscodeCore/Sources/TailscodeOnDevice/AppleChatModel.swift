#if canImport(FoundationModels)
import Foundation
import FoundationModels
import TailscodeCore

/// Apple's on-device model as a chat asks it (``DeviceChat``). The model runs in a system process
/// Apple Intelligence's own features share, so nothing it holds is charged to the app, and each
/// answer is a session of its own made from the turns the desk chose: a conversation is remembered
/// by the app, never by the system.
@available(iOS 26.0, macOS 26.0, *)
public final class AppleChatModel: DeviceChatModel, @unchecked Sendable {
    /// The tokens a picture is taken to be where the system cannot count one.
    static let pictureTokens = 1_200
    /// What wraps a turn beside its words.
    static let turnTokens = 8

    private let lock = NSLock()
    private var standing = DeviceChatReadiness.missing
    private var context = AppleGistModel.assumedContext
    private var sees = false
    private var reading = false

    public init() { refresh() }

    public var readiness: DeviceChatReadiness { lock.withLock { standing } }
    public var window: Int { lock.withLock { context } }
    public var seesPictures: Bool { lock.withLock { sees } }

    /// Reads whether the model can answer, away from the caller's thread, where asking the system
    /// has taken a third of a second. The person may have switched Apple Intelligence on or off
    /// while the app was behind, so a client reads it again on its return.
    public func refresh() {
        let start = lock.withLock { () -> Bool in
            guard !reading else { return false }
            reading = true
            return true
        }
        guard start else { return }
        Task.detached(priority: .utility) { [self] in
            let model = SystemLanguageModel.default
            let now = Self.readiness(of: model)
            let size = AppleGistModel.contextSize(model)
            var pictures = false
            if #available(iOS 27.0, macOS 27.0, *) { pictures = model.capabilities.contains(.vision) }
            let changed = lock.withLock { () -> Bool in
                defer {
                    standing = now
                    context = size
                    sees = pictures
                    reading = false
                }
                return standing != now || context != size || sees != pictures
            }
            if changed { DeviceChatDesk.shared.announce() }
        }
    }

    private static func readiness(of model: SystemLanguageModel) -> DeviceChatReadiness {
        switch model.availability {
        case .available:
            let language = Locale(identifier: Bundle.main.preferredLocalizations.first ?? "en")
            return model.supportsLocale(language) ? .ready : .missing
        case .unavailable(.appleIntelligenceNotEnabled): return .off
        case .unavailable(.modelNotReady): return .fetching
        case .unavailable: return .missing
        }
    }

    public func weight(of turn: DeviceChatTurn) async -> Int {
        let words = await AppleGistModel.tokens(turn.text, model: .default)
        return words + turn.pictures.count * Self.pictureTokens + Self.turnTokens
    }

    public func weight(of instructions: String, tools: [DeviceChatTool]) async -> Int {
        let model = SystemLanguageModel.default
        let words = await AppleGistModel.tokens(instructions, model: model)
        guard !tools.isEmpty else { return words }
        let offered = tools.map { AppleChatTool($0) { _ in } }
        if #available(iOS 26.4, macOS 26.4, *), let counted = try? await model.tokenCount(for: offered) {
            return words + counted
        }
        return words + tools.count * 120
    }

    public func answer(_ ask: DeviceChatAsk) -> AsyncThrowingStream<DeviceChatPiece, any Error> {
        AsyncThrowingStream { continuation in
            let task = Task.detached(priority: .userInitiated) {
                do {
                    try await Self.write(ask) { continuation.yield($0) }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error is CancellationError ? error : Self.failure(error))
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    /// Writes the answer. A model that wants to look up more than it may is stopped there and begins
    /// the answer anew without tools, from what was found: told in words it would ask on until its
    /// window is full, which took two minutes and ended in an error.
    private static func write(_ ask: DeviceChatAsk, say: @escaping @Sendable (DeviceChatPiece) -> Void) async throws {
        guard let last = ask.turns.last else { return }
        let tools = ask.tools.map { AppleChatTool($0, say: say) }
        let session = session(ask.instructions, tools: tools, turns: ask.turns)
        do {
            try await stream(session, last, ask, say)
            report([session], say)
        } catch let error as LanguageModelSession.ToolCallError where error.underlyingError is AppleChatTool.Spent {
            try Task.checkCancellation()
            let (instructions, turn) = await ask.closing()
            let closing = Self.session(instructions, tools: [], turns: ask.turns)
            try await stream(closing, turn, ask, say)
            report([session, closing], say)
        }
    }

    private static func session(
        _ instructions: String, tools: [AppleChatTool], turns: [DeviceChatTurn]
    ) -> LanguageModelSession {
        LanguageModelSession(
            model: .default, tools: tools, transcript: transcript(instructions, tools: tools, turns: turns.dropLast()))
    }

    private static func stream(
        _ session: LanguageModelSession, _ turn: DeviceChatTurn, _ ask: DeviceChatAsk,
        _ say: @Sendable (DeviceChatPiece) -> Void
    ) async throws {
        let options = GenerationOptions(temperature: 0.4, maximumResponseTokens: ask.answerTokens)
        var written = ""
        for try await piece in session.streamResponse(to: prompt(turn), options: options) {
            try Task.checkCancellation()
            written = piece.content
            say(.answer(DeviceChatMarks.plain(written, isWhole: false)))
        }
        say(.answer(DeviceChatMarks.plain(written)))
    }

    private static func report(_ sessions: [LanguageModelSession], _ say: @Sendable (DeviceChatPiece) -> Void) {
        guard #available(iOS 27.0, macOS 27.0, *) else { return }
        say(
            .usage(
                read: sessions.reduce(0) { $0 + $1.usage.input.totalTokenCount },
                written: sessions.reduce(0) { $0 + $1.usage.output.totalTokenCount }))
    }

    private static func transcript(
        _ instructions: String, tools: [AppleChatTool], turns: ArraySlice<DeviceChatTurn>
    ) -> Transcript {
        var entries: [Transcript.Entry] = [
            .instructions(
                Transcript.Instructions(
                    segments: [.text(.init(content: instructions))],
                    toolDefinitions: tools.map { Transcript.ToolDefinition(tool: $0) }))
        ]
        for turn in turns {
            switch turn.speaker {
            case .person: entries.append(.prompt(Transcript.Prompt(segments: segments(turn))))
            case .model:
                entries.append(
                    .response(Transcript.Response(assetIDs: [], segments: [.text(.init(content: turn.text))])))
            }
        }
        return Transcript(entries: entries)
    }

    private static func segments(_ turn: DeviceChatTurn) -> [Transcript.Segment] {
        var segments: [Transcript.Segment] = [.text(.init(content: turn.text))]
        if #available(iOS 27.0, macOS 27.0, *) {
            segments += readable(turn.pictures).map {
                .attachment(.init(content: .image(.init(imageURL: $0))))
            }
        }
        return segments
    }

    private static func prompt(_ turn: DeviceChatTurn) -> Prompt {
        if #available(iOS 27.0, macOS 27.0, *), !turn.pictures.isEmpty {
            return Prompt {
                turn.text
                for picture in readable(turn.pictures) { Attachment(imageURL: picture) }
            }
        }
        return Prompt(turn.text)
    }

    /// The pictures still on disk: one that has gone is left out rather than ending the answer.
    private static func readable(_ pictures: [URL]) -> [URL] {
        pictures.filter { FileManager.default.isReadableFile(atPath: $0.path) }
    }

    public func title(for words: String) async -> String? {
        let session = LanguageModelSession(
            model: .default,
            instructions: """
                You label messages for a list. Reply with the message's topic as a heading of two to five words, in \
                the language of the message, and nothing else. Do not answer the message.
                Message: "how do i undo my last git commit without losing the changes" Heading: Undo last Git commit
                Message: "what's everyone working on" Heading: Who works on what
                """)
        let options = GenerationOptions(samplingMode: .greedy, maximumResponseTokens: 24)
        guard
            let answer = try? await session.respond(
                to: "Message: \"\(words.prefix(600))\" Heading:", options: options)
        else { return nil }
        return Self.heading(DeviceChatMarks.plain(answer.content))
    }

    /// The heading a model wrote, or nothing when it wrote something that is none.
    static func heading(_ written: String) -> String? {
        let line = written.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
        let clean = line.replacingOccurrences(of: "Heading:", with: "")
            .trimmingCharacters(in: CharacterSet(charactersIn: " \"“”'.#*"))
        let words = clean.split(separator: " ").count
        guard !clean.isEmpty, clean.count <= 60, words <= 8, clean.lowercased() != "unknown" else { return nil }
        return clean
    }

    /// The system's word for why there is no answer, as the desk's.
    static func failure(_ error: any Error) -> DeviceChatFailure {
        if let known = error as? DeviceChatFailure { return known }
        if #available(iOS 27.0, macOS 27.0, *), let error = error as? LanguageModelError {
            switch error {
            case .contextSizeExceeded: return .tooLong
            case .guardrailViolation, .refusal: return .refused
            case .unsupportedLanguageOrLocale: return .language
            case .rateLimited: return .heldBack
            default: return .broken(error.localizedDescription)
            }
        }
        return older(error)
    }

    /// The same words as systems before 27 say them.
    private static func older(_ error: any Error) -> DeviceChatFailure {
        guard let error = error as? LanguageModelSession.GenerationError else {
            return .broken(error.localizedDescription)
        }
        switch error {
        case .exceededContextWindowSize: return .tooLong
        case .guardrailViolation, .refusal: return .refused
        case .unsupportedLanguageOrLocale: return .language
        case .rateLimited, .concurrentRequests: return .heldBack
        case .assetsUnavailable: return .notReady
        default: return .broken(error.localizedDescription)
        }
    }
}

/// Something the model may look up, as the framework calls it. It says when it starts and ends, so
/// the chat shows what was read for an answer.
@available(iOS 26.0, macOS 26.0, *)
struct AppleChatTool: Tool {
    typealias Arguments = GeneratedContent

    /// Ends the model's turn, because it may look up no more.
    struct Spent: Error {}

    let tool: DeviceChatTool
    let say: @Sendable (DeviceChatPiece) -> Void

    init(_ tool: DeviceChatTool, say: @escaping @Sendable (DeviceChatPiece) -> Void) {
        self.tool = tool
        self.say = say
    }

    var name: String { tool.name }
    var description: String { tool.purpose }

    var parameters: GenerationSchema {
        GenerationSchema(
            type: GeneratedContent.self,
            properties: [.init(name: tool.argument, description: tool.argumentPurpose, type: String.self)])
    }

    func call(arguments: GeneratedContent) async throws -> String {
        let words = DeviceChatMarks.plain((try? arguments.value(String.self, forProperty: tool.argument)) ?? "")
        switch await tool.leave(words) {
        case .granted: break
        case .held(let already): return already
        case .spent: throw Spent()
        }
        let id = UUID().uuidString
        say(.toolStarted(id: id, seeks: tool.seeks(words)))
        let output = await tool.run(words)
        say(.toolEnded(id: id, output: output))
        return output
    }
}
#endif
