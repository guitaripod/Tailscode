import Foundation

/// The ears of this device: Tailscode's own engine, and beside it the system's where there is one. The system's
/// hears the languages no pack covers, and stands in while a pack is on its way, so an update never takes away a
/// microphone that worked a moment ago.
public final class DeviceDictation: DictationRecognizer, @unchecked Sendable {
    #if os(iOS)
        private static let keepWarm: TimeInterval = 60
    #else
        private static let keepWarm: TimeInterval = 300
    #endif

    public static let shared = DeviceDictation(
        own: TinyDictationRecognizer(keepWarm: keepWarm), system: systemEngine())
    /// Ears of their own for what is said in a video, so dictation never waits for one or is cut off by it.
    public static let clips = DeviceDictation(
        own: TinyDictationRecognizer(keepWarm: 8, alwaysWhole: true), system: systemEngine())

    private let own: TinyDictationRecognizer
    private let system: (any DictationRecognizer)?
    private let store: SpeechPackStore
    private let lock = NSLock()
    private var listening: (any DictationRecognizer)?

    init(own: TinyDictationRecognizer, system: (any DictationRecognizer)?, store: SpeechPackStore = .shared) {
        self.own = own
        self.system = system
        self.store = store
    }

    private static func systemEngine() -> (any DictationRecognizer)? {
        #if canImport(Speech) && (os(iOS) || os(macOS))
            if #available(iOS 26, macOS 26, *) { return AppleDictationRecognizer() }
        #endif
        return nil
    }

    /// The own engine's languages, then those only the system knows.
    public func languages() async -> [String] {
        let known = TinyDictationRecognizer.isBuiltIn || system == nil ? await own.languages() : []
        let others = await system?.languages() ?? []
        return known + others.filter { known.isEmpty || SpeechPack.hearing($0) == nil }
    }

    public func language(for choice: String?, hint: String?) async -> String? {
        if let language = await own.language(for: choice, hint: hint) { return language }
        return await system?.language(for: choice, hint: hint)
    }

    public func readiness(language: String) async -> DictationReadiness {
        let (engine, language) = await engine(for: language)
        return await engine.readiness(language: language)
    }

    public func prepare(language: String) -> AsyncThrowingStream<Double?, Error> {
        AsyncThrowingStream { continuation in
            let work = Task {
                do {
                    let (engine, language) = await self.engine(for: language)
                    for try await progress in engine.prepare(language: language) { continuation.yield(progress) }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in work.cancel() }
        }
    }

    public func begin(
        language: String, vocabulary: [String]
    ) async throws -> AsyncThrowingStream<DictationHeard, Error> {
        let (engine, named) = await engine(for: language)
        lock.withLock { listening = engine }
        if !(engine is TinyDictationRecognizer), TinyDictationRecognizer.isBuiltIn, let (pack, _) = SpeechPack.hearing(language) {
            store.install(pack, quietly: true)
        }
        return try await engine.begin(language: named, vocabulary: vocabulary)
    }

    public func accept(_ pcm: Data) async { await current?.accept(pcm) }

    public func end() async { await current?.end() }

    public func abort() async { await current?.abort() }

    public func lastWordsAllowance() async -> TimeInterval { await current?.lastWordsAllowance() ?? 0 }

    private var current: (any DictationRecognizer)? { lock.withLock { listening } }

    /// Who hears a language now, and what they call it: the own engine once its pack is here, the system's while it
    /// is not and the system is ready, and otherwise whichever can be made ready.
    private func engine(for language: String) async -> (engine: any DictationRecognizer, language: String) {
        let hears = SpeechPack.hearing(language) != nil && TinyDictationRecognizer.isBuiltIn
        if hears, await own.readiness(language: language) == .ready { return (own, language) }
        guard let system, let named = await system.language(for: language, hint: nil) else { return (own, language) }
        guard hears else { return (system, named) }
        return await system.readiness(language: named) == .ready ? (system, named) : (own, language)
    }
}
