import Foundation

/// A sound to play: which tier's, in whose voice and to whose timeline, from where in it, and how
/// loud. The clip itself is made and kept by `PowerSoundBank`.
public struct PowerSoundCue: Sendable, Equatable {
    /// What a clip is made from. How strongly anything shows changes nothing that is heard, so a
    /// slider moved never makes one again.
    struct Key: Sendable, Hashable {
        let tier: PowerTier
        /// Whose voice it is.
        let voice: PowerStyle
        /// Whose timeline it is told to, and whose light it hears racing round the window.
        let pace: PowerStyle
        let window: PowerStyle

        /// The moment the sound is made to land with.
        var move: PowerMoment? { PowerMoment.drawn(tier, by: pace, window: window) }
    }

    let key: Key
    /// Seconds into the clip it begins.
    public let start: Double
    /// How loud, from 0 to 1.
    public let gain: Double

    public var tier: PowerTier { key.tier }

    /// Whether both play the same clip, from wherever and however loudly.
    public func isSameClip(as other: PowerSoundCue) -> Bool { key == other.key }

    /// The same sound from `start` seconds in.
    public func from(_ start: Double) -> PowerSoundCue { PowerSoundCue(key: key, start: start, gain: gain) }
}

extension PowerMoment {
    /// `tier`'s moment as `style` drew it, with the light round the window and its blow from
    /// `window`'s.
    static func drawn(_ tier: PowerTier, by style: PowerStyle, window: PowerStyle) -> PowerMoment? {
        guard var move = style.moment.moment(tier) else { return nil }
        guard window != style else { return move }
        let frame = window.moment.moment(tier)
        move.edge = frame?.edge
        move.jolt = frame?.jolt
        return move
    }
}
