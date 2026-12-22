import AppKit
import TailscodeCore

/// The trackpad's answer to the phone's Taptic Engine. A Force Touch trackpad cannot compose a
/// pattern and takes no amplitude — it has three canned shapes, felt only while a hand is on it —
/// so a cue keeps its meaning through which shape plays and how many of its recipe's beats
/// survive the strength setting, exactly the canned-fallback contract the capability spec names.
/// The defaults keys are the phone's own, so the setting is a fact about the person.
@MainActor
final class MacHaptics {
    static let shared = MacHaptics()

    private var lastPlayed: [HapticCue: TimeInterval] = [:]
    private var strikes = 0

    private init() {}

    static var isEnabled: Bool {
        UserDefaults.standard.object(forKey: "pref.hapticsEnabled") as? Bool ?? true
    }

    static var strength: Double {
        guard UserDefaults.standard.object(forKey: "pref.hapticIntensity") != nil else {
            return HapticStrength.standard
        }
        return HapticStrength.clamped(UserDefaults.standard.double(forKey: "pref.hapticIntensity"))
    }

    static func setEnabled(_ value: Bool) {
        UserDefaults.standard.set(value, forKey: "pref.hapticsEnabled")
    }

    static func setStrength(_ value: Double) {
        UserDefaults.standard.set(HapticStrength.clamped(value), forKey: "pref.hapticIntensity")
    }

    func play(_ cue: HapticCue) {
        guard Self.isEnabled else { return }
        let now = ProcessInfo.processInfo.systemUptime
        if let last = lastPlayed[cue], now - last < HapticRecipe.minimumGap(for: cue) { return }
        lastPlayed[cue] = now
        play(cue, strength: Self.strength)
    }

    /// Two performs inside one runloop turn are a single bump to the hand, so beats that share a
    /// start time are separated by the shortest interval a hand still resolves as two. Beat count
    /// is the only thing this backend has to carry a recipe's weight with.
    private static let beatSeparation: Double = 0.045

    /// Plays a cue at a strength the caller names, which the settings slider uses to let someone
    /// feel the stop under the pointer rather than read a number about it.
    func play(_ cue: HapticCue, strength: Double) {
        guard Self.isEnabled else { return }
        let beats = HapticRecipe.scaled(cue, strength: strength)
        guard !beats.isEmpty else { return }
        let pattern = Self.pattern(for: cue)
        for (index, beat) in beats.enumerated() {
            let when = max(beat.start, Double(index) * Self.beatSeparation)
            guard when > 0 else {
                NSHapticFeedbackManager.defaultPerformer.perform(pattern, performanceTime: .now)
                continue
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + when) {
                NSHapticFeedbackManager.defaultPerformer.perform(pattern, performanceTime: .now)
            }
        }
    }

    /// Three canned shapes carrying nine meanings: the lightest tick for touch and a step of the
    /// work, the middle knock for a send and anything that asks, the heaviest for an arrival and
    /// the outcomes. What the recipes express with intensity survives here as beat count — a
    /// needs-you still knocks twice, an error still lands three times at full strength.
    private static func pattern(for cue: HapticCue) -> NSHapticFeedbackManager.FeedbackPattern {
        switch cue {
        case .tap, .selection, .step, .notch, .stepAside, .stepBack, .land: return .alignment
        case .send, .needsYou, .warning: return .generic
        case .received, .success, .error, .listen, .hold, .listenEnd, .transform: return .levelChange
        }
    }

    /// A transformation felt through the trackpad: its own recipe for the form, each beat the
    /// heaviest shape where the phone strikes hard and the lightest where it only crackles, thinned
    /// to beats a hand can tell apart, since this backend has nothing else to carry a rumble with.
    func play(_ move: AuraTransformation) { strike(move.beats(strength: Self.strength)) }

    /// A picked level felt the same way (`HapticRecipe.shift`).
    func play(_ shift: AuraShift) { strike(shift.beats(strength: Self.strength)) }

    /// Plays a power's beats in place of whatever is left of the ones before them, so a hand running
    /// up the ladder feels the form it stopped on land.
    private func strike(_ beats: [HapticBeat]) {
        guard Self.isEnabled, !beats.isEmpty else { return }
        strikes += 1
        let mine = strikes
        var felt = -Double.infinity
        for beat in beats where beat.start - felt >= Self.beatSeparation {
            felt = beat.start
            let pattern: NSHapticFeedbackManager.FeedbackPattern =
                beat.intensity >= 0.6 ? .levelChange : beat.intensity >= 0.35 ? .generic : .alignment
            DispatchQueue.main.asyncAfter(deadline: .now() + beat.start) { [weak self] in
                guard self?.strikes == mine else { return }
                NSHapticFeedbackManager.defaultPerformer.perform(pattern, performanceTime: .now)
            }
        }
    }
}
