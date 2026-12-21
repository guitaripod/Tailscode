import Foundation

/// The transformation sounds this run of the app has made, one per form, held in memory only: a
/// clip is made the first time it is wanted, off the interface's thread, and kept until memory runs
/// short. Nothing is ever written to disk, because a clip takes less time to make than to read.
public final class AuraSoundBank: @unchecked Sendable {
    public static let shared = AuraSoundBank()

    private let lock = NSLock()
    private var clips: [AuraForm: AuraSoundClip] = [:]

    public init() {}

    /// The clip for `form` if it is already made.
    public func ready(_ form: AuraForm) -> AuraSoundClip? {
        lock.withLock { clips[form] }
    }

    /// The clip for `form`, made now on the calling thread when it is not held yet; nil for the plain
    /// form, which has no transformation.
    public func clip(_ form: AuraForm) -> AuraSoundClip? {
        if let held = ready(form) { return held }
        guard let move = AuraTransformation.of(form) else { return nil }
        let made = AuraSound.clip(move)
        lock.withLock { clips[form] = made }
        return made
    }

    /// Makes every form's clip that is not held yet, so the first climb plays at once, and answers
    /// how many it made and how long that took, for the client's log.
    @discardableResult
    public func warm() -> (made: Int, seconds: Double) {
        let clock = ContinuousClock()
        let began = clock.now
        var made = 0
        for form in AuraForm.allCases where form != .plain && ready(form) == nil {
            _ = clip(form)
            made += 1
        }
        let spent = clock.now - began
        return (made, Double(spent.components.seconds) + Double(spent.components.attoseconds) / 1e18)
    }

    /// Lets every clip go, for a device short of memory; the next climb makes its own again.
    public func empty() {
        lock.withLock { clips.removeAll() }
    }
}

/// Whether transformations are heard and how loudly, as each client stores it under the same keys.
/// Off until a person turns it on.
public struct AuraSoundSetting: Sendable, Equatable {
    public var enabled: Bool
    /// The slider's share, from 0 to 1.
    public var volume: Double

    public init(enabled: Bool, volume: Double) {
        self.enabled = enabled
        self.volume = min(1, max(0, volume))
    }

    public static let standard = AuraSoundSetting(enabled: false, volume: 0.7)
    public static let enabledKey = "auraSoundsEnabled"
    public static let volumeKey = "auraSoundVolume"

    /// How loud a transformation plays now: nothing while the sounds are off.
    public var gain: Double { enabled ? AuraSound.gain(volume: volume) : 0 }
}

/// What every client's sounds settings say, in the same words.
public enum AuraSoundWords {
    public static var title: String { Localized.text("Sounds") }
    public static var switchTitle: String { Localized.text("Transformation sounds") }
    public static var switchDetail: String {
        Localized.text("Hear the agent power up when you raise the effort")
    }
    public static var volume: String { Localized.text("Volume") }
    public static var forms: String { Localized.text("Hear each form") }
    public static var hint: String { Localized.text("Tap a form to see and hear its transformation.") }
    public static var footnote: String {
        Localized.text(
            "Every sound is made on this device as it plays, from the same timeline the animation runs on, so the blow lands on the frame you see and the app carries no audio files."
        )
    }
    /// What a form's row says to a screen reader while its sound plays.
    public static var playing: String { Localized.text("Playing") }
    public static var ringSwitch: String {
        Localized.text("In a chat they follow the ring switch and play under your music.")
    }
    /// What a form sounds like, in a few words beside its name.
    public static func character(_ form: AuraForm) -> String {
        switch form {
        case .plain: return ""
        case .gold: return Localized.text("A hum that climbs, gold sparks, a boom")
        case .charged: return Localized.text("Lightning crackling into the blow")
        case .towering: return Localized.text("The ground rumbling, the deepest boom")
        case .crimson: return Localized.text("A dark choir, metal slamming round")
        case .azure: return Localized.text("Glass ringing, glitter all the way round")
        }
    }

    public static func state(_ setting: AuraSoundSetting) -> String {
        setting.enabled ? Localized.text("On") : Localized.text("Off")
    }
}
