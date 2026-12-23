import Foundation

#if canImport(Darwin)
    import Darwin
#elseif canImport(Glibc)
    import Glibc
#elseif canImport(Musl)
    import Musl
#endif

/// Looks for many file names in many texts at once.
///
/// Every name has a stem and an extension, and prose holds few full stops that an extension
/// follows, so the bytes are read from one full stop to the next and a name is compared only
/// where its extension stands, from its last letter backwards. Asking each text for each name
/// instead walks the text a grapheme at a time for every one of them. A name that is not plain
/// ASCII can be written in more than one way (an "ä" is one scalar or two), so a text its
/// extension stands in is asked for it the way strings compare.
struct NameSearch {
    private struct Wanted {
        let name: String
        let stem: [UInt8]
        let isPlain: Bool
    }

    private var wanted: [[UInt8]: [Wanted]] = [:]

    /// Names without an extension are in no text.
    init(_ names: [String]) {
        for name in names {
            let bytes = Array(name.utf8)
            guard let dot = bytes.lastIndex(of: UInt8(ascii: ".")) else { continue }
            wanted[Array(bytes[(dot + 1)...]), default: []].append(
                Wanted(
                    name: name, stem: Array(bytes[..<dot]),
                    isPlain: bytes.allSatisfy { $0 < 0x80 }))
        }
    }

    var isDone: Bool { wanted.isEmpty }

    /// The names `text` holds, which are not looked for again.
    mutating func take(from text: String) -> [String] {
        guard !isDone else { return [] }
        var text = text
        var found: [String] = []
        var unsure: [[UInt8]: Bool] = [:]
        text.withUTF8 { bytes in
            guard let base = bytes.baseAddress else { return }
            var at = 0
            while at < bytes.count, !wanted.isEmpty,
                let stop = memchr(base + at, Int32(UInt8(ascii: ".")), bytes.count - at)
            {
                let dot = base.distance(to: stop.assumingMemoryBound(to: UInt8.self))
                at = dot + 1
                for ending in Array(wanted.keys) where Self.stands(ending, in: bytes, at: at) {
                    wanted[ending]?.removeAll { name in
                        guard name.isPlain else {
                            unsure[ending] = true
                            return false
                        }
                        guard dot >= name.stem.count,
                            Self.stands(name.stem, in: bytes, at: dot - name.stem.count)
                        else { return false }
                        found.append(name.name)
                        return true
                    }
                    if wanted[ending]?.isEmpty == true { wanted[ending] = nil }
                }
            }
        }
        for ending in unsure.keys {
            wanted[ending]?.removeAll { name in
                guard !name.isPlain, text.contains(name.name) else { return false }
                found.append(name.name)
                return true
            }
            if wanted[ending]?.isEmpty == true { wanted[ending] = nil }
        }
        return found
    }

    private static func stands(
        _ word: [UInt8], in bytes: UnsafeBufferPointer<UInt8>, at start: Int
    ) -> Bool {
        guard start >= 0, start + word.count <= bytes.count else { return false }
        var index = word.count - 1
        while index >= 0 {
            guard bytes[start + index] == word[index] else { return false }
            index -= 1
        }
        return true
    }
}
