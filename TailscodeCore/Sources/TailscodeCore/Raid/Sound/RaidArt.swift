import Foundation

/// The bytes of one file of the raid's art: either where the app's own binary holds them or a copy
/// read from a folder, which goes when nobody holds this any more.
public final class RaidArtBytes: @unchecked Sendable {
    public let raw: UnsafeRawBufferPointer
    private let copied: Bool

    /// Bytes that are there for as long as the process is.
    public init(resident raw: UnsafeRawBufferPointer) {
        self.raw = raw
        copied = false
    }

    public init(copying data: Data) {
        let copy = UnsafeMutableRawBufferPointer.allocate(byteCount: max(1, data.count), alignment: 16)
        data.copyBytes(to: copy)
        raw = UnsafeRawBufferPointer(rebasing: UnsafeRawBufferPointer(copy)[0..<data.count])
        copied = true
    }

    deinit {
        if copied { raw.baseAddress?.deallocate() }
    }
}

/// Where the raid's art is read from: `CRaidArt`, which only an app links, or the folder named by
/// `TAILSCODE_RAID_ART`.
public enum RaidArt {
    public typealias Lookup = @Sendable (_ name: String) -> UnsafeRawBufferPointer?

    private static let shelf = ArtShelf(folder: "TAILSCODE_RAID_ART")

    /// Hands Core the way to the files the app carries. What it answers must stay where it is for as
    /// long as the process runs.
    public static func register(_ lookup: @escaping Lookup) { shelf.lookup = lookup }

    /// Whether there is anywhere to read from.
    public static var isThere: Bool { shelf.isThere }

    /// The file called `name` (`music/battle.ogg`), or nil when nobody has it.
    public static func bytes(_ name: String) -> RaidArtBytes? { shelf.bytes(name) }
}
