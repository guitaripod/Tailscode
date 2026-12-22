import Foundation

/// A folder of files the app can do without, such as copies in Caches it can always fetch again,
/// kept small.
///
/// Copies nobody touched within `keep` go, then the least recently touched until the folder holds
/// at most `cap` bytes. The system may empty Caches whenever it likes; this keeps the app from
/// leaning on that.
public enum CacheDiet {
    /// - Parameter held: the names of copies something still needs, which stay whatever their age.
    public static func prune(
        _ folder: URL, keep: TimeInterval, cap: Int, holding held: Set<String> = [], now: Date = Date()
    ) {
        let keys: [URLResourceKey] = [.contentModificationDateKey, .fileSizeKey, .isRegularFileKey]
        let files =
            (try? FileManager.default.contentsOfDirectory(
                at: folder, includingPropertiesForKeys: keys)) ?? []
        var kept: [(url: URL, modified: Date, size: Int)] = []
        let cutoff = now.addingTimeInterval(-keep)
        for file in files {
            let values = try? file.resourceValues(forKeys: Set(keys))
            guard values?.isRegularFile != false else { continue }
            let modified = values?.contentModificationDate ?? .distantPast
            if modified < cutoff, !held.contains(file.lastPathComponent) {
                try? FileManager.default.removeItem(at: file)
            } else {
                kept.append((file, modified, values?.fileSize ?? 0))
            }
        }
        var total = kept.reduce(0) { $0 + $1.size }
        for file in kept.sorted(by: { $0.modified < $1.modified })
        where total > cap && !held.contains(file.url.lastPathComponent) {
            try? FileManager.default.removeItem(at: file.url)
            total -= file.size
        }
    }

    /// Marks a copy as just used, so it is the last to go.
    public static func touch(_ file: URL) {
        try? FileManager.default.setAttributes(
            [.modificationDate: Date()], ofItemAtPath: file.path)
    }

    /// The same for a copy that is read over and over, such as the tiles of a shelf: marked once a
    /// day, which is as finely as anything here is ever aged.
    public static func used(_ file: URL, now: Date = Date()) {
        guard let last = touched(file), now.timeIntervalSince(last) > 86_400 else { return }
        touch(file)
    }

    static func touched(_ file: URL) -> Date? {
        (try? FileManager.default.attributesOfItem(atPath: file.path))?[.modificationDate] as? Date
    }
}
