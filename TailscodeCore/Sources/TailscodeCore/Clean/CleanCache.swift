import Foundation

/// The model-tidied replies kept across launches, under Application Support beside the app's
/// other durable state. One small JSON file holds the accepted model versions, each keyed by the
/// reply's full identity (row key, stop, recipe, language, content digest) and the model that
/// wrote it, so reopening a chat draws the model's version at once and never asks for it again.
/// Reading happens once per launch on the first miss; writing is coalesced on a utility queue and
/// never touches the caller's thread or disk on anything but a model landing.
public final class CleanCache: @unchecked Sendable {
    public static let shared = CleanCache(url: defaultURL)
    public static let disabled = CleanCache(url: nil)
    public static let maxEntries = 1000
    private static let version = 1

    struct Stored: Codable, Sendable {
        var id: String
        var model: CleanResult
        var modelKey: String
        var touched: Double
    }

    private struct File: Codable {
        var version: Int
        var entries: [String: Stored]
    }

    private let url: URL?
    private let lock = NSLock()
    private let queue = DispatchQueue(label: "tailscode.clean-cache", qos: .utility)
    nonisolated(unsafe) private var entries: [String: Stored]?
    nonisolated(unsafe) private var dirty = false
    nonisolated(unsafe) private var queued = false

    private static var defaultURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)
            .first ?? FileManager.default.temporaryDirectory
        return base.appendingPathComponent("Tailscode", isDirectory: true)
            .appendingPathComponent("clean.json")
    }

    init(url: URL?) {
        self.url = url
    }

    /// The accepted model version held for this reply, if one was saved by this or an earlier
    /// launch.
    func lookup(id: String) -> Stored? {
        guard url != nil else { return nil }
        lock.lock()
        defer { lock.unlock() }
        var all = loadedLocked()
        guard var entry = all[id] else { return nil }
        entry.touched = Date().timeIntervalSince1970
        all[id] = entry
        entries = all
        return entry
    }

    /// Saves the model's accepted version for a reply and schedules the file write off this thread.
    func store(id: String, model: CleanResult, modelKey: String) {
        guard let url else { return }
        let now = Date().timeIntervalSince1970
        lock.lock()
        var all = loadedLocked()
        all[id] = Stored(id: id, model: model, modelKey: modelKey, touched: now)
        if all.count > Self.maxEntries + Self.maxEntries / 5 {
            Self.trim(&all)
        }
        entries = all
        dirty = true
        let schedule = !queued
        if schedule { queued = true }
        lock.unlock()
        guard schedule else { return }
        queue.async { [weak self] in self?.writePending(to: url) }
    }

    /// Forgets every saved model version, in memory and on disk.
    func clear() {
        guard let url else { return }
        lock.lock()
        entries = [:]
        dirty = true
        let schedule = !queued
        if schedule { queued = true }
        lock.unlock()
        guard schedule else { return }
        queue.async { [weak self] in self?.writePending(to: url) }
    }

    /// Writes whatever is owed now, for a check and for an exit path that wants the file landed.
    public func flush() {
        guard let url else { return }
        queue.sync {
            lock.lock()
            guard dirty else {
                lock.unlock()
                return
            }
            dirty = false
            let snapshot = entries ?? [:]
            lock.unlock()
            Self.write(snapshot, to: url)
        }
    }

    private func loadedLocked() -> [String: Stored] {
        if let entries { return entries }
        guard let url, let data = try? Data(contentsOf: url),
            let file = try? JSONDecoder().decode(File.self, from: data), file.version == Self.version
        else {
            entries = [:]
            return [:]
        }
        var all = file.entries.filter { $0.key == $0.value.id }
        if all.count > Self.maxEntries { Self.trim(&all) }
        entries = all
        return all
    }

    private func writePending(to url: URL) {
        lock.lock()
        queued = false
        guard dirty else {
            lock.unlock()
            return
        }
        dirty = false
        let snapshot = entries ?? [:]
        lock.unlock()
        Self.write(snapshot, to: url)
    }

    private static func trim(_ all: inout [String: Stored]) {
        let drop = all.count - maxEntries
        guard drop > 0 else { return }
        for key in all.sorted(by: { $0.value.touched < $1.value.touched }).prefix(drop).map(\.key) {
            all[key] = nil
        }
    }

    private static func write(_ snapshot: [String: Stored], to url: URL) {
        guard let data = try? JSONEncoder().encode(File(version: version, entries: snapshot))
        else { return }
        try? FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(
            to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
}

/// A stable content digest for a reply's cache identity: FNV-1a over its UTF-8 bytes, the same in
/// every process, so a cache written by one launch is read by the next and a rewrite of the same
/// length never reuses an older version.
enum CleanDigest {
    static func hex(of text: String) -> String {
        var hash: UInt64 = 0xcbf29ce484222325
        for byte in text.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x100000001b3
        }
        return String(hash, radix: 16)
    }
}
