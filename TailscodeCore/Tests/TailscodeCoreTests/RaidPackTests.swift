import CRaidArt
import Foundation
import Testing

@testable import TailscodeCore

/// The raid's art as the phone fetches it, against the art the desktops embed.
@Suite("The raid's pack")
struct RaidPackTests {
    @Test("what the phone fetches is the art the desktops carry, every file of it and byte for byte")
    func same() throws {
        let file = try Self.write(Self.packed())
        defer { try? FileManager.default.removeItem(at: file) }
        #expect(
            FilePackStore.sha256(of: file) == RaidPack.contents,
            "the art changed and the phone would still fetch the old: run scripts/raid-pack.py --upload and commit RaidPack+Published.swift")
        let shelf = try #require(PackShelf(file))
        #expect(shelf.names == RaidArtForTests.names)
        for name in RaidArtForTests.names {
            let bytes = try #require(shelf.bytes(name))
            #expect(bytes.elementsEqual(Self.embedded(name)), "\(name)")
            #expect(Int(bitPattern: bytes.baseAddress) % 16 == 0, "\(name)")
        }
        #expect(shelf.bytes("boss/nobody.rbm") == nil)
    }

    @Test("what it answers stays when the file is taken away")
    func outlivesItsFile() throws {
        let file = try Self.write(Self.packed(["music/camp.ogg"]))
        let shelf = try #require(PackShelf(file))
        try FileManager.default.removeItem(at: file)
        #expect(try #require(shelf.bytes("music/camp.ogg")).elementsEqual(Self.embedded("music/camp.ogg")))
    }

    @Test("a file that ends too soon, or is something else, is no pack", arguments: [0, 3, 11, 12, 20, 30, 200, 4_000])
    func refuses(length: Int) throws {
        let whole = Self.packed(["army/troops.jpg", "effects/buff.ogg"])
        let short = try Self.write(whole.prefix(length)), other = try Self.write(Data(repeating: 7, count: max(length, 1)))
        defer { [short, other].forEach { try? FileManager.default.removeItem(at: $0) } }
        #expect(PackShelf(short) == nil)
        #expect(PackShelf(other) == nil)
        #expect(PackShelf(short.appendingPathExtension("gone")) == nil)
    }

    private static func embedded(_ name: String) -> UnsafeRawBufferPointer {
        var length = 0
        let bytes = tailscode_raid_art(name, &length)
        return UnsafeRawBufferPointer(start: bytes, count: length)
    }

    private static func write(_ data: Data) throws -> URL {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("raid-\(UUID().uuidString).pack")
        try data.write(to: file)
        return file
    }

    /// A pack of `names`, laid as `scripts/raid-pack.py` lays it.
    private static func packed(_ names: Set<String> = RaidArtForTests.names) -> Data {
        let folders = ["army", "boss", "effects", "music"]
        let order = names.sorted { one, other in
            let (a, b) = (one.split(separator: "/"), other.split(separator: "/"))
            return a[0] == b[0] ? a[1].utf8.lexicographicallyPrecedes(b[1].utf8) : folders.firstIndex(of: String(a[0]))! < folders.firstIndex(of: String(b[0]))!
        }
        func word(_ value: Int) -> Data { withUnsafeBytes(of: UInt32(value).littleEndian) { Data($0) } }
        var at = 12 + order.reduce(0) { $0 + 12 + $1.utf8.count }
        var head = Data("TSPK".utf8) + word(1) + word(order.count), body = Data()
        for name in order {
            let bytes = embedded(name), gap = (16 - at % 16) % 16
            at += gap
            head += word(at) + word(bytes.count) + word(name.utf8.count) + Data(name.utf8)
            body += Data(count: gap) + Data(bytes)
            at += bytes.count
        }
        return head + body
    }
}
