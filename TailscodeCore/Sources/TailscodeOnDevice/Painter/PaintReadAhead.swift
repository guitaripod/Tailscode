#if canImport(CoreAI)
import Foundation

/// Brings a part's weights into memory ahead of the framework, which faults them in a page at a
/// time and spends most of an opening waiting for the disk.
enum PaintReadAhead {
    private static let chunk = 8 << 20

    /// Reads the files through once, many stretches at a time, keeping nothing.
    static func read(_ files: [URL]) {
        for file in files {
            let handle = open(file.path, O_RDONLY)
            guard handle >= 0 else { continue }
            defer { close(handle) }
            let size = Int(lseek(handle, 0, SEEK_END))
            DispatchQueue.concurrentPerform(iterations: (size + chunk - 1) / chunk) { index in
                withUnsafeTemporaryAllocation(byteCount: chunk, alignment: 16_384) { space in
                    _ = pread(handle, space.baseAddress, chunk, off_t(index * chunk))
                }
            }
        }
    }

    /// The large files of a part.
    static func weights(in folder: URL) -> [URL] {
        let keys: [URLResourceKey] = [.fileSizeKey]
        let walk = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: keys)
        return (walk?.compactMap { $0 as? URL } ?? []).filter {
            size(of: $0) > chunk
        }
    }

    static func size(of file: URL) -> Int {
        (try? file.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
    }

    /// The same files where the system put them when it first opened the part, which is what it
    /// reads from then on. They are filed under the hash of the model the part was compiled from;
    /// a system that files them elsewhere is only slower.
    static func opened(from part: URL) -> [URL] {
        guard
            let hash = try? Data(contentsOf: part.appendingPathComponent("main.hash")),
            let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
        else { return [] }
        let name = hash.map { String(format: "%02x", $0) }.joined()
        let root = caches.appendingPathComponent("coreai-cache")
        let builds = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        return builds.flatMap { build in
            (try? FileManager.default.contentsOfDirectory(at: build, includingPropertiesForKeys: nil)) ?? []
        }.flatMap { weights(in: $0.appendingPathComponent(name)) }
    }
}
#endif
