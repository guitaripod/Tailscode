import Foundation

@testable import TailscodeCore

/// A cloud that answers what a test tells it to, and remembers what it was asked.
actor PretendCloud: CloudPainter {
    enum Call: Equatable {
        case paint(String)
        case collect(String)
        case forget(String)
        case fetch
    }

    private(set) var calls: [Call] = []
    private(set) var orders: [CloudOrder] = []
    private var paints: [CloudAnswer]
    private var collects: [CloudAnswer]
    private var takes: TimeInterval
    private var isAtWork = false
    private(set) var worked = 0
    private(set) var overlapped = false
    private var file: Data?

    init(
        paints: [CloudAnswer] = [], collects: [CloudAnswer] = [], takes: TimeInterval = 0.02,
        file: Data? = PretendCloud.jpeg(width: 1024, height: 768)
    ) {
        self.paints = paints
        self.collects = collects
        self.takes = takes
        self.file = file
    }

    static let painted = CloudAnswer.painted(
        CloudPainted(
            url: URL(string: "https://example.com/r2/a.jpg")!, maker: "Google", model: "standard", size: .twoK,
            counted: 2))

    /// The head of a JPEG file of this size, which is as much of one as anything here reads.
    static func jpeg(width: Int, height: Int) -> Data {
        var bytes: [UInt8] = [0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x10]
        bytes += Array("JFIF\0".utf8) + [1, 1, 0, 0, 1, 0, 1, 0, 0]
        bytes += [0xFF, 0xC4, 0x00, 0x04, 0x00, 0x00]
        bytes += [0xFF, 0xC0, 0x00, 0x11, 0x08, UInt8(height >> 8), UInt8(height & 255), UInt8(width >> 8)]
        bytes += [UInt8(width & 255), 3, 1, 0x22, 0, 2, 0x11, 1, 3, 0x11, 1, 0xFF, 0xD9]
        return Data(bytes)
    }

    func paint(_ order: CloudOrder) async -> CloudAnswer {
        calls.append(.paint(order.name))
        orders.append(order)
        overlapped = overlapped || isAtWork
        isAtWork = true
        try? await Task.sleep(nanoseconds: UInt64(takes * 1_000_000_000))
        isAtWork = false
        worked += 1
        return paints.isEmpty ? Self.painted : paints.removeFirst()
    }

    func collect(_ name: String) async -> CloudAnswer {
        calls.append(.collect(name))
        return collects.isEmpty ? Self.painted : collects.removeFirst()
    }

    func forget(_ name: String) async -> Bool {
        calls.append(.forget(name))
        return true
    }

    func fetch(_ painted: CloudPainted) async throws -> Data {
        calls.append(.fetch)
        guard let file else { throw CloudRefusal(.gone) }
        return file
    }
}

/// A queue of its own in a folder of its own, with a pretend cloud behind it.
struct CloudBench: Sendable {
    private final class Heard: @unchecked Sendable {
        private let lock = NSLock()
        private var events: [ImageGenQueueEvent] = []
        func add(_ event: ImageGenQueueEvent) { lock.withLock { events.append(event) } }
        var all: [ImageGenQueueEvent] { lock.withLock { events } }
    }

    let folder: URL
    let ledger: ImageGenLedger
    let shelf: PictureVault
    let queue: ImageGenQueue
    let cloud: PretendCloud
    private let heard = Heard()

    init(
        _ cloud: PretendCloud, in folder: URL? = nil, catalog: CloudCatalog = CloudBench.catalog,
        givesUpAfter refused: TimeInterval = 0.2
    ) {
        let folder =
            folder ?? FileManager.default.temporaryDirectory.appendingPathComponent("cloud-\(UUID().uuidString)")
        let ledger = ImageGenLedger(folder: folder.appendingPathComponent("ledger", isDirectory: true))
        let shelf = PictureVault(.cloud, folder: folder.appendingPathComponent("cloud", isDirectory: true), ledger: ledger)
        self.folder = folder
        self.ledger = ledger
        self.shelf = shelf
        self.cloud = cloud
        var tempo = ImageGenQueue.Tempo()
        tempo.cloud = 0.03
        tempo.silent = 0.03
        tempo.waking = 0.5
        tempo.refused = refused
        queue = ImageGenQueue(ledger: ledger, tempo: tempo, vault: { $0 == .cloud ? shelf : nil })
        let heard = self.heard
        queue.listen(ImageGenQueue.mainOwner) { heard.add($0) }
        queue.paint(with: cloud, catalog: catalog)
    }

    static let catalog = CloudCatalog(models: [
        CloudCatalog.Model(
            id: "standard",
            sizes: [
                .init(size: .oneK, counts: 1, seconds: 11, takesCutout: true),
                .init(size: .twoK, counts: 2, seconds: 15, takesCutout: true),
                .init(size: .fourK, counts: 4, seconds: 23),
                .init(size: .max, counts: 5, seconds: 48, takesCutout: true),
            ], shapes: ["auto", "1:1", "4:5", "3:4", "2:3", "9:16", "5:4", "4:3", "3:2", "16:9"], references: 6)
    ])

    /// One the cloud made of an ask pressed at `moment`, with no file behind it.
    static func picture(named words: String, at moment: Date) -> ImageGenPicture {
        let ask = ImageGenAsk(prompt: words, cloud: .oneK)
        let job = ImageGenJob(endpoint: .cloud, ask: ask, seed: 1, askedAt: moment)
        return ImageGenPicture(
            path: "/nowhere/\(job.prefix).jpg", prompt: words, engine: .quality, mode: .generate, aspect: .square,
            seconds: 11, seed: 1, madeAt: moment.addingTimeInterval(11), ask: ask,
            machine: ImageGenEndpoint.cloud.address, cloud: CloudMade(tile: job.expectedItem.id, maker: "Google", model: "standard", size: .oneK, counted: 1))
    }

    var landings: [ImageGenLanding] {
        heard.all.compactMap { if case .landed(let landing) = $0 { landing } else { nil } }
    }

    func ask(_ words: String, count: Int = 1, size: CloudSize = .oneK, from paths: [String] = []) -> [ImageGenJob] {
        queue.ask(
            ImageGenAsk(prompt: words, references: paths.map { ImageGenReference(path: $0) }, cloud: size),
            seeds: (1...count).map(UInt64.init), on: .cloud)
    }

    func eventually(_ holds: () async -> Bool) async -> Bool {
        for _ in 0..<6_000 {
            if await holds() { return true }
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
        return false
    }

    func clear() { try? FileManager.default.removeItem(at: folder) }
}
