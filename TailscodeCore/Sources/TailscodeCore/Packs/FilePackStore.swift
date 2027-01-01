import CPicture
import CSpeechEngine
import Foundation

/// Packs of files on this device: each fetched once, checked against its pinned SHA-256, unpacked and moved into place
/// whole, so a file that is there is a file that is good. A pack nobody has used for as long as it is kept goes, and so
/// does the one used longest ago once they hold more than they may.
public final class FilePackStore: @unchecked Sendable {
    static let pruneInterval: TimeInterval = 86_400

    public enum State: Sendable, Equatable {
        case absent
        case installing(FilePackDownload)
        case installed
        case failed(String)
    }

    private struct Job {
        let id: UUID
        let task: Task<Void, Never>
        var download: FilePackDownload
    }

    let folder: URL
    private let keep: TimeInterval
    private let cap: Int
    /// The files more than one pack needs, which stay whatever their age.
    private let shared: Set<String>
    private let fetcher: any FilePackFetching
    private let note: @Sendable (String) -> Void
    private let lock = NSLock()
    private var jobs: [String: Job] = [:]
    private var failures: [String: String] = [:]
    private var watchers: [UUID: @Sendable (String, State) -> Void] = [:]
    private var pruner: DispatchSourceTimer?

    /// `keep` is how long a pack nobody uses stays, and `cap` how many bytes all of them may take. What becomes of a
    /// download is told to `note`.
    init(
        folder: URL, keep: TimeInterval, cap: Int, sharing shared: [PackFile] = [], fetcher: any FilePackFetching = FilePackDownloader(),
        note: @escaping @Sendable (String) -> Void = { _ in }
    ) {
        self.folder = folder
        self.keep = keep
        self.cap = cap
        self.shared = Set(shared.map(\.installedName))
        self.fetcher = fetcher
        self.note = note
        startPruning()
    }

    deinit { pruner?.cancel() }

    /// What is true of a pack now. The disk is asked each time, so a pack another copy of the app put in place,
    /// or one taken away by hand, is seen.
    public func state(of pack: FilePack) -> State {
        let (job, failure) = lock.withLock { (jobs[pack.id], failures[pack.id]) }
        if let job { return .installing(job.download) }
        if paths(of: pack) != nil { return .installed }
        return failure.map(State.failed) ?? .absent
    }

    /// Where the files of a pack are, in its order, when all of them are here.
    func paths(of pack: FilePack) -> [URL]? {
        let places = pack.files.map(place)
        return places.allSatisfy { FileManager.default.isReadableFile(atPath: $0.path) } ? places : nil
    }

    /// Marks a pack as just used, so it is the last to go.
    func used(_ pack: FilePack) { pack.files.forEach { CacheDiet.used(place($0)) } }

    public func bytesOnDisk(of pack: FilePack) -> Int64 {
        (paths(of: pack) ?? []).reduce(0) { sum, url in sum + Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }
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
    public func install(_ pack: FilePack, quietly: Bool = false) {
        guard paths(of: pack) == nil else { return publish(pack, .installed) }
        let id = UUID()
        let start = FilePackDownload(done: 0, total: pack.bytes, bytesPerSecond: 0)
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

    public func cancel(_ pack: FilePack) {
        lock.withLock { jobs.removeValue(forKey: pack.id) }?.task.cancel()
        publish(pack, state(of: pack))
    }

    public func remove(_ pack: FilePack) {
        cancel(pack)
        for file in pack.files where !shared.contains(file.installedName) { try? FileManager.default.removeItem(at: place(file)) }
        publish(pack, .absent)
    }

    func prune(now: Date = Date()) {
        guard lock.withLock({ jobs.isEmpty }) else { return }
        CacheDiet.prune(folder, keep: keep, cap: cap, holding: shared, now: now)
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

    private func place(_ file: PackFile) -> URL { folder.appendingPathComponent(file.installedName) }

    private func publish(_ pack: FilePack, _ state: State) {
        let handlers = lock.withLock { Array(watchers.values) }
        handlers.forEach { $0(pack.id, state) }
    }

    private func run(_ pack: FilePack, quietly: Bool, job: UUID) async {
        let started = ProcessInfo.processInfo.systemUptime
        var done: Int64 = 0
        var outcome = State.installed
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            for file in pack.files {
                if !FileManager.default.isReadableFile(atPath: place(file).path) {
                    let base = done
                    try await bring(file, quietly: quietly, job: job) { [weak self] received in
                        let sofar = base + received
                        let elapsed = max(0.1, ProcessInfo.processInfo.systemUptime - started)
                        self?.advance(
                            pack, job: job,
                            to: FilePackDownload(
                                done: sofar, total: pack.bytes, bytesPerSecond: Double(sofar) / elapsed,
                                isUnpacking: sofar >= pack.bytes))
                    }
                }
                done += file.bytes
            }
            note("pack \(pack.id) installed in \(Int(ProcessInfo.processInfo.systemUptime - started)) s")
        } catch {
            guard !Task.isCancelled, (error as? FilePackError) != .cancelled else { return }
            note("pack \(pack.id) did not install: \(error)")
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

    private func advance(_ pack: FilePack, job: UUID, to download: FilePackDownload) {
        let isMine = lock.withLock { () -> Bool in
            guard jobs[pack.id]?.id == job else { return false }
            jobs[pack.id]?.download = download
            return true
        }
        if isMine { publish(pack, .installing(download)) }
    }

    /// Fetches, checks and opens one file beside where it ends up, then moves it there in one step.
    private func bring(
        _ file: PackFile, quietly: Bool, job: UUID, progress: @escaping @Sendable (Int64) -> Void
    ) async throws {
        let part = folder.appendingPathComponent("\(job.uuidString)-\(file.name).part")
        let opened = part.appendingPathExtension("open")
        defer {
            try? FileManager.default.removeItem(at: part)
            try? FileManager.default.removeItem(at: opened)
        }
        try await fetcher.fetch(file.url, to: part, quietly: quietly, progress: progress)
        try Task.checkCancellation()
        guard Self.sha256(of: part) == file.sha256 else { throw FilePackError.digest(file.name) }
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
        guard packed.count > 18, length > 0, length < 1 << 28 else { throw FilePackError.unpack(archive.lastPathComponent) }
        let bytes = UnsafeMutablePointer<UInt8>.allocate(capacity: length)
        let contents = Data(bytesNoCopy: bytes, count: length, deallocator: .custom { _, _ in bytes.deallocate() })
        let written = packed.withUnsafeBytes { raw in
            tailscode_gzip_open(raw.bindMemory(to: UInt8.self).baseAddress, packed.count, bytes, length)
        }
        guard written == Int64(length) else { throw FilePackError.unpack(archive.lastPathComponent) }
        try contents.write(to: destination)
    }
}
