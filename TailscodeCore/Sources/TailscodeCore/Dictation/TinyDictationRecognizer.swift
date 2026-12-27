import CSpeechEngine
import Foundation

/// Dictation's own engine, the same one on every client: tinyasr, on this device's processor, from the language
/// packs `SpeechPackStore` keeps. Every call into it runs on one serial queue. The model stays loaded for a while
/// after a take, so the next one wakes at once, then lets go of its memory.
///
/// A device that keeps up hears words as they are spoken. One that does not hears a sentence at a time, which is a
/// tenth of the work and no less exact, and says through `lastWordsAllowance` that its last sentence needs a moment.
public final class TinyDictationRecognizer: DictationRecognizer, @unchecked Sendable {
    /// The most a slow device needs for a last sentence of twenty seconds, with room to spare.
    static let sentenceAllowance: TimeInterval = 4

    private struct Loaded {
        let pack: SpeechPack
        let model: OpaquePointer
    }

    private let store: SpeechPackStore
    private let warmth: TimeInterval
    private let alwaysWhole: Bool
    private let queue = DispatchQueue(label: "com.guitaripod.tailscode.dictation.speech", qos: .userInitiated)

    private var loaded: Loaded?
    private var take: OpaquePointer?
    private var isLive = false
    private var code = ""
    private var sound = SpeechSound()
    private var level = SpeechLevel()
    private var unload: DispatchWorkItem?
    private var second: DispatchWorkItem?

    private let lock = NSLock()
    private var turn = 0
    private var output: AsyncThrowingStream<DictationHeard, Error>.Continuation?
    private var hearsWhole = false

    /// `alwaysWhole` is for sound nobody is waiting on word by word, such as a video's.
    init(store: SpeechPackStore = .shared, keepWarm: TimeInterval, alwaysWhole: Bool = false) {
        self.store = store
        self.warmth = keepWarm
        self.alwaysWhole = alwaysWhole
    }

    deinit {
        ts_speech_take_free(take)
        if let loaded { ts_speech_model_free(loaded.model) }
    }

    /// The fast cores of a phone are two; a computer has four to spare for the seconds a take lasts.
    private static let threads: UInt32 = {
        #if os(iOS)
            return 2
        #else
            return UInt32(min(4, max(1, ProcessInfo.processInfo.activeProcessorCount / 2)))
        #endif
    }()

    /// Whether this build carries the engine at all.
    public static var isBuiltIn: Bool { ts_speech_version() > 0 }

    public func languages() async -> [String] { SpeechPack.offered.sorted() }

    public func language(for choice: String?, hint: String?) async -> String? {
        SpeechPack.chosen(choice, hint: hint)?.language
    }

    public func readiness(language: String) async -> DictationReadiness {
        guard let (pack, _) = SpeechPack.hearing(language) else { return .unavailable(.languageUnsupported(language)) }
        guard Self.isBuiltIn else { return .unavailable(.engine("this build has no speech engine")) }
        switch store.state(of: pack) {
        case .installed: return .ready
        case .installing(let download): return .downloading(download.fraction)
        case .absent, .failed: return .needsDownload(bytes: pack.bytes)
        }
    }

    public func prepare(language: String) -> AsyncThrowingStream<Double?, Error> {
        AsyncThrowingStream { continuation in
            guard let (pack, _) = SpeechPack.hearing(language) else {
                continuation.finish(throwing: DictationEngineError.unsupportedLanguage(language))
                return
            }
            let store = self.store
            let id = store.watch { changed, state in
                guard changed == pack.id else { return }
                switch state {
                case .installing(let download): continuation.yield(download.fraction)
                case .installed: continuation.finish()
                case .failed(let reason): continuation.finish(throwing: DictationEngineError.failed(reason))
                case .absent: continuation.finish(throwing: DictationEngineError.notReady)
                }
            }
            continuation.onTermination = { _ in store.unwatch(id) }
            store.install(pack)
        }
    }

    public func lastWordsAllowance() async -> TimeInterval {
        lock.withLock { hearsWhole } ? Self.sentenceAllowance : 0
    }

    public func begin(
        language: String, vocabulary: [String]
    ) async throws -> AsyncThrowingStream<DictationHeard, Error> {
        let (heard, continuation) = AsyncThrowingStream<DictationHeard, Error>.makeStream()
        let mine = lock.withLock { () -> Int in
            output?.finish()
            output = continuation
            turn += 1
            return turn
        }
        try await withCheckedThrowingContinuation { (done: CheckedContinuation<Void, Error>) in
            queue.async {
                done.resume(with: Result { try self.open(language: language, vocabulary: vocabulary) })
                if !self.isCurrent(mine) { self.close() }
            }
        }
        return heard
    }

    public func accept(_ pcm: Data) async {
        let mine = lock.withLock { turn }
        queue.async {
            guard self.isCurrent(mine), let take = self.take else { return }
            self.push(self.level.hear(self.sound.hear(pcm)), to: take, turn: mine)
        }
    }

    public func end() async {
        let mine = lock.withLock { turn }
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            queue.async {
                if self.isCurrent(mine) { self.finish(turn: mine) }
                done.resume()
            }
        }
    }

    /// Answers at once, whatever the engine is in the middle of: what it says after this is dropped.
    public func abort() async {
        lock.withLock {
            turn += 1
            output?.finish()
            output = nil
        }
        queue.async { self.close() }
    }

    private func isCurrent(_ turn: Int) -> Bool { lock.withLock { self.turn == turn } }

    private func say(_ heard: DictationHeard, turn: Int) {
        lock.withLock { self.turn == turn ? output : nil }?.yield(heard)
    }

    private func open(language: String, vocabulary: [String]) throws {
        unload?.cancel()
        unload = nil
        second?.cancel()
        second = nil
        ts_speech_take_free(take)
        take = nil
        guard let (pack, code) = SpeechPack.hearing(language) else {
            throw DictationEngineError.unsupportedLanguage(language)
        }
        let model = try load(pack)
        isLive = !alwaysWhole && SpeechPace.keepsUp(model, pack: pack.id, language: code)
        lock.withLock { hearsWhole = !isLive }
        self.code = code
        var reason = [CChar](repeating: 0, count: 256)
        take =
            isLive
            ? ts_speech_take_live(model, code, &reason, reason.count)
            : ts_speech_take_whole(model, code, &reason, reason.count)
        guard take != nil else { throw DictationEngineError.failed(String(cString: reason)) }
        if !vocabulary.isEmpty { ts_speech_take_expect(take, vocabulary.joined(separator: ", ")) }
        sound = SpeechSound()
        level = SpeechLevel()
        DictationTrace.note("\(pack.id) hears \(code) \(isLive ? "live" : "by the sentence"), \(vocabulary.count) phrases")
    }

    private func load(_ pack: SpeechPack) throws -> OpaquePointer {
        store.used(pack)
        if let loaded {
            if loaded.pack == pack { return loaded.model }
            ts_speech_model_free(loaded.model)
            self.loaded = nil
        }
        guard let paths = store.paths(of: pack) else { throw DictationEngineError.notReady }
        let started = ProcessInfo.processInfo.systemUptime
        var reason = [CChar](repeating: 0, count: 256)
        guard let model = ts_speech_model_open(paths.pack.path, paths.detector.path, Self.threads, &reason, reason.count) else {
            let words = String(cString: reason)
            DictationTrace.note("\(pack.id) did not load and is taken away: \(words)")
            store.remove(pack)
            throw DictationEngineError.failed(words)
        }
        loaded = Loaded(pack: pack, model: model)
        DictationTrace.note("\(pack.id) loaded in \(String(format: "%.2f", ProcessInfo.processInfo.systemUptime - started)) s")
        return model
    }

    private func push(_ samples: [Float], to take: OpaquePointer, turn: Int) {
        guard !samples.isEmpty else { return }
        if let events = ts_speech_take_push(take, samples, samples.count) {
            for heard in SpeechWords.live(String(cString: events)) { say(heard, turn: turn) }
        }
        sentences(of: take, turn: turn, isLast: false)
    }

    private func sentences(of take: OpaquePointer, turn: Int, isLast: Bool) {
        while isCurrent(turn), let words = ts_speech_take_next(take) {
            if let heard = SpeechWords.sentence(String(cString: words), isLast: isLast) { say(heard, turn: turn) }
        }
    }

    private func finish(turn: Int) {
        if let take {
            push(level.hear(sound.finish()) + level.finish(), to: take, turn: turn)
            if let events = ts_speech_take_finish(take) {
                for heard in SpeechWords.live(String(cString: events), isLast: true) { say(heard, turn: turn) }
            }
            sentences(of: take, turn: turn, isLast: true)
        }
        lock.withLock {
            guard self.turn == turn else { return }
            output?.finish()
            output = nil
        }
        close()
    }

    private func close() {
        ts_speech_take_free(take)
        take = nil
        unload?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.letGo() }
        unload = work
        queue.asyncAfter(deadline: .now() + warmth, execute: work)
        lookAgainAtPace()
    }

    /// Times a device that did not keep up once more, in the quiet after a take: it may have been busy the last time,
    /// and a desktop runs for weeks.
    private func lookAgainAtPace() {
        guard !alwaysWhole, !isLive, let loaded, SpeechPace.isDue(loaded.pack.id) else { return }
        second?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.take == nil, let loaded = self.loaded else { return }
            SpeechPace.askAgain(loaded.model, pack: loaded.pack.id, language: self.code)
        }
        second = work
        queue.asyncAfter(deadline: .now() + min(3, warmth / 2), execute: work)
    }

    private func letGo() {
        guard take == nil, let loaded else { return }
        ts_speech_model_free(loaded.model)
        self.loaded = nil
    }
}
