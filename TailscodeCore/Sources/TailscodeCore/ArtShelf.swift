import Foundation

/// Where art that ships inside an app is read from. The files are compiled into a library of their own that
/// only an app links, so Core asks whoever registered for them; a folder named by an environment variable
/// wins, which is how a new file is tried without building anything. A folder that is not there means no art
/// at all, which is how an app is weighed without it.
final class ArtShelf: @unchecked Sendable {
    typealias Lookup = @Sendable (_ name: String) -> UnsafeRawBufferPointer?

    let folder: URL?
    private let isBare: Bool
    private let lock = NSLock()
    private var held: Lookup?

    convenience init(folder variable: String) {
        self.init(at: ProcessInfo.processInfo.environment[variable].flatMap { $0.isEmpty ? nil : URL(fileURLWithPath: $0, isDirectory: true) })
    }

    init(at folder: URL?) {
        self.folder = folder
        isBare = folder.map { !FileManager.default.fileExists(atPath: $0.path) } ?? false
    }

    var lookup: Lookup? {
        get { lock.withLock { held } }
        set { lock.withLock { held = newValue } }
    }

    var isThere: Bool { !isBare && (folder != nil || lookup != nil) }

    func bytes(_ name: String) -> RaidArtBytes? {
        guard !isBare else { return nil }
        if let folder, let data = try? Data(contentsOf: folder.appendingPathComponent(name)) { return RaidArtBytes(copying: data) }
        return lookup?(name).map(RaidArtBytes.init(resident:))
    }
}
