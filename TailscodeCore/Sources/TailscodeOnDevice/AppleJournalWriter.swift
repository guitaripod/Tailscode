#if canImport(FoundationModels)
import Foundation
import FoundationModels
import TailscodeCore

/// Apple's on-device model writing the Journal, a short sentence at a time, each one shown as it
/// is written. Every ask is a session of its own with a few hundred tokens in it, so it fits the
/// smallest context any device's model has and nothing said about one chat reaches the next.
///
/// Guided generation holds each answer to its shape: a piece is one of eight sorts of work and a
/// sentence, in that order, so a row has its sign before its first word. The products a page is
/// about are read by the model Apple trained for tagging. A sentence the guided model's guardrails
/// stop is asked for once more as plain text, where Apple allows a summary of what is already there.
@available(iOS 26.0, macOS 26.0, *)
public final class AppleJournalWriter: JournalWriter, @unchecked Sendable {
    /// A sentence of twenty-eight words took at most sixty; other languages take twice that.
    static let answerTokens = 160

    public let name: String
    public let place: String
    private let model: AppleGistModel
    private let lock = NSLock()
    private var standing: JournalSilence? = .missing
    private var reading = false
    private var warmed: (rules: String, session: LanguageModelSession)?
    private var watch: (any NSObjectProtocol)?

    /// - Parameter model: the one that knows whether the app is in front and the device is cool.
    public init(model: AppleGistModel) {
        self.model = model
        name = model.name
        place = model.place
        watch = NotificationCenter.default.addObserver(forName: NeuralGistDesk.didChange, object: nil, queue: nil) { note in
            if note.object == nil { StoreNotice.post(JournalDesk.didChange) }
        }
        refresh()
    }

    deinit { if let watch { NotificationCenter.default.removeObserver(watch) } }

    public var silence: JournalSilence? {
        if let standing = lock.withLock({ standing }) { return standing }
        if ProcessInfo.processInfo.isLowPowerModeEnabled { return .lowPower }
        guard model.isInFront else { return .behind }
        return model.isTooHot ? .hot : nil
    }

    public var language: String? {
        let code = Bundle.main.preferredLocalizations.first ?? "en"
        guard !code.hasPrefix("en") else { return nil }
        return Locale(identifier: "en").localizedString(forIdentifier: code)
    }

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
            let now = Self.standing(of: .default)
            let changed = lock.withLock { () -> Bool in
                defer {
                    standing = now
                    reading = false
                }
                return standing != now
            }
            if changed { StoreNotice.post(JournalDesk.didChange) }
        }
    }

    private static func standing(of model: SystemLanguageModel) -> JournalSilence? {
        switch model.availability {
        case .available:
            let language = Locale(identifier: Bundle.main.preferredLocalizations.first ?? "en")
            return model.supportsLocale(language) ? nil : .foreign
        case .unavailable(.appleIntelligenceNotEnabled): return .off
        case .unavailable(.modelNotReady): return .fetching
        case .unavailable: return .missing
        }
    }

    public func warm(_ rules: String) {
        guard lock.withLock({ warmed?.rules }) != rules else { return }
        let session = LanguageModelSession(model: .default, instructions: rules)
        session.prewarm()
        lock.withLock { warmed = (rules, session) }
    }

    /// The session that has read these rules already, or a new one.
    private func session(_ rules: String) -> LanguageModelSession {
        let ready = lock.withLock { () -> LanguageModelSession? in
            defer { warmed = nil }
            return warmed?.rules == rules ? warmed?.session : nil
        }
        return ready ?? LanguageModelSession(model: .default, instructions: rules)
    }

    public func write(_ ask: JournalAsk) -> AsyncThrowingStream<JournalStroke, any Error> {
        AsyncThrowingStream { continuation in
            let task = Task.detached(priority: .userInitiated) { [self] in
                do {
                    try await stream(ask) { continuation.yield($0) }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error is CancellationError ? error : Self.failure(error))
                }
            }
            let limit = Task.detached {
                try await Task.sleep(for: .seconds(NeuralGistDevicePolicy.longest))
                continuation.finish(throwing: JournalFailure.broken("no answer in time"))
            }
            continuation.onTermination = { _ in
                task.cancel()
                limit.cancel()
            }
        }
    }

    private func stream(_ ask: JournalAsk, say: @Sendable (JournalStroke) -> Void) async throws {
        let options = GenerationOptions(samplingMode: .greedy, maximumResponseTokens: Self.answerTokens)
        let session: LanguageModelSession
        switch ask.part {
        case .piece:
            session = self.session(ask.rules)
            do {
                for try await piece in session.streamResponse(to: ask.evidence, generating: PieceWords.self, options: options) {
                    if let kind = piece.content.kind.flatMap({ JournalKind(rawValue: $0.rawValue) }) { say(.kind(kind)) }
                    if let line = piece.content.line { say(.text(DeviceChatMarks.plain(line, isWhole: false))) }
                }
            } catch let error where Self.failure(error) == .refused {
                try await plainly(ask, options, say)
            }
        case .headline:
            session = self.session(ask.rules)
            for try await piece in session.streamResponse(to: ask.evidence, generating: HeadlineWords.self, options: options) {
                if let text = piece.content.headline { say(.text(DeviceChatMarks.plain(text, isWhole: false))) }
            }
        case .lede:
            session = self.session(ask.rules)
            for try await piece in session.streamResponse(to: ask.evidence, generating: LedeWords.self, options: options) {
                if let text = piece.content.sentence { say(.text(DeviceChatMarks.plain(text, isWhole: false))) }
            }
        case .names:
            session = LanguageModelSession(model: SystemLanguageModel(useCase: .contentTagging))
            for try await piece in session.streamResponse(to: ask.evidence, generating: NameWords.self, options: options) {
                if let names = piece.content.names { say(.names(names)) }
            }
        }
        if #available(iOS 27.0, macOS 27.0, *) {
            say(.usage(read: session.usage.input.totalTokenCount, written: session.usage.output.totalTokenCount))
        }
    }

    /// The same sentence without a shape around it, which the system lets summarise words it would
    /// not write by itself: a commit that names an exploit is still a commit.
    private func plainly(
        _ ask: JournalAsk, _ options: GenerationOptions, _ say: @Sendable (JournalStroke) -> Void
    ) async throws {
        let model = SystemLanguageModel(guardrails: .permissiveContentTransformations)
        let session = LanguageModelSession(model: model, instructions: ask.rules)
        for try await piece in session.streamResponse(to: ask.evidence, options: options) {
            say(.text(DeviceChatMarks.plain(piece.content, isWhole: false)))
        }
    }

    static func failure(_ error: any Error) -> JournalFailure {
        if let known = error as? JournalFailure { return known }
        switch AppleChatModel.failure(error) {
        case .refused, .tooLong, .language: return .refused
        case .heldBack: return .heldBack
        case .notReady: return .unavailable
        case .broken(let words): return .broken(words)
        }
    }
}

@available(iOS 26.0, macOS 26.0, *)
@Generable
enum WorkSort: String {
    case feature, repair, design, speed, writing, release, upkeep, research
}

@available(iOS 26.0, macOS 26.0, *)
@Generable
struct PieceWords {
    @Guide(
        description: """
            The sort of work it was: feature is something new, repair is something that was broken, design is how it \
            looks, speed is how fast it runs, writing is words and pages, release is getting a version out, upkeep is \
            tidying, research is finding out
            """)
    var kind: WorkSort
    @Guide(description: "The main result in one plain sentence of at most fourteen words, past tense")
    var line: String
}

@available(iOS 26.0, macOS 26.0, *)
@Generable
struct HeadlineWords {
    @Guide(
        description: """
            A complete short sentence of four to nine words with a subject and a verb in the present tense, no full stop \
            and no colon
            """)
    var headline: String
}

@available(iOS 26.0, macOS 26.0, *)
@Generable
struct LedeWords {
    @Guide(description: "One flowing sentence of at most twenty-eight words that joins the results")
    var sentence: String
}

@available(iOS 26.0, macOS 26.0, *)
@Generable
struct NameWords {
    @Guide(
        description: "Names of the features and products worked on, one to three words each, most prominent first",
        .maximumCount(6))
    var names: [String]
}
#endif
