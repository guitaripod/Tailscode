import Foundation
import Testing

@testable import TailscodeCore

/// What the queue does with a picture the device paints itself: it lands, it fails in words, it stops
/// when it is taken back, and it waits while the app is behind others.
@Suite("The device's own painter, through the queue")
struct DeviceImageGenTests {
    /// Answers each picture as it is told to, and counts how often it was asked.
    private final class Engine: DeviceImageEngine, @unchecked Sendable {
        private let lock = NSLock()
        private var asked: [UInt64] = []
        private var expected = 0
        private let answer: @Sendable (ImageGenJob, Int) async throws -> Data

        init(_ answer: @escaping @Sendable (ImageGenJob, Int) async throws -> Data) { self.answer = answer }

        var isReady: Bool { true }
        var seeds: [UInt64] { lock.withLock { asked } }
        var expectations: Int { lock.withLock { expected } }

        func expect() { lock.withLock { expected += 1 } }

        func paint(
            _ job: ImageGenJob, progress: @escaping @Sendable (ImageGenProgress) -> Void
        ) async throws -> Data {
            let time = lock.withLock { () -> Int in
                asked.append(job.seed)
                return asked.count
            }
            progress(ImageGenProgress(stage: .painting, step: 1, steps: DeviceImageGen.steps))
            return try await answer(job, time)
        }
    }

    private static func folder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("device-image-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    private static func queue(in folder: URL, _ engine: Engine) -> (ImageGenQueue, PictureRecorder) {
        let queue = ImageGenQueue(
            ledger: ImageGenLedger(folder: folder), readiness: MediaReadiness(), shelve: { _, _ in nil },
            vault: { $0 == .device ? Self.vault(in: folder) : nil })
        let heard = PictureRecorder()
        queue.listen(ImageGenQueue.mainOwner) { heard.hear($0) }
        queue.setDeviceEngine(engine)
        return (queue, heard)
    }

    private static func vault(in folder: URL) -> PictureVault {
        PictureVault(
            .device, folder: folder.appendingPathComponent("device", isDirectory: true),
            ledger: ImageGenLedger(folder: folder))
    }

    private static func ask(_ queue: ImageGenQueue, _ seeds: [UInt64]) -> [ImageGenJob] {
        queue.ask(PictureBench.words("a red door"), seeds: seeds, on: DeviceImageGen.endpoint)
    }

    @Test("Each lands in turn with the bytes it was given, and says the steps it really took")
    func lands() async throws {
        let engine = Engine { job, _ in Data("picture \(job.seed)".utf8) }
        let (queue, heard) = try Self.queue(in: Self.folder(), engine)
        defer { queue.rest() }
        _ = Self.ask(queue, [7, 8])
        #expect(await settled { heard.landings.count == 2 })
        #expect(engine.seeds == [7, 8])
        #expect(heard.landings.map { String(decoding: $0.data, as: UTF8.self) } == ["picture 7", "picture 8"])
        #expect(heard.landings.allSatisfy { $0.picture.steps == DeviceImageGen.steps })
        #expect(queue.everything.isEmpty)
    }

    @Test("What it painted is kept for good, as the tile it was while it was painted, until somebody deletes it")
    func isKept() async throws {
        let folder = try Self.folder()
        let engine = Engine { _, _ in Data("picture".utf8) }
        let (queue, heard) = try Self.queue(in: folder, engine)
        defer { queue.rest() }
        let job = try #require(Self.ask(queue, [7]).first)
        #expect(await settled { heard.landings.count == 1 })
        let vault = Self.vault(in: folder)
        let kept = try #require(vault.pictures.first)
        #expect(ImageGenExhibit.made(kept).id == job.expectedItem.id && kept.source == .device && kept.isOnlyHere)
        #expect(kept.prompt == job.ask.prompt && ImageGenFacts.line(for: kept).hasPrefix(DeviceImageGen.title))

        let desk = ImageGenDesk(slot: ImageGenSlot(endpoint: ImageGenEndpoint(host: "desk")))
        #expect(StudioShelf.merge(desk: desk, machine: [], own: [kept]).map(\.id) == [job.expectedItem.id])
        ImageGenFiles.prune(in: folder, now: .distantFuture)
        #expect(vault.pictures.count == 1)
        vault.delete(kept)
        #expect(vault.pictures.isEmpty && !FileManager.default.fileExists(atPath: kept.path))
    }

    @Test("One it cannot paint fails in the engine's own words, and the next is painted")
    func fails() async throws {
        let engine = Engine { _, time in
            guard time > 1 else { throw DeviceImageError.missingWeights }
            return Data("picture".utf8)
        }
        let (queue, heard) = try Self.queue(in: Self.folder(), engine)
        defer { queue.rest() }
        let jobs = Self.ask(queue, [1, 2])
        #expect(await settled { heard.landings.count == 1 })
        #expect(queue.job(jobs[0].id)?.failure == DeviceImageError.missingWeights.sentence)
    }

    @Test("A stop ends the painting at once, and the next one starts")
    func stops() async throws {
        let engine = Engine { _, time in
            if time == 1 { try await Task.sleep(for: .seconds(60)) }
            return Data("picture".utf8)
        }
        let (queue, heard) = try Self.queue(in: Self.folder(), engine)
        defer { queue.rest() }
        let jobs = Self.ask(queue, [1, 2])
        #expect(await settled { engine.seeds == [1] })
        queue.stop(jobs[0].id)
        #expect(await settled { heard.landings.count == 1 })
        #expect(engine.seeds == [1, 2])
        #expect(queue.everything.isEmpty)
    }

    @Test("One the engine puts down waits, and is painted when the queue goes on")
    func waitsBehindOthers() async throws {
        let engine = Engine { _, time in
            guard time > 1 else { throw CancellationError() }
            return Data("picture".utf8)
        }
        let (queue, heard) = try Self.queue(in: Self.folder(), engine)
        defer { queue.rest() }
        let job = try #require(Self.ask(queue, [5]).first)
        #expect(await settled { engine.seeds.count == 1 && queue.job(job.id)?.phase == .sending })
        try await Task.sleep(for: .milliseconds(100))
        #expect(engine.seeds.count == 1)
        queue.resume()
        #expect(await settled { heard.landings.count == 1 })
    }

    @Test("One that was being painted when the app was ended is not painted by itself again, nor what waited behind it")
    func endedTheApp() async throws {
        let folder = try Self.folder()
        let ended = Engine { _, _ in
            try await Task.sleep(for: .seconds(60))
            return Data()
        }
        let (before, _) = try Self.queue(in: folder, ended)
        let jobs = Self.ask(before, [1, 2])
        #expect(await settled { before.job(jobs[0].id)?.phase == .painting })

        let engine = Engine { _, _ in Data("picture".utf8) }
        let (queue, heard) = try Self.queue(in: folder, engine)
        defer { queue.rest() }
        queue.resume()
        #expect(queue.everything.map(\.failure) == Array(repeating: DeviceImageError.appEnded.sentence, count: 2))
        #expect(engine.seeds.isEmpty)
        queue.retry(jobs[1].id)
        #expect(await settled { heard.landings.count == 1 })
        #expect(engine.seeds == [2])
        before.rest()
    }

    @Test("One put down as the app went behind others is painted again, even where iOS ended the app there")
    func endedBehindOthers() async throws {
        let folder = try Self.folder()
        let asleep = Engine { _, _ in
            try await Task.sleep(for: .seconds(60))
            return Data()
        }
        let (before, _) = try Self.queue(in: folder, asleep)
        let job = try #require(Self.ask(before, [5]).first)
        #expect(await settled { before.job(job.id)?.phase == .painting })
        before.putDeviceDown()

        let engine = Engine { _, _ in Data("picture".utf8) }
        let (queue, heard) = try Self.queue(in: folder, engine)
        defer { queue.rest() }
        queue.resume()
        #expect(await settled { heard.landings.count == 1 })
        before.rest()
    }

    @Test("One that was being painted when the queue rested is painted again")
    func survivesARest() async throws {
        let engine = Engine { _, time in
            if time == 1 { try await Task.sleep(for: .seconds(60)) }
            return Data("picture".utf8)
        }
        let (queue, heard) = try Self.queue(in: Self.folder(), engine)
        defer { queue.rest() }
        _ = Self.ask(queue, [5])
        #expect(await settled { engine.seeds.count == 1 })
        queue.rest()
        queue.resume()
        #expect(await settled { heard.landings.count == 1 })
        #expect(engine.seeds == [5, 5])
    }

    @Test("Words being written open the model only where the device is to paint them")
    func expects() throws {
        let engine = Engine { _, _ in Data() }
        let (queue, _) = try Self.queue(in: Self.folder(), engine)
        queue.expect(on: ImageGenEndpoint(address: "http://desk:8188"))
        #expect(engine.expectations == 0)
        queue.expect(on: DeviceImageGen.endpoint)
        #expect(engine.expectations == 1)
    }

    private func settled(_ within: @escaping () -> Bool) async -> Bool {
        for _ in 0..<200 {
            if within() { return true }
            try? await Task.sleep(for: .milliseconds(25))
        }
        return within()
    }
}
