import TailscodeCore

#if os(macOS)
    import CRaidArt
#endif

/// The raid's art and score as this program has them: in its own binary on a Mac, and on an iPhone or an iPad in the pack
/// it fetched the first time somebody went there.
enum RaidShelf {
    /// Hands Core the way to them, for whoever is first to show the raid or to play it.
    static func open() { _ = opened }

    #if os(macOS)
        private static let opened: Void = RaidArt.register { name in
            var length = 0
            return tailscode_raid_art(name, &length).map { UnsafeRawBufferPointer(start: $0, count: length) }
        }
    #else
        private static var opened: Bool { RaidPack.open() }
    #endif
}
