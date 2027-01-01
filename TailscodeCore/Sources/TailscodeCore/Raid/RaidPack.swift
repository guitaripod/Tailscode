import Foundation

/// The raid's art and score for an app that leaves them out of its binary, which on an iPhone they would be a quarter of:
/// one file that is fetched the first time somebody goes to the raid. It is the same art `CRaidArt` embeds on the
/// desktops, put where it is by `scripts/raid-pack.py`, which also writes `RaidPack+Published.swift`.
public enum RaidPack {
    public static let pack = FilePack(id: "raid", files: [source])
    /// A raid nobody has looked into for four months makes way, and is fetched again if they come back.
    public static let store = FilePackStore(
        folder: TailscodeFolder.support.appendingPathComponent("Colosseum", isDirectory: true), keep: 120 * 86_400, cap: 90 << 20)

    private static let lock = NSLock()

    /// Where the pack is fetched from. `TAILSCODE_RAID_PACK` has a debug build ask an address of its own, one that is slow
    /// or says no, to see what the person sees meanwhile.
    private static var source: PackFile {
        #if DEBUG
            if let address = ProcessInfo.processInfo.environment["TAILSCODE_RAID_PACK"].flatMap(URL.init(string:)) {
                return PackFile(
                    name: published.name, bytes: published.bytes, sha256: published.sha256, url: address, installedName: published.installedName)
            }
        #endif
        return published
    }

    /// Hands Core the way to the art if it is on this device. Answers whether there is a raid to look into.
    @discardableResult
    public static func open() -> Bool {
        lock.withLock {
            guard !RaidArt.isThere, let file = store.paths(of: pack)?.first else { return RaidArt.isThere }
            guard let shelf = PackShelf(file) else {
                store.remove(pack)
                return false
            }
            store.used(pack)
            RaidArt.register { shelf.bytes($0) }
            return RaidArt.isThere
        }
    }
}
