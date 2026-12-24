import Foundation

/// Words somebody typed into a search field, made ready to be looked for in many texts.
///
/// Foundation's case-insensitive `range(of:)` and `lowercased().contains` both make a copy of the
/// text they look through, and a search asks them of everything a turn printed on every key. This
/// reads the text's own bytes, eight at a time: each character of the words is known in either
/// case beforehand, a place is only looked at when its first two bytes could begin the words, and
/// nothing is allocated for a text. Accents are told apart and case is not, and words written with
/// composed accents are found in a text that spells them out (a file name from a Mac), and the
/// other way.
public struct TextNeedle: Sendable, Equatable {
    /// The words as they were asked for.
    public let words: String
    private let spellings: [Spelling]

    public init(_ words: String) {
        self.words = words
        let both = [words.precomposedStringWithCanonicalMapping, words.decomposedStringWithCanonicalMapping]
        spellings = both.compactMap(Spelling.init).reduce(into: []) { kept, spelling in
            if !kept.contains(spelling) { kept.append(spelling) }
        }
    }

    public var isEmpty: Bool { spellings.isEmpty }

    /// Whether `text` holds the words, in any case. Empty words are in nothing.
    public func isIn(_ text: String) -> Bool {
        guard !spellings.isEmpty else { return false }
        if let found = text.utf8.withContiguousStorageIfAvailable(isIn(bytes:)) { return found }
        var native = text
        return native.withUTF8(isIn(bytes:))
    }

    private func isIn(bytes: UnsafeBufferPointer<UInt8>) -> Bool {
        spellings.contains { $0.isIn(bytes) }
    }
}

extension TextNeedle {
    /// One way of writing the words down in bytes, with every character in either case.
    private struct Spelling: Sendable, Equatable {
        /// For each character, the bytes of each case it has.
        private let characters: [[[UInt8]]]
        /// The fewest bytes a text must still have for the words to fit.
        private let shortest: Int
        private let first: Lane
        private let second: Lane

        init?(_ words: String) {
            guard !words.isEmpty else { return nil }
            let characters = words.unicodeScalars.map(Self.cases)
            self.characters = characters
            shortest = characters.reduce(0) { $0 + ($1.map(\.count).min() ?? 0) }
            first = Lane(characters[0].map { $0[0] })
            var following = characters[0].filter { $0.count > 1 }.map { $0[1] }
            if characters[0].contains(where: { $0.count == 1 }) {
                following = characters.count > 1 ? following + characters[1].map { $0[0] } : []
            }
            second = Lane(following)
        }

        private static func cases(of scalar: Unicode.Scalar) -> [[UInt8]] {
            var out = [Array(String(scalar).utf8)]
            for other in [scalar.properties.lowercaseMapping, scalar.properties.uppercaseMapping] {
                let bytes = Array(other.utf8)
                if !out.contains(bytes) { out.append(bytes) }
            }
            return out
        }

        func isIn(_ bytes: UnsafeBufferPointer<UInt8>) -> Bool {
            guard let base = bytes.baseAddress, bytes.count >= shortest else { return false }
            let raw = UnsafeRawPointer(base)
            let lastStart = bytes.count - shortest
            var at = 0
            while at + 9 <= bytes.count, at <= lastStart {
                var places = first.places(in: raw.loadUnaligned(fromByteOffset: at, as: UInt64.self))
                if places != 0 {
                    places &= second.places(in: raw.loadUnaligned(fromByteOffset: at + 1, as: UInt64.self))
                }
                while places != 0 {
                    if stands(at: at + places.trailingZeroBitCount / 8, in: bytes) { return true }
                    places &= places - 1
                }
                at += 8
            }
            while at <= lastStart {
                if stands(at: at, in: bytes) { return true }
                at += 1
            }
            return false
        }

        private func stands(at start: Int, in bytes: UnsafeBufferPointer<UInt8>) -> Bool {
            var at = start
            for cases in characters {
                guard let spelled = cases.first(where: { Self.holds($0, at: at, in: bytes) }) else { return false }
                at += spelled.count
            }
            return true
        }

        private static func holds(_ spelled: [UInt8], at start: Int, in bytes: UnsafeBufferPointer<UInt8>) -> Bool {
            guard start + spelled.count <= bytes.count else { return false }
            for index in spelled.indices where bytes[start + index] != spelled[index] { return false }
            return true
        }
    }

    /// The bytes that may stand at one place of the words, looked for in eight places at once.
    private struct Lane: Sendable, Equatable {
        private static let low: UInt64 = 0x7F7F_7F7F_7F7F_7F7F
        private static let high: UInt64 = 0x8080_8080_8080_8080
        private let one: UInt64
        private let other: UInt64
        /// None are known, or more than two: every place has to be looked at.
        private let takesAny: Bool

        init(_ bytes: [UInt8]) {
            let unique = Set(bytes)
            takesAny = unique.isEmpty || unique.count > 2
            one = UInt64(unique.min() ?? 0) &* 0x0101_0101_0101_0101
            other = UInt64(unique.max() ?? 0) &* 0x0101_0101_0101_0101
        }

        /// The top bit of every byte of `word` that is one of these.
        @inline(__always)
        func places(in word: UInt64) -> UInt64 {
            guard !takesAny else { return Self.high }
            return (Self.zeros(word ^ one) | Self.zeros(word ^ other)).littleEndian
        }

        @inline(__always)
        private static func zeros(_ word: UInt64) -> UInt64 {
            ~(((word & low) &+ low) | word | low)
        }
    }
}
