#if canImport(FoundationModels)
import Foundation
import FoundationModels
import NaturalLanguage
import TailscodeCore

/// Apple's on-device model writing out what the Studio is asked for (`DeviceBriefWriter`).
///
/// It writes only when somebody presses Enhance and looks at the words as they come, so unlike the model's
/// other work here it is not held back by a warm device or by Low Power Mode.
@available(iOS 26.0, macOS 26.0, *)
public final class AppleBriefModel: BriefDeviceModel, @unchecked Sendable {
    public let name: String
    public let place: String
    /// Tokens kept for the answer: a hundred words take about 140.
    private static let answerTokens = 420
    private static let formTokens = 60
    /// The longest a silent model is waited for.
    private static let patience: Duration = .seconds(45)
    /// How sure the recogniser must be before words are taken to be in a language the model cannot read. A
    /// request of two words is easily mistaken for another language.
    private static let certainty = 0.8

    private let lock = NSLock()
    private var ready = false
    private var reading = false

    public init(name: String = NeuralGistDeviceWords.appleIntelligence, place: String) {
        self.name = name
        self.place = place
        refresh()
    }

    public var isReady: Bool { lock.withLock { ready } }

    /// Reads whether the model can answer, away from the caller's thread, where asking the system has taken a
    /// third of a second. The app's own language does not matter here: the model writes English for a painter.
    public func refresh() {
        let start = lock.withLock { () -> Bool in
            guard !reading else { return false }
            reading = true
            return true
        }
        guard start else { return }
        Task.detached(priority: .utility) { [self] in
            let now = SystemLanguageModel.default.availability == .available
            let changed = lock.withLock { () -> Bool in
                defer {
                    ready = now
                    reading = false
                }
                return ready != now
            }
            if changed { StoreNotice.post(ImageGenStore.didChange) }
        }
    }

    public func language(of words: String) -> BriefLanguage? {
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(words)
        guard let (language, share) = recognizer.languageHypotheses(withMaximum: 1).first, share >= Self.certainty
        else { return nil }
        let locale = Locale(identifier: language.rawValue)
        guard let english = Locale(identifier: "en_US").localizedString(forIdentifier: language.rawValue) else { return nil }
        return BriefLanguage(english: english, isRead: SystemLanguageModel.default.supportsLocale(locale))
    }

    public func choose(system: String, user: String, questions: [BriefQuestion]) async -> [String]? {
        guard let schema = Self.schema(questions) else { return nil }
        let session = LanguageModelSession(model: .default, instructions: system)
        let options = GenerationOptions(samplingMode: .greedy, maximumResponseTokens: Self.formTokens)
        guard let answer = try? await session.respond(to: user, schema: schema, options: options) else { return nil }
        let said = questions.compactMap { try? answer.content.value(String.self, forProperty: $0.name) }
        return said.count == questions.count ? said : nil
    }

    public func warm(system: String) {
        Task.detached(priority: .utility) {
            LanguageModelSession(model: .default, instructions: system).prewarm()
        }
    }

    private static func schema(_ questions: [BriefQuestion]) -> GenerationSchema? {
        let root = DynamicGenerationSchema(
            name: "Form",
            properties: questions.map { question in
                let answer =
                    question.choices.isEmpty
                    ? DynamicGenerationSchema(type: String.self)
                    : DynamicGenerationSchema(name: question.name, anyOf: question.choices)
                return .init(name: question.name, description: question.about, schema: answer)
            })
        return try? GenerationSchema(root: root, dependencies: [])
    }

    /// Writes under Apple's rules for text that only changes what a person wrote themselves. The ordinary ones
    /// turn down a knight with blood on their sword.
    public func write(system: String, user: String) -> AsyncThrowingStream<String, any Error> {
        AsyncThrowingStream { continuation in
            let work = Task.detached(priority: .userInitiated) {
                do {
                    let model = SystemLanguageModel(guardrails: .permissiveContentTransformations)
                    let session = LanguageModelSession(model: model, instructions: system)
                    let options = GenerationOptions(temperature: 0.2, maximumResponseTokens: Self.answerTokens)
                    for try await piece in session.streamResponse(to: user, options: options) {
                        try Task.checkCancellation()
                        continuation.yield(piece.content)
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error is CancellationError ? error : Self.failure(error))
                }
            }
            let clock = Task.detached {
                try await Task.sleep(for: Self.patience)
                work.cancel()
                continuation.finish(throwing: BriefDeviceFailure.silent)
            }
            continuation.onTermination = { _ in
                work.cancel()
                clock.cancel()
            }
        }
    }

    private static func failure(_ error: any Error) -> BriefDeviceFailure {
        switch AppleChatModel.failure(error) {
        case .refused: return .declined
        case .language: return .language
        default: return .silent
        }
    }
}
#endif
