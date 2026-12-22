import Foundation

/// The transformation sounds this run of the app has made, held in memory only: a clip is made the
/// first time it is wanted, off the interface's thread, and kept until memory runs short or styles
/// nobody wears any more push it out. Nothing is ever written to disk, because a clip takes less time
/// to make than to read.
public final class PowerSoundBank: @unchecked Sendable {
    public static let shared = PowerSoundBank()
    /// How many clips are held: every tier in the styles worn now, and in the ones worn before.
    static let held = 2 * PowerTier.lit.count

    private let lock = NSLock()
    private var clips: [PowerSoundCue.Key: PowerClip] = [:]
    private var used: [PowerSoundCue.Key] = []

    public init() {}

    /// The clip `cue` plays if it is already made.
    public func ready(_ cue: PowerSoundCue) -> PowerClip? {
        lock.withLock {
            guard let clip = clips[cue.key] else { return nil }
            touch(cue.key)
            return clip
        }
    }

    /// The clip `cue` plays, made now on the calling thread when it is not held yet; nil at rest,
    /// which has no transformation.
    public func clip(_ cue: PowerSoundCue) -> PowerClip? {
        if let held = ready(cue) { return held }
        guard let move = cue.key.move else { return nil }
        let made = cue.key.voice.voice.clip(move, sampleRate: PowerSound.sampleRate)
        lock.withLock {
            clips[cue.key] = made
            touch(cue.key)
            while used.count > PowerSoundBank.held { clips[used.removeFirst()] = nil }
        }
        return made
    }

    /// The same sound from a beat before its blow, so a volume is judged on the moment that matters,
    /// or from its start while the clip is not made yet.
    public func blow(_ cue: PowerSoundCue) -> PowerSoundCue {
        ready(cue).map { cue.from($0.blowStart) } ?? cue
    }

    /// Makes every clip `power` can play that is not held yet, so the first climb plays at once, and
    /// answers how many it made and how long that took, for the client's log.
    @discardableResult
    public func warm(_ power: Power = .current) -> (made: Int, seconds: Double) {
        let clock = ContinuousClock()
        let began = clock.now
        var made = 0
        for tier in PowerTier.lit {
            let cue = power.sounded(tier)
            guard ready(cue) == nil, clip(cue) != nil else { continue }
            made += 1
        }
        let spent = clock.now - began
        return (made, Double(spent.components.seconds) + Double(spent.components.attoseconds) / 1e18)
    }

    /// Lets every clip go, for a device short of memory; the next climb makes its own again.
    public func empty() {
        lock.withLock {
            clips.removeAll()
            used.removeAll()
        }
    }

    /// Marks a clip as the last one used. Called with the lock held.
    private func touch(_ key: PowerSoundCue.Key) {
        used.removeAll { $0 == key }
        used.append(key)
    }
}
