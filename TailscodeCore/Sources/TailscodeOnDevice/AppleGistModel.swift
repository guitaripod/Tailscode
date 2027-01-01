#if canImport(FoundationModels)
import Foundation
import FoundationModels
import TailscodeCore

/// Apple's on-device model telling a turn in short, where Apple Intelligence is on. The model runs
/// in a system process that Apple Intelligence's own features share, so nothing it holds is
/// charged to the app, and it is asked only while the app is in front, the device is not hot and
/// not saving power. How hot is too hot, and how long it rests, is `NeuralGistDevicePolicy`'s.
///
/// Whoever was shown a turn while it might not write hears once it may again
/// (`NeuralGistDesk.didChange`, naming no turn), so a turn that stands still on a screen is told
/// when the window comes back or the device has cooled, and not only when something redraws it.
///
/// It is given the turn's stages and names them (`NeuralGistAsk.makeParted`): a model this small
/// finds a stage's end badly and names a part it is shown well. The ask is fitted to the context
/// this device's model has by counting its tokens, and the answer is held to a title, a sentence
/// and exactly one name a part by guided generation, so it never writes something that is not a
/// telling.
@available(iOS 26.0, macOS 26.0, *)
public final class AppleGistModel: PictureSceneModel, @unchecked Sendable {
    public let name: String
    public let place: String
    /// Tokens kept for the answer: a title, a sentence and seven names took at most 150.
    static let answerTokens = 320
    /// What guided generation adds to the instruction for the telling's shape.
    static let schemaTokens = 120
    /// The context a model that cannot say its own size is taken to have.
    static let assumedContext = 4_096

    /// What the last telling read and wrote, in tokens, where the system counts them.
    public struct Usage: Sendable, Equatable {
        public let prompt: Int
        public let answer: Int
    }

    private let lock = NSLock()
    private var usage: Usage?
    private var stands = BuiltInModel.none
    private var inFront = true
    private var reading = false
    private var couldTell = false
    private var watches: [any NSObjectProtocol] = []

    #if os(macOS)
        private static let isMac = true
    #else
        private static let isMac = false
    #endif

    public init(name: String = "Apple Intelligence", place: String) {
        self.name = name
        self.place = place
        watches = [ProcessInfo.thermalStateDidChangeNotification, .NSProcessInfoPowerStateDidChange].map {
            NotificationCenter.default.addObserver(forName: $0, object: nil, queue: nil) { [weak self] _ in
                self?.sayIfItMayAgain()
            }
        }
        refresh()
    }

    deinit {
        for watch in watches { NotificationCenter.default.removeObserver(watch) }
    }

    private static var heat: Int { ProcessInfo.processInfo.thermalState.rawValue }

    public var mayTell: Bool {
        let (stands, inFront) = lock.withLock { (self.stands, self.inFront) }
        guard stands == .ready, inFront else { return false }
        return !ProcessInfo.processInfo.isLowPowerModeEnabled
            && NeuralGistDevicePolicy.mayWork(heat: Self.heat, isMac: Self.isMac)
    }

    public var isInFront: Bool { lock.withLock { inFront } }

    public var isTooHot: Bool { !NeuralGistDevicePolicy.mayWork(heat: Self.heat, isMac: Self.isMac) }

    public var isWarm: Bool { NeuralGistDevicePolicy.isWarm(heat: Self.heat, isMac: Self.isMac) }

    public var needsRest: Bool { NeuralGistDevicePolicy.needsRest(heat: Self.heat, isMac: Self.isMac) }

    /// Tells every surface once the model may write again after it might not.
    private func sayIfItMayAgain() {
        let may = mayTell
        let turned = lock.withLock { () -> Bool in
            defer { couldTell = may }
            return may && !couldTell
        }
        if turned { StoreNotice.post(NeuralGistDesk.didChange) }
    }

    /// Whether Apple Intelligence can answer, as last read.
    public var isAvailable: Bool { standing == .ready }

    public var standing: BuiltInModel { lock.withLock { stands } }

    public var lastUsage: Usage? { lock.withLock { usage } }

    /// The context this device's model holds, in tokens.
    public var contextSize: Int { Self.contextSize(SystemLanguageModel.default) }

    /// Says whether the app is in front. A model asked from behind is slowed by the system and
    /// spends power nobody is looking at.
    public func setInFront(_ inFront: Bool) {
        lock.withLock { self.inFront = inFront }
        sayIfItMayAgain()
        if inFront { refresh() }
    }

    /// Reads whether the model can answer, away from the caller's thread: asking the system took
    /// a third of a second on an iPad's main thread. The person may have switched Apple
    /// Intelligence on or off while the app was behind, so a client reads it again on its return.
    public func refresh() {
        let start = lock.withLock { () -> Bool in
            guard !reading else { return false }
            reading = true
            return true
        }
        guard start else { return }
        Task.detached(priority: .utility) { [self] in
            let model = SystemLanguageModel.default
            let now = Self.standing(of: model)
            let changed = lock.withLock { () -> Bool in
                defer {
                    stands = now
                    reading = false
                }
                return stands != now
            }
            let may = mayTell
            if changed {
                lock.withLock { couldTell = may }
                StoreNotice.post(NeuralGistDesk.didChange)
            } else {
                sayIfItMayAgain()
            }
        }
    }

    /// What the system says of it. One it has no word for yet is one that cannot be waited for.
    private static func standing(of model: SystemLanguageModel) -> BuiltInModel {
        switch model.availability {
        case .available:
            let language = Locale(identifier: Bundle.main.preferredLocalizations.first ?? "en")
            return model.supportsLocale(language) ? .ready : .language
        case .unavailable(.appleIntelligenceNotEnabled): return .off
        case .unavailable(.modelNotReady): return .gettingReady
        case .unavailable: return .none
        }
    }

    public func tell(
        fitting make: @escaping @Sendable (Int) -> NeuralGistAsk?
    ) async -> (ask: NeuralGistAsk, text: String)? {
        let model = SystemLanguageModel.default
        guard let first = make(NeuralGistAsk.logBudget), first.parts != nil else { return nil }
        guard let ask = await fitted(first, model: model, make: make), let parts = ask.parts,
            let schema = Self.schema(stages: parts.count)
        else { return nil }
        return await withTaskGroup(of: (ask: NeuralGistAsk, text: String)?.self) { group in
            group.addTask {
                let session = LanguageModelSession(model: model, instructions: ask.system)
                let options = GenerationOptions(samplingMode: .greedy, maximumResponseTokens: Self.answerTokens)
                guard let response = try? await session.respond(to: ask.user, schema: schema, options: options)
                else { return nil }
                if #available(iOS 27.0, macOS 27.0, *) {
                    let usage = Usage(
                        prompt: response.usage.input.totalTokenCount, answer: response.usage.output.totalTokenCount)
                    self.lock.withLock { self.usage = usage }
                }
                guard let text = Self.json(response.content) else { return nil }
                return (ask, text)
            }
            group.addTask {
                try? await Task.sleep(for: .seconds(NeuralGistDevicePolicy.longest))
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
    }

    /// Names the scenes of a turn's pictures. The shape held to is a telling's: a title, a sentence and
    /// exactly one name a part.
    public func direct(
        fitting make: @escaping @Sendable (Int) -> PictureStoryAsk?
    ) async -> (ask: PictureStoryAsk, text: String)? {
        let model = SystemLanguageModel.default
        let context = Self.contextSize(model)
        var fitted: PictureStoryAsk?
        for limit in PictureStoryAsk.saidLimits {
            guard let ask = make(limit) else { return nil }
            let used = await Self.tokens(ask.system, model: model) + Self.tokens(ask.user, model: model)
            guard used + Self.schemaTokens + Self.answerTokens <= context else { continue }
            fitted = ask
            break
        }
        guard let ask = fitted, let schema = Self.schema(stages: ask.parts.count) else { return nil }
        return await withTaskGroup(of: String?.self) { group in
            group.addTask {
                let session = LanguageModelSession(model: model, instructions: ask.system)
                let options = GenerationOptions(samplingMode: .greedy, maximumResponseTokens: Self.answerTokens)
                let response = try? await session.respond(to: ask.user, schema: schema, options: options)
                return response.flatMap { Self.json($0.content) }
            }
            group.addTask {
                try? await Task.sleep(for: .seconds(NeuralGistDevicePolicy.longest))
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }.map { (ask, $0) }
    }

    /// The ask shortened until the instruction, the log and the answer fit the context this
    /// device's model has. The log is cut by the share its tokens overran, three times at most.
    private func fitted(
        _ first: NeuralGistAsk, model: SystemLanguageModel, make: @Sendable (Int) -> NeuralGistAsk?
    ) async -> NeuralGistAsk? {
        let context = Self.contextSize(model)
        let fixed = await Self.tokens(first.system, model: model) + Self.schemaTokens + Self.answerTokens
        let room = context - fixed
        guard room > 400 else { return nil }
        var ask = first
        var budget = NeuralGistAsk.logBudget
        var used = await Self.tokens(ask.user, model: model)
        for _ in 0..<3 where used > room {
            budget = Int(Double(budget) * Double(room) / Double(used) * 0.93)
            guard budget >= NeuralGistAsk.smallestBudget, let shorter = make(budget) else { return nil }
            ask = shorter
            used = await Self.tokens(ask.user, model: model)
        }
        return used <= room ? ask : nil
    }

    /// A title, a sentence and exactly `stages` names.
    static func schema(stages: Int) -> GenerationSchema? {
        let name = DynamicGenerationSchema(type: String.self)
        let root = DynamicGenerationSchema(
            name: "Telling",
            properties: [
                .init(name: "title", schema: DynamicGenerationSchema(type: String.self)),
                .init(name: "now", schema: DynamicGenerationSchema(type: String.self)),
                .init(
                    name: "stages",
                    schema: DynamicGenerationSchema(arrayOf: name, minimumElements: stages, maximumElements: stages)),
            ])
        return try? GenerationSchema(root: root, dependencies: [])
    }

    /// The guided answer as the JSON a telling is read from.
    static func json(_ content: GeneratedContent) -> String? {
        guard let title = try? content.value(String.self, forProperty: "title"),
            let now = try? content.value(String.self, forProperty: "now"),
            let stages = try? content.value([String].self, forProperty: "stages"),
            let data = try? JSONSerialization.data(withJSONObject: ["title": title, "now": now, "stages": stages])
        else { return nil }
        return String(decoding: data, as: UTF8.self)
    }

    static func contextSize(_ model: SystemLanguageModel) -> Int {
        if #available(iOS 26.4, macOS 26.4, *) { return model.contextSize }
        return assumedContext
    }

    /// The tokens a text takes for this model, or a careful guess where the system cannot count.
    static func tokens(_ text: String, model: SystemLanguageModel) async -> Int {
        if #available(iOS 26.4, macOS 26.4, *), let counted = try? await model.tokenCount(for: text) {
            return counted
        }
        return text.utf8.count / 3 + 1
    }
}
#endif
