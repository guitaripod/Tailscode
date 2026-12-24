import CodingAgentKit
import Foundation
import TailscodeCore

/// The bytes of every picture the transcript has shown, on disk: a conversation reopened shows
/// its pictures from the first frame instead of re-crossing the tailnet for each one, and a
/// bridge that takes thirty seconds to answer costs each picture exactly once. Filed by
/// `PictureFiling`, so each version of a file an agent writes over and over is a picture of its own.
///
/// The transcript keeps only previews in memory, so these files are also where the gallery's
/// original, a copy and a save read from. They are mapped, never read into memory whole.
enum ImageCache {
    private static let keep: TimeInterval = 30 * 86_400
    private static let cap = 256 << 20
    private static let pruneEvery = 16
    private static let pruneInterval: TimeInterval = 10
    private static let touchInterval: TimeInterval = 600

    private final class Bookkeeping: @unchecked Sendable {
        let lock = NSLock()
        var savesSincePrune = 0
        var lastPrune = Date.distantPast
        var pruning = false
        var touched: [String: Date] = [:]
    }

    private static let bookkeeping = Bookkeeping()
    private static let pruneQueue = DispatchQueue(label: "tailscode.image-cache.prune", qos: .utility)

    private static var directory: URL {
        let base = ProcessInfo.processInfo.environment["XDG_CACHE_HOME"].map {
            URL(fileURLWithPath: $0)
        } ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".cache")
        return base.appendingPathComponent("tailscode/images", isDirectory: true)
    }

    /// How much room the kept pictures take on disk.
    static func bytesUsed() -> Int {
        let files =
            (try? FileManager.default.contentsOfDirectory(
                at: directory, includingPropertiesForKeys: [.fileSizeKey],
                options: .skipsHiddenFiles)) ?? []
        return files.reduce(0) {
            $0 + ((try? $1.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        }
    }

    /// Lets go of every kept picture. They are copies of what the servers hold, fetched again the
    /// next time a row asks for one.
    static func clear() {
        try? FileManager.default.removeItem(at: directory)
        bookkeeping.lock.lock()
        bookkeeping.touched = [:]
        bookkeeping.lock.unlock()
    }

    static func identity(for reference: FileReference) -> String? { PictureFiling.name(of: reference) }

    static func exists(_ reference: FileReference) -> Bool {
        guard let identity = identity(for: reference) else { return false }
        return FileManager.default.fileExists(
            atPath: directory.appendingPathComponent(identity).path)
    }

    static func load(_ reference: FileReference) -> Data? {
        identity(for: reference).flatMap(read)
    }

    /// A copy filed by path alone, by a build from before each version had a name of its own: what
    /// is left of a picture whose server no longer has it.
    static func loadOlder(_ reference: FileReference) -> Data? {
        PictureFiling.olderName(of: reference).flatMap(read)
    }

    private static func read(_ identity: String) -> Data? {
        let file = directory.appendingPathComponent(identity)
        guard let data = try? Data(contentsOf: file, options: .mappedIfSafe) else { return nil }
        touch(file, identity: identity)
        return data
    }

    static func save(_ data: Data, for reference: FileReference) {
        guard let identity = identity(for: reference) else { return }
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try? data.write(to: directory.appendingPathComponent(identity), options: .atomic)
        schedulePrune()
    }

    /// A picture being looked at is refreshed so it outlives the ones that are not, but a file
    /// already refreshed this session is not touched again: a transcript that rebuilds a row a
    /// hundred times does not ask the filesystem a hundred times.
    private static func touch(_ file: URL, identity: String) {
        let now = Date()
        bookkeeping.lock.lock()
        let recent = bookkeeping.touched[identity].map { now.timeIntervalSince($0) < touchInterval } ?? false
        if !recent { bookkeeping.touched[identity] = now }
        bookkeeping.lock.unlock()
        guard !recent else { return }
        try? FileManager.default.setAttributes([.modificationDate: now], ofItemAtPath: file.path)
    }

    /// Pruning lists the directory and stats every file, so it runs at most once at a time, off
    /// the caller's thread, and only after enough saves or enough time to be worth it — a burst
    /// of a hundred pictures landing costs a handful of listings, not a hundred.
    private static func schedulePrune() {
        bookkeeping.lock.lock()
        bookkeeping.savesSincePrune += 1
        let due = !bookkeeping.pruning
            && (bookkeeping.savesSincePrune >= pruneEvery
                || Date().timeIntervalSince(bookkeeping.lastPrune) >= pruneInterval)
        if due {
            bookkeeping.pruning = true
            bookkeeping.savesSincePrune = 0
        }
        bookkeeping.lock.unlock()
        guard due else { return }
        pruneQueue.async {
            CacheDiet.prune(directory, keep: keep, cap: cap)
            bookkeeping.lock.lock()
            bookkeeping.pruning = false
            bookkeeping.lastPrune = Date()
            bookkeeping.lock.unlock()
        }
    }
}
