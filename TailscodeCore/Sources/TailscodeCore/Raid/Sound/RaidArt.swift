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

/// Where the raid's art is read from. The files are compiled into a library of their own that only
/// an app links (`CRaidArt`), so Core asks whoever registered for them; a folder named by
/// `TAILSCODE_RAID_ART` wins, which is how a new file is tried without building anything.
public enum RaidArt {
    public typealias Lookup = @Sendable (_ name: String) -> UnsafeRawBufferPointer?

    private final class Shelf: @unchecked Sendable {
        private let lock = NSLock()
        private var held: Lookup?
        var lookup: Lookup? {
            get { lock.withLock { held } }
            set { lock.withLock { held = newValue } }
        }
    }

    private static let shelf = Shelf()

    static let folder: URL? = ProcessInfo.processInfo.environment["TAILSCODE_RAID_ART"].flatMap {
        $0.isEmpty ? nil : URL(fileURLWithPath: $0, isDirectory: true)
    }

    /// Hands Core the way to the files the app carries. What it answers must stay where it is for as
    /// long as the process runs.
    public static func register(_ lookup: @escaping Lookup) { shelf.lookup = lookup }

    /// Whether there is anywhere to read from.
    public static var isThere: Bool { folder != nil || shelf.lookup != nil }

    /// The file called `name` (`music/battle.ogg`), or nil when nobody has it.
    public static func bytes(_ name: String) -> RaidArtBytes? {
        if let folder, let data = try? Data(contentsOf: folder.appendingPathComponent(name)) {
            return RaidArtBytes(copying: data)
        }
        return shelf.lookup?(name).map(RaidArtBytes.init(resident:))
    }
}
