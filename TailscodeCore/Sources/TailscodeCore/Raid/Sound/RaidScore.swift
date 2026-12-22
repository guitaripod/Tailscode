import Foundation

/// Every track of the raid as the fight needs to know it. The files and these numbers are made
/// together (`docs/raid-sound.md`): a new master means new beats.
public enum RaidScore {
    public static let pieces: [RaidTrack: RaidPiece] = measured

    public static func piece(_ track: RaidTrack) -> RaidPiece { pieces[track] ?? .still(bpm: 120) }
}
