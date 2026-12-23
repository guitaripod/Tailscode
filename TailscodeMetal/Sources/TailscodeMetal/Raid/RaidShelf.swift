import CRaidArt
import TailscodeCore

/// The raid's art and score as this program carries them.
enum RaidShelf {
    /// Hands Core the way to them, for whoever is first to show the raid or to play it.
    static func open() { _ = opened }

    private static let opened: Void = RaidArt.register { name in
        var length = 0
        return tailscode_raid_art(name, &length).map { UnsafeRawBufferPointer(start: $0, count: length) }
    }
}
