import Foundation

/// Whether the person asked the system to dim flashing lights, as the client reads it. A
/// transformation's silhouette then brightens steadily as the power gathers instead of strobing,
/// which it otherwise does up to seventeen times a second just before the blow.
public enum FaceFlashes {
    /// Written only by the client's interface thread when the setting changes and read by face
    /// renders; a render that reads it a frame late strobes or brightens for that one frame.
    nonisolated(unsafe) public static var dimmed = false
}

/// A face changing into a stronger tier: which one it leaves and which it climbs to, when it began and
/// the timeline it runs on. What it goes through on the way is a style's (`PowerShowDesign`), told
/// from the moment it began, so a face drawn at any rate plays the same show.
struct FaceEvolution: Sendable, Equatable {
    let from: PowerTier
    var to: PowerTier
    let began: Double
    var move: PowerMoment

    var landsAt: Double { began + move.impact }
    var endsAt: Double { began + move.duration }

    /// How far from the middle of a face's 24-unit box a show's light may reach, the room every
    /// client leaves a face's aura past its square.
    static let reach = 25.0

    /// The show at `time`, lit in `light`.
    func instant(at time: Double, light: PowerLight) -> PowerShowInstant {
        PowerShowInstant(from: from, to: to, move: move, time: time - began, since: time - landsAt, light: light)
    }
}
