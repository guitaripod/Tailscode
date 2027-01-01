import CodingAgentKit
import Foundation
import Testing

@testable import TailscodeCore

private let mega = 1 << 20

@Suite("What downloads keep on the disk")
struct DownloadShelfTests {
    private let base: URL
    private let shelf: DownloadShelf

    init() throws {
        base = FileManager.default.temporaryDirectory.appendingPathComponent("shelf-\(UUID().uuidString)")
        shelf = DownloadShelf(
            root: base.appendingPathComponent("parts"), downloads: base.appendingPathComponent("Downloads"),
            shared: base.appendingPathComponent("shared"))
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
    }

    private func record(_ id: String = "one", _ landing: DownloadLanding = .files, name: String = "film.mp4") -> DownloadRecord {
        DownloadRecord(id: id, profileID: "arch", file: FileReference(path: "/r/" + name, url: "/files/raw"), name: name, landing: landing)
    }

    private func bytes(_ count: Int) -> Data {
        var value: UInt64 = 1
        var data = Data(capacity: count + 8)
        while data.count < count {
            value = value &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            withUnsafeBytes(of: value) { data.append(contentsOf: $0) }
        }
        return data.prefix(count)
    }

    private func hand(_ data: Data) throws -> URL {
        let file = base.appendingPathComponent(UUID().uuidString)
        try data.write(to: file)
        return file
    }

    private func count(_ folder: URL) -> Int { ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).count }

    /// Plays the client: every piece handed over, in the order given, written and told to the machine.
    private func fetch(_ data: Data, into record: inout DownloadRecord, order: [Int]) throws {
        let plan = try #require(record.plan)
        for index in order {
            try shelf.take(hand(data[plan.range(of: index)]), as: index, in: record.folder)
            try shelf.write(index, in: record.folder, plan: plan)
            _ = DownloadMachine.apply(.pieceWritten(index, cut: record.cut), to: &record)
        }
    }

    @Test("pieces in any order make the file, byte for byte, with nothing left behind")
    func joins() throws {
        defer { try? FileManager.default.removeItem(at: base) }
        let data = bytes(17 * mega + 11)
        var record = record()
        _ = DownloadMachine.apply(.sized(total: data.count, version: "v"), to: &record)
        try fetch(data, into: &record, order: [3, 0, 4, 1, 2])
        #expect(record.phase == .finishing)
        let landed = try shelf.settle(record)
        #expect(try Data(contentsOf: landed) == data)
        #expect(landed.lastPathComponent == "film.mp4")
        shelf.discard(record.id)
        #expect(count(shelf.root) == 0)
    }

    @Test("a file that is lent out is still held until the download is over")
    func lends() throws {
        defer { try? FileManager.default.removeItem(at: base) }
        var record = record("one", .photos)
        let source = try hand(bytes(5_000))
        record.holdWhole(try shelf.adopt(source, for: record))
        #expect(DownloadMachine.apply(.sized(total: 5_000, version: nil), to: &record) == [.land])
        let lent = try shelf.lent(record)
        #expect(lent.lastPathComponent == "film.mp4")
        try FileManager.default.removeItem(at: lent)
        #expect(try Data(contentsOf: shelf.finished(record)) == Data(contentsOf: source))
    }

    @Test("what is still written of an earlier cut never reaches the new one")
    func cuts() throws {
        defer { try? FileManager.default.removeItem(at: base) }
        var record = record()
        _ = DownloadMachine.apply(.sized(total: 8 * mega, version: "a"), to: &record)
        let old = record
        _ = DownloadMachine.apply(.pieceFailed(0, cut: record.cut, .changed), to: &record)
        _ = DownloadMachine.apply(.sized(total: 8 * mega, version: "b"), to: &record)
        try shelf.take(hand(bytes(4 * mega)), as: 1, in: old.folder)
        try shelf.write(1, in: old.folder, plan: #require(old.plan))
        #expect(!shelf.holdsPieces(of: record))
        shelf.discard(record.id)
        #expect(count(shelf.root) == 0)
    }

    @Test("a process that ends between taking a piece and writing it picks it up again")
    func resumes() throws {
        defer { try? FileManager.default.removeItem(at: base) }
        let data = bytes(12 * mega)
        var before = record()
        _ = DownloadMachine.apply(.sized(total: data.count, version: "v"), to: &before)
        try fetch(data, into: &before, order: [1])
        let plan = try #require(before.plan)
        try shelf.take(hand(data[plan.range(of: 2)]), as: 2, in: before.folder)
        try shelf.save([before])

        var after = try #require(shelf.load().first)
        #expect(after == before)
        #expect(shelf.waiting(in: after.folder) == [2])
        try shelf.write(2, in: after.folder, plan: plan)
        _ = DownloadMachine.apply(.pieceWritten(2, cut: after.cut), to: &after)
        #expect(DownloadMachine.apply(.cameBack(underWay: []), to: &after) == [.fetch([0], after: 0)])
        try fetch(data, into: &after, order: [0])
        #expect(try Data(contentsOf: shelf.settle(after)) == data)
    }

    @Test("a piece of the wrong length is never written, nor a file of the wrong length kept")
    func refuses() throws {
        defer { try? FileManager.default.removeItem(at: base) }
        var record = record()
        _ = DownloadMachine.apply(.sized(total: 8 * mega, version: nil), to: &record)
        try shelf.take(hand(bytes(100)), as: 0, in: record.folder)
        #expect(throws: (any Error).self) { try shelf.write(0, in: record.folder, plan: record.plan!) }
        #expect(throws: (any Error).self) { try shelf.finished(record) }
    }

    @Test("a name that is taken is never written over")
    func names() throws {
        defer { try? FileManager.default.removeItem(at: base) }
        for (id, expected) in [("a", "film.mp4"), ("b", "film 2.mp4"), ("c", "film 3.mp4")] {
            var record = record(id)
            _ = DownloadMachine.apply(.sized(total: 0, version: nil), to: &record)
            let landed = try shelf.settle(record)
            #expect(landed.lastPathComponent == expected)
            _ = DownloadMachine.apply(.landed(as: landed.lastPathComponent), to: &record)
            #expect(shelf.place(of: record)?.lastPathComponent == expected)
        }
    }

    @Test("a name from a server stays inside the folder", arguments: [
        ("../../etc/passwd", "passwd"), ("/r/film.mp4", "film.mp4"), (".hidden", "_hidden"), ("..", "_."), ("", "file"),
        ("a:b\nc.txt", "a_b_c.txt"), ("kuva ä.png", "kuva ä.png"),
    ])
    func safe(_ given: String, _ expected: String) { #expect(DownloadRecord.safeName(given) == expected) }

    @Test("a very long name keeps its ending")
    func longNames() {
        let name = DownloadRecord.safeName(String(repeating: "ä", count: 400) + ".mp4")
        #expect(name.utf8.count <= 200)
        #expect(name.hasSuffix(".mp4"))
    }

    private func stopped(_ id: String, bytes size: Int, days: Double, now: Date) throws -> DownloadRecord {
        var record = record(id)
        _ = DownloadMachine.apply(.sized(total: size * 2, version: nil), to: &record)
        record.pieceSize = size
        try shelf.take(hand(Data(count: size)), as: 0, in: record.folder)
        try shelf.write(0, in: record.folder, plan: record.plan!)
        _ = DownloadMachine.apply(.pieceWritten(0, cut: record.cut), to: &record)
        _ = DownloadMachine.apply(.pause, to: &record)
        try FileManager.default.setAttributes(
            [.modificationDate: now.addingTimeInterval(-days * 86_400)],
            ofItemAtPath: shelf.root.appendingPathComponent(record.folder).appendingPathComponent("whole.part").path)
        return record
    }

    @Test("what a stopped download holds goes after a week, one under way keeps its own, and strays go at once")
    func prunes() throws {
        defer { try? FileManager.default.removeItem(at: base) }
        let now = Date()
        let old = try stopped("old", bytes: 1_000, days: 8, now: now)
        let new = try stopped("new", bytes: 1_000, days: 6, now: now)
        var active = try stopped("active", bytes: 1_000, days: 20, now: now)
        active.phase = .running
        try FileManager.default.createDirectory(at: shelf.root.appendingPathComponent("stray"), withIntermediateDirectories: true)
        let kept = shelf.prune([old, new, active], now: now)
        #expect(kept.map(\.id) == ["old", "new", "active"])
        #expect(kept.map(\.pieces) == [[], [0], [0]])
        #expect(count(shelf.root) == 2)
    }

    @Test("shared copies go after a day and what was saved stays for good")
    func sharedCopies() throws {
        defer { try? FileManager.default.removeItem(at: base) }
        let now = Date()
        for folder in [shelf.shared, shelf.downloads] {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            for (name, days) in [("old", 2.0), ("new", 0.5)] {
                let file = folder.appendingPathComponent(name)
                try Data(count: 10).write(to: file)
                try FileManager.default.setAttributes(
                    [.modificationDate: now.addingTimeInterval(-days * 86_400)], ofItemAtPath: file.path)
            }
        }
        _ = shelf.prune([], now: now)
        #expect(count(shelf.shared) == 1)
        #expect(count(shelf.downloads) == 2)
    }

    @Test("the ledger forgets what is long over and never what is not")
    func forgets() {
        let now = Date()
        let records = (0..<100).map { index in
            var record = record("\(index)")
            record.phase = index < 5 ? .paused : .done
            record.askedAt = now.addingTimeInterval(-400 * 86_400)
            record.endedAt = index < 5 ? nil : now.addingTimeInterval(-Double(index) * 3_600)
            return record
        }
        let kept = DownloadShelf.remember(records, now: now)
        #expect(kept.count == 65)
        #expect(kept.prefix(5).allSatisfy { $0.phase == .paused })
        #expect(DownloadShelf.remember(records, now: now.addingTimeInterval(40 * 86_400)).count == 5)
    }

    @Test("one line of the ledger that cannot be read costs only itself")
    func ledger() throws {
        defer { try? FileManager.default.removeItem(at: base) }
        try shelf.save([record("a"), record("b")])
        let file = shelf.root.appendingPathComponent("ledger.json")
        var lines = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [[String: Any]])
        lines[0]["phase"] = "teleporting"
        try JSONSerialization.data(withJSONObject: lines).write(to: file)
        #expect(shelf.load().map(\.id) == ["b"])
    }
}

@Suite("What a download says")
struct DownloadWordsTests {
    private func reading(_ phase: DownloadPhase, received: Int = 400_000_000, rate: Double? = 40_000_000, quiet: Bool = false) -> DownloadReading {
        var record = DownloadRecord(
            id: "one", profileID: "arch", file: FileReference(path: "/r/film.mp4", url: "/files/raw"), name: "film.mp4", landing: .photos)
        record.total = 1_700_000_000
        record.pieceSize = DownloadPieces.size(for: 1_700_000_000)
        record.phase = phase
        return DownloadReading(record, received: received, rate: rate, isQuiet: quiet)
    }

    @Test("a list says how far on one line and how fast on the next, and keeps the second before it is known")
    func twoLines() {
        var going = reading(.running)
        going.rate = 10_000_000
        let lines = DownloadWords.lines(going).split(separator: "\n", omittingEmptySubsequences: false)
        #expect(lines.count == 2)
        #expect(lines[0].hasSuffix("%"))
        #expect(lines[1].contains("/s"))
        going.rate = nil
        #expect(DownloadWords.lines(going).split(separator: "\n").count == 2)
        going.isQuiet = true
        #expect(DownloadWords.lines(going).split(separator: "\n").count == 2)
        #expect(!DownloadWords.lines(reading(.paused)).contains("\n"))
    }

    @Test("a running one says how much, how fast and how long, and a waiting one only that it waits")
    func lines() {
        let line = DownloadWords.line(reading(.running))
        #expect(line.contains("/s"))
        #expect(line.hasSuffix("less than a minute left"))
        #expect(DownloadWords.line(reading(.running, rate: 5_000_000)).hasSuffix("about 4m left"))
        #expect(!DownloadWords.line(reading(.running, quiet: true)).contains("/s"))
        #expect(DownloadWords.percent(0.9999) == "99%")
    }

    @Test("the card leads with what runs, and says how many more there are")
    func cardOrder() {
        var readings = [reading(.done), reading(.paused), reading(.running, rate: 1_000), reading(.running)]
        for index in readings.indices { readings[index].record = readings[index].record.renamed("\(index)") }
        let card = DownloadCard(readings, now: Date(timeIntervalSinceReferenceDate: 1_000))
        #expect(card.items.map(\.id) == ["3", "2", "1"])
        #expect(card.more == 1)
        let span = card.items[0].span
        #expect(span?.lowerBound == Date(timeIntervalSinceReferenceDate: 990))
        #expect(card.items[2].span == nil)
    }

    @Test("what a server writes over the card is read back")
    func cardContract() throws {
        let card = DownloadCard([reading(.running)], now: Date(timeIntervalSinceReferenceDate: 1_000))
        var state = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(card)) as? [String: Any])
        var items = try #require(state["items"] as? [[String: Any]])
        items[0]["received"] = 900_000_000
        items[0]["rate"] = 12.5
        items[0]["phase"] = "waiting"
        items[0]["at"] = 1_010.5
        state["items"] = items
        let data = try JSONSerialization.data(withJSONObject: state)
        let read = try JSONDecoder().decode(DownloadCard.self, from: data)
        #expect(read.items[0].received == 900_000_000)
        #expect(read.items[0].phase == .waiting)
        #expect(read.items[0].at == Date(timeIntervalSinceReferenceDate: 1_010.5))
        #expect(data.count < 1_000)
    }
}

extension DownloadRecord {
    fileprivate func renamed(_ id: String) -> DownloadRecord {
        var copy = DownloadRecord(id: id, profileID: profileID, file: file, name: name, landing: landing)
        copy.total = total
        copy.pieceSize = pieceSize
        copy.phase = phase
        return copy
    }
}
