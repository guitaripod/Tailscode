import CPicture
import CSpeechEngine
import Foundation

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

/// Where a pack's download stands, for a bar or a ring.
public struct SpeechDownload: Sendable, Equatable {
    public var done: Int64
    public var total: Int64
    public var bytesPerSecond: Double
    public var isUnpacking = false

    public var fraction: Double { total > 0 ? min(1, Double(done) / Double(total)) : 0 }

    public var secondsLeft: Double {
        guard bytesPerSecond > 1 else { return .infinity }
        return Double(max(0, total - done)) / bytesPerSecond
    }
}

enum SpeechPackError: Error, Sendable, Equatable {
    case http(Int)
    case digest(String)
    case unpack(String)
    case cancelled
    case io(String)
}

/// Brings one published file to disk, telling how many bytes have arrived.
protocol SpeechFetching: Sendable {
    func fetch(_ url: URL, to destination: URL, quietly: Bool, progress: @escaping @Sendable (Int64) -> Void) async throws
}

/// The language packs on this device: each fetched once, checked against its pinned SHA-256, unpacked and moved
/// into place whole, so a file that is there is a file that is good. A pack nobody has dictated with for four
/// months goes, and so does the least recently used once they hold more than a few languages need.
public final class SpeechPackStore: @unchecked Sendable {
    public static let shared = SpeechPackStore(
        folder: TailscodeFolder.support.appendingPathComponent("Dictation", isDirectory: true))
    static let keep: TimeInterval = 120 * 86_400
    static let cap = 260 << 20
    static let pruneInterval: TimeInterval = 86_400

    public enum State: Sendable, Equatable {
        case absent
        case installing(SpeechDownload)
        case installed
        case failed(String)
    }

    private struct Job {
        let id: UUID
        let task: Task<Void, Never>
        var download: SpeechDownload
    }

    let folder: URL
    private let detector: SpeechFile
    private let fetcher: any SpeechFetching
    private let lock = NSLock()
    private var jobs: [String: Job] = [:]
    private var failures: [String: String] = [:]
    private var watchers: [UUID: @Sendable (String, State) -> Void] = [:]
    private var pruner: DispatchSourceTimer?

    init(
        folder: URL, detector: SpeechFile = SpeechPack.detector, fetcher: any SpeechFetching = SpeechDownloader()
    ) {
        self.folder = folder
        self.detector = detector
        self.fetcher = fetcher
        startPruning()
    }

    deinit { pruner?.cancel() }

    /// What is true of a pack now. The disk is asked each time, so a pack another copy of the app put in place,
    /// or one taken away by hand, is seen.
    public func state(of pack: SpeechPack) -> State {
        let (job, failure) = lock.withLock { (jobs[pack.id], failures[pack.id]) }
        if let job { return .installing(job.download) }
        if paths(of: pack) != nil { return .installed }
        return failure.map(State.failed) ?? .absent
    }

    /// The pack and the voice detector, when both are here.
    func paths(of pack: SpeechPack) -> (pack: URL, detector: URL)? {
        let found = (place(pack.file), place(detector))
        let isReadable = [found.0, found.1].allSatisfy { FileManager.default.isReadableFile(atPath: $0.path) }
        return isReadable ? found : nil
    }

    /// Marks a pack as just listened with, so it is the last to go.
    func used(_ pack: SpeechPack) {
        CacheDiet.used(place(pack.file))
        CacheDiet.used(place(detector))
    }

    public func bytesOnDisk(of pack: SpeechPack) -> Int64 {
        guard let paths = paths(of: pack) else { return 0 }
        return [paths.pack, paths.detector].reduce(0) { sum, url in
            sum + Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        }
    }

    /// Hears every change of every pack, by its id.
    @discardableResult
    public func watch(_ handler: @escaping @Sendable (String, State) -> Void) -> UUID {
        let id = UUID()
        lock.withLock { watchers[id] = handler }
        return id
    }

    public func unwatch(_ id: UUID) { _ = lock.withLock { watchers.removeValue(forKey: id) } }

    /// Starts the download unless it runs or is done. A quiet one was not asked for, so it stays off networks
    /// that cost money or are saving data.
    public func install(_ pack: SpeechPack, quietly: Bool = false) {
        guard paths(of: pack) == nil else { return publish(pack, .installed) }
        let id = UUID()
        let start = SpeechDownload(done: 0, total: pack.bytes, bytesPerSecond: 0)
        let isNew = lock.withLock { () -> Bool in
            guard jobs[pack.id] == nil else { return false }
            failures[pack.id] = nil
            let task = Task.detached(priority: quietly ? .utility : .userInitiated) { [weak self] () -> Void in
                await self?.run(pack, quietly: quietly, job: id)
            }
            jobs[pack.id] = Job(id: id, task: task, download: start)
            return true
        }
        if isNew { publish(pack, .installing(start)) }
    }

    public func cancel(_ pack: SpeechPack) {
        lock.withLock { jobs.removeValue(forKey: pack.id) }?.task.cancel()
        publish(pack, state(of: pack))
    }

    public func remove(_ pack: SpeechPack) {
        cancel(pack)
        try? FileManager.default.removeItem(at: place(pack.file))
        publish(pack, .absent)
    }

    func prune(now: Date = Date()) {
        guard lock.withLock({ jobs.isEmpty }) else { return }
        CacheDiet.prune(folder, keep: Self.keep, cap: Self.cap, holding: [detector.installedName], now: now)
        dropLeftovers(now)
    }

    /// What a download was writing when the app was ended in the middle of it. One of another copy of the app may still
    /// be running, so only what has not moved for a day goes.
    private func dropLeftovers(_ now: Date) {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        for file in files where file.lastPathComponent.contains(".part") {
            guard let last = CacheDiet.touched(file), now.timeIntervalSince(last) > 86_400 else { continue }
            try? FileManager.default.removeItem(at: file)
        }
    }

    private func startPruning() {
        let timer = DispatchSource.makeTimerSource(queue: .global(qos: .utility))
        timer.schedule(deadline: .now() + 60, repeating: Self.pruneInterval, leeway: .seconds(600))
        timer.setEventHandler { [weak self] in self?.prune() }
        timer.resume()
        pruner = timer
    }

    private func place(_ file: SpeechFile) -> URL { folder.appendingPathComponent(file.installedName) }

    private func publish(_ pack: SpeechPack, _ state: State) {
        let handlers = lock.withLock { Array(watchers.values) }
        handlers.forEach { $0(pack.id, state) }
    }

    private func run(_ pack: SpeechPack, quietly: Bool, job: UUID) async {
        let started = ProcessInfo.processInfo.systemUptime
        var done: Int64 = 0
        var outcome = State.installed
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            for file in [detector, pack.file] {
                if !FileManager.default.isReadableFile(atPath: place(file).path) {
                    let base = done
                    try await bring(file, quietly: quietly, job: job) { [weak self] received in
                        let sofar = base + received
                        let elapsed = max(0.1, ProcessInfo.processInfo.systemUptime - started)
                        self?.advance(
                            pack, job: job,
                            to: SpeechDownload(
                                done: sofar, total: pack.bytes, bytesPerSecond: Double(sofar) / elapsed,
                                isUnpacking: sofar >= pack.bytes))
                    }
                }
                done += file.bytes
            }
            DictationTrace.note("pack \(pack.id) installed in \(Int(ProcessInfo.processInfo.systemUptime - started)) s")
        } catch {
            guard !Task.isCancelled, (error as? SpeechPackError) != .cancelled else { return }
            DictationTrace.note("pack \(pack.id) did not install: \(error)")
            outcome = .failed(String(describing: error))
        }
        let isMine = lock.withLock { () -> Bool in
            guard jobs[pack.id]?.id == job else { return false }
            jobs[pack.id] = nil
            if case .failed(let reason) = outcome { failures[pack.id] = reason }
            return true
        }
        guard isMine else { return }
        prune()
        publish(pack, outcome)
    }

    private func advance(_ pack: SpeechPack, job: UUID, to download: SpeechDownload) {
        let isMine = lock.withLock { () -> Bool in
            guard jobs[pack.id]?.id == job else { return false }
            jobs[pack.id]?.download = download
            return true
        }
        if isMine { publish(pack, .installing(download)) }
    }

    /// Fetches, checks and opens one file beside where it ends up, then moves it there in one step.
    private func bring(
        _ file: SpeechFile, quietly: Bool, job: UUID, progress: @escaping @Sendable (Int64) -> Void
    ) async throws {
        let part = folder.appendingPathComponent("\(job.uuidString)-\(file.name).part")
        let opened = part.appendingPathExtension("open")
        defer {
            try? FileManager.default.removeItem(at: part)
            try? FileManager.default.removeItem(at: opened)
        }
        try await fetcher.fetch(file.url, to: part, quietly: quietly, progress: progress)
        try Task.checkCancellation()
        guard Self.sha256(of: part) == file.sha256 else { throw SpeechPackError.digest(file.name) }
        try Self.open(part, into: opened)
        try Task.checkCancellation()
        var destination = place(file)
        try? FileManager.default.removeItem(at: destination)
        try FileManager.default.moveItem(at: opened, to: destination)
        Self.leaveOutOfBackups(&destination)
    }

    private static func leaveOutOfBackups(_ url: inout URL) {
        #if canImport(Darwin)
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try? url.setResourceValues(values)
        #endif
    }

    static func sha256(of url: URL) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        var digest = TSDigest()
        ts_digest_begin(&digest)
        while let chunk = try? handle.read(upToCount: 1 << 20), !chunk.isEmpty {
            chunk.withUnsafeBytes { raw in
                ts_digest_add(&digest, raw.bindMemory(to: UInt8.self).baseAddress, chunk.count)
            }
        }
        var out = [UInt8](repeating: 0, count: 32)
        ts_digest_end(&digest, &out)
        return out.map { String(format: "%02x", $0) }.joined()
    }

    /// Unpacks a gzip file. Its last four bytes say how long the contents are, and they must be exactly that.
    static func open(_ archive: URL, into destination: URL) throws {
        let packed = try Data(contentsOf: archive, options: .mappedIfSafe)
        let length = packed.suffix(4).reversed().reduce(0) { $0 << 8 | Int($1) }
        guard packed.count > 18, length > 0, length < 1 << 28 else { throw SpeechPackError.unpack(archive.lastPathComponent) }
        let bytes = UnsafeMutablePointer<UInt8>.allocate(capacity: length)
        let contents = Data(bytesNoCopy: bytes, count: length, deallocator: .custom { _, _ in bytes.deallocate() })
        let written = packed.withUnsafeBytes { raw in
            tailscode_gzip_open(raw.bindMemory(to: UInt8.self).baseAddress, packed.count, bytes, length)
        }
        guard written == Int64(length) else { throw SpeechPackError.unpack(archive.lastPathComponent) }
        try contents.write(to: destination)
    }
}
