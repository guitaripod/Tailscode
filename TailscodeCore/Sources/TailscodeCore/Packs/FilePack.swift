import Foundation

/// One published file an app fetches after it was installed: where it is, how large it is as it travels, packed with
/// gzip, and the SHA-256 that has to have.
public struct PackFile: Sendable, Equatable {
    public let name: String
    public let bytes: Int64
    public let sha256: String
    let url: URL
    /// The name on this device, which carries the revision, so a newer one never meets an older file.
    let installedName: String
}

/// What is fetched as one: a file, and whatever other packs need beside theirs as well.
public struct FilePack: Sendable, Equatable, Identifiable {
    public let id: String
    let files: [PackFile]

    public var bytes: Int64 { files.reduce(0) { $0 + $1.bytes } }
}

/// Where a pack's download stands, for a bar or a ring.
public struct FilePackDownload: Sendable, Equatable {
    public var done: Int64
    public var total: Int64
    public var bytesPerSecond: Double
    public var isUnpacking = false

    public var fraction: Double { total > 0 ? min(1, Double(done) / Double(total)) : 0 }

    public var secondsLeft: Double {
        guard bytesPerSecond > 1 else { return .infinity }
        return Double(max(0, total - done)) / bytesPerSecond
    }
}

enum FilePackError: Error, Sendable, Equatable {
    case http(Int)
    case digest(String)
    case unpack(String)
    case cancelled
    case io(String)
}

/// Brings one published file to disk, telling how many bytes have arrived.
protocol FilePackFetching: Sendable {
    func fetch(_ url: URL, to destination: URL, quietly: Bool, progress: @escaping @Sendable (Int64) -> Void) async throws
}
