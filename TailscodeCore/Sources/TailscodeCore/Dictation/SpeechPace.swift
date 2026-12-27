import CSpeechEngine
import Foundation

/// How fast this device hears, measured once with the engine itself rather than looked up by model. It decides
/// one thing: whether words can be heard while they are spoken without falling behind, or a sentence at a time.
enum SpeechPace {
    static let key = "tailscode.dictation.pace"
    /// How many seconds of sound a second of work must get through. An iPhone Air manages about sixty, and an
    /// iPhone XS, which stalls when it hears live, sixteen.
    static let live = 30.0

    /// How long an answer of "too slow" stands before the device is timed again.
    static let patience: TimeInterval = 600

    nonisolated(unsafe) private static var timedAt: [String: TimeInterval] = [:]
    private static let lock = NSLock()

    /// Whether this device keeps up with a pack, timed the first time it is loaded and kept: the packs differ
    /// threefold in how much work they are. An answer of "too slow" is only trusted while the app runs, because the
    /// device may just have been busy or hot, and `askAgain` looks into it between takes.
    static func keepsUp(
        _ model: OpaquePointer, pack: String, language: String, defaults: UserDefaults = .standard
    ) -> Bool {
        lock.withLock {
            if let known = known(pack, defaults), known >= live || timedAt[pack] != nil { return known >= live }
            return time(model, pack: pack, language: language, defaults: defaults) >= live
        }
    }

    /// Whether a device that did not keep up is due another reading.
    static func isDue(
        _ pack: String, now: TimeInterval = ProcessInfo.processInfo.systemUptime, defaults: UserDefaults = .standard
    ) -> Bool {
        lock.withLock {
            guard let last = timedAt[pack], let known = known(pack, defaults), known < live else { return false }
            return now - last >= patience
        }
    }

    static func askAgain(
        _ model: OpaquePointer, pack: String, language: String, defaults: UserDefaults = .standard
    ) {
        lock.withLock { _ = time(model, pack: pack, language: language, defaults: defaults) }
    }

    private static func known(_ pack: String, _ defaults: UserDefaults) -> Double? {
        (defaults.dictionary(forKey: key) as? [String: Double])?[pack]
    }

    private static func time(
        _ model: OpaquePointer, pack: String, language: String, defaults: UserDefaults
    ) -> Double {
        let pace = measure(model, language: language)
        timedAt[pack] = ProcessInfo.processInfo.systemUptime
        var paces = defaults.dictionary(forKey: key) as? [String: Double] ?? [:]
        paces[pack] = pace
        defaults.set(paces, forKey: key)
        DictationTrace.note("this device hears \(pack) \(Int(pace)) times as fast as speech")
        return pace
    }

    /// The best of three readings of a few spoken seconds: whatever else the device is doing only ever makes
    /// one slower.
    private static func measure(_ model: OpaquePointer, language: String) -> Double {
        let sound = SpeechPaceClip.samples + SpeechPaceClip.samples + SpeechPaceClip.samples
        let seconds = Double(sound.count) / Double(SpeechSound.rate)
        return (0..<3).reduce(0) { best, _ in
            let started = ProcessInfo.processInfo.systemUptime
            guard let take = ts_speech_take_whole(model, language, nil, 0) else { return best }
            defer { ts_speech_take_free(take) }
            _ = ts_speech_take_push(take, sound, sound.count)
            _ = ts_speech_take_finish(take)
            while ts_speech_take_next(take) != nil {}
            return max(best, seconds / max(ProcessInfo.processInfo.systemUptime - started, 0.0001))
        }
    }
}
