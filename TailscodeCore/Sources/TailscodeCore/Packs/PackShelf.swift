import Foundation

/// Many files in one, as `scripts/raid-pack.py` lays them: a list of names with where each begins and how long it is, then
/// the files, each on a boundary of sixteen bytes. It is mapped, never read whole, and what it answers stays where it is
/// for as long as this does, even when the file itself is taken away.
final class PackShelf: @unchecked Sendable {
    private let file: NSData
    private let places: [String: Range<Int>]

    /// Nil when the file is not there, or is not one of these from its first byte to its last.
    init?(_ url: URL) {
        guard let file = try? NSData(contentsOf: url, options: .alwaysMapped), file.length > 12 else { return nil }
        let raw = UnsafeRawBufferPointer(start: file.bytes, count: file.length)
        guard raw.prefix(4).elementsEqual("TSPK".utf8), raw.loadUnaligned(fromByteOffset: 4, as: UInt32.self).littleEndian == 1 else { return nil }
        var at = 12, places: [String: Range<Int>] = [:]
        for _ in 0..<raw.loadUnaligned(fromByteOffset: 8, as: UInt32.self).littleEndian {
            guard at + 12 <= raw.count else { return nil }
            let word = { (offset: Int) in Int(raw.loadUnaligned(fromByteOffset: at + offset, as: UInt32.self).littleEndian) }
            let start = word(0), count = word(4), letters = word(8)
            guard at + 12 + letters <= raw.count, start + count <= raw.count else { return nil }
            places[String(decoding: raw[at + 12..<at + 12 + letters], as: UTF8.self)] = start..<start + count
            at += 12 + letters
        }
        self.file = file
        self.places = places
    }

    var names: Set<String> { Set(places.keys) }

    func bytes(_ name: String) -> UnsafeRawBufferPointer? {
        places[name].map { UnsafeRawBufferPointer(start: file.bytes + $0.lowerBound, count: $0.count) }
    }
}
