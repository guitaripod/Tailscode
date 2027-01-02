#if canImport(CoreAI)
import Foundation

/// The tokenizer of a painter's text encoder, read straight out of one mapped file.
///
/// A `tokenizer.json` is 11 MB of text that takes longer to parse than a picture takes to decode.
/// `scripts/device-image/words.py` writes the same merges as sorted tables, which are searched in
/// place, so opening one costs nothing and holds nothing.
struct PaintWords: Sendable {
    enum Failure: Error { case unreadable }

    private static let magic: UInt32 = 0x3157_5054
    private static let header = 16

    private let data: Data
    private let merges: Int

    init(contentsOf url: URL) throws {
        data = try Data(contentsOf: url, options: .alwaysMapped)
        guard data.count >= Self.header else { throw Failure.unreadable }
        let head = data.withUnsafeBytes { bytes in
            (0..<2).map { bytes.loadUnaligned(fromByteOffset: $0 * 4, as: UInt32.self) }
        }
        merges = Int(head[1])
        let size = Self.header + merges * 16 + 256 * 4
        guard head[0] == Self.magic, data.count == size else { throw Failure.unreadable }
    }

    /// The ids of a stretch that is merged as one, which is a word.
    func ids(of stretch: some StringProtocol) -> [Int32] {
        data.withUnsafeBytes { bytes in
            let tables = Tables(bytes: bytes, merges: merges)
            return tables.merged(stretch.utf8.map { tables.bytes[Int($0)] })
        }
    }

    private struct Tables {
        let keys: UnsafeBufferPointer<UInt64>
        let ranks: UnsafeBufferPointer<UInt32>
        let results: UnsafeBufferPointer<UInt32>
        let bytes: UnsafeBufferPointer<UInt32>

        init(bytes raw: UnsafeRawBufferPointer, merges: Int) {
            var at = PaintWords.header
            func table<T>(_ type: T.Type, _ count: Int) -> UnsafeBufferPointer<T> {
                defer { at += count * MemoryLayout<T>.stride }
                return UnsafeBufferPointer(
                    start: raw.baseAddress!.advanced(by: at).assumingMemoryBound(to: type), count: count)
            }
            keys = table(UInt64.self, merges)
            ranks = table(UInt32.self, merges)
            results = table(UInt32.self, merges)
            bytes = table(UInt32.self, 256)
        }

        func merged(_ seeds: [UInt32]) -> [Int32] {
            var ids = seeds
            var found = zip(ids, ids.dropFirst()).map { merge(of: $0, $1) }
            while let best = found.indices.min(by: { rank(found[$0]) < rank(found[$1]) }),
                let merge = found[best]
            {
                ids[best] = results[merge]
                ids.remove(at: best + 1)
                found.remove(at: best)
                if best > 0 { found[best - 1] = self.merge(of: ids[best - 1], ids[best]) }
                if best < found.count { found[best] = self.merge(of: ids[best], ids[best + 1]) }
            }
            return ids.map { Int32(bitPattern: $0) }
        }

        private func rank(_ merge: Int?) -> UInt32 { merge.map { ranks[$0] } ?? .max }

        private func merge(of left: UInt32, _ right: UInt32) -> Int? {
            Self.search(keys, UInt64(left) << 32 | UInt64(right))
        }

        private static func search<T: Comparable>(_ table: UnsafeBufferPointer<T>, _ value: T) -> Int? {
            var low = 0
            var high = table.count
            while low < high {
                let middle = (low + high) / 2
                if table[middle] < value { low = middle + 1 } else { high = middle }
            }
            return low < table.count && table[low] == value ? low : nil
        }
    }
}
#endif
