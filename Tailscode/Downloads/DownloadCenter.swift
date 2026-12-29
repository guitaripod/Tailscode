import CodingAgentKit
import MidgarCore
import Network
import Photos
import TailscodeCore
import UIKit

/// Every file on its way from a machine to this device, and every one that came.
///
/// The rules are ``DownloadMachine``'s and the bytes travel in a background `URLSession`
/// (``DownloadTransfer``), so a download goes on with the app closed: all of a file's pieces are handed
/// to the system while the app is in front, because one asked for from the background waits until the
/// system finds it convenient. What this adds is the clock, the network, the disk and the ledger, so
/// that whichever process is there when something happens knows what to do about it.
@MainActor
final class DownloadCenter {
    static let shared = DownloadCenter()

    /// Posted when a download began, turned, ended or was removed.
    static let changed = Notification.Name("DownloadCenter.changed")
    /// Posted twice a second while bytes come and somebody can see them.
    static let moved = Notification.Name("DownloadCenter.moved")

    private static let beat: TimeInterval = 0.5
    /// How long a download may stand still with its server answering before it is asked for anew.
    private static let nudgeAfter: TimeInterval = 20

    let shelf = DownloadShelf(
        root: URL.applicationSupportDirectory.appendingPathComponent("downloads", isDirectory: true),
        downloads: URL.documentsDirectory.appendingPathComponent("Downloads", isDirectory: true),
        shared: URL.cachesDirectory.appendingPathComponent("shared-downloads", isDirectory: true))

    private(set) var records: [DownloadRecord] = []
    private lazy var transfer = DownloadTransfer(
        shelf: shelf, onArrival: { [weak self] in self?.arrived($0, $1) },
        onSettled: { [weak self] in self?.settled($0) })
    private let disk = DispatchQueue(label: "tailscode.downloads.disk", qos: .userInitiated)
    private var sessions: [String: URLSession] = [:]
    private var awaitingSession: [String: [(URLSession) -> Void]] = [:]
    private var tasks: [String: [Int: URLSessionTask]] = [:]
    private var tickets: [String: URLRequest] = [:]
    private var asks: [String: Task<Void, Never>] = [:]
    private var landings: Set<String> = []
    private var meters: [String: DownloadMeter] = [:]
    private var nudged: [String: Date] = [:]
    private var ticker: Timer?
    private var pathMonitor: NWPathMonitor?
    private var hasPath = true
    private(set) var isCostly = false
    private var started = false
    /// Whether what the system still had under way from before this process has been taken over.
    private var isAcquainted = false
    private var systemCompletions: [String: () -> Void] = [:]

    private init() {}

    func start() {
        guard !started else { return }
        started = true
        records = shelf.load()
        watchNetwork()
        let center = NotificationCenter.default
        center.addObserver(
            self, selector: #selector(cameToFront), name: UIApplication.didBecomeActiveNotification, object: nil)
        center.addObserver(
            self, selector: #selector(left), name: UIApplication.didEnterBackgroundNotification, object: nil)
        DownloadActivity.shared.start()
        if !records.isEmpty { Task { await reacquaint() } } else { isAcquainted = true }
    }

    /// The session of a download, made when it is first asked for: at once in a launch the system caused
    /// for it, since making it is what has the system hand over what it holds.
    private func withSession(of id: String, _ work: @escaping (URLSession) -> Void) {
        if let session = sessions[id] { return work(session) }
        awaitingSession[id, default: []].append(work)
        guard awaitingSession[id]?.count == 1 else { return }
        Task {
            let made = await transfer.makeSession(for: id)
            sessions[id] = made
            for work in awaitingSession.removeValue(forKey: id) ?? [] { work(made) }
        }
    }

    private func closeSession(of id: String) {
        sessions.removeValue(forKey: id)?.invalidateAndCancel()
    }

    /// Takes over what a process before this one left with the system. The answers that came in the
    /// meantime are told first, one after another, and a piece counted as lost before they have been would
    /// be fetched twice.
    private func reacquaint() async {
        let hold = Self.awake("reacquaint")
        defer { hold?.release() }
        let going = records.filter { !$0.phase.isOver }
        for record in going {
            _ = await withCheckedContinuation { waiter in
                withSession(of: record.id) { waiter.resume(returning: $0.configuration.identifier) }
            }
        }
        for _ in 0..<40 where !going.isEmpty {
            try? await Task.sleep(for: .milliseconds(250))
            if transfer.silence > 1 { break }
        }
        var underWay: [String: Set<Int>] = [:]
        for id in going.map(\.id) {
            for task in await sessions[id]?.allTasks ?? [] {
                guard let slip = DownloadSlip.read(task), task.state == .running || task.state == .suspended,
                    let record = record(slip.id), record.cut == slip.cut, record.phase == .running
                else {
                    task.cancel()
                    continue
                }
                tasks[slip.id, default: [:]][slip.index] = task
                underWay[slip.id, default: []].insert(slip.index)
                transfer.seed(slip, bytes: Int(task.countOfBytesReceived))
            }
        }
        isAcquainted = true
        for id in going.map(\.id) {
            guard let record = record(id), !record.phase.isOver else { continue }
            await takeWaitingPieces(of: record)
            if !record.pieces.isEmpty, !shelf.holdsPieces(of: record) { apply(.piecesLost, to: id) }
            apply(.cameBack(underWay: underWay[id] ?? []), to: id)
        }
        MidgarLog.info(
            "downloads: \(records.count) known, \(underWay.values.reduce(0) { $0 + $1.count }) piece(s) under way",
            category: .downloads)
        announce()
        beatIfNeeded()
    }

    private func takeWaitingPieces(of record: DownloadRecord) async {
        guard let plan = record.plan else { return }
        let shelf = shelf
        let written = await Task.detached {
            shelf.waiting(in: record.folder).filter { index in
                if (try? shelf.write(index, in: record.folder, plan: plan)) != nil { return true }
                shelf.drop(index, in: record.folder)
                return false
            }
        }.value
        for index in written { apply(.pieceWritten(index, cut: record.cut), to: record.id) }
    }

    func record(_ id: String) -> DownloadRecord? { records.first { $0.id == id } }

    /// The latest download of a file, whatever became of it.
    func latest(of file: FileReference, on profileID: String) -> DownloadRecord? {
        records.last { $0.profileID == profileID && $0.file.url == file.url && $0.file.path == file.path }
    }

    #if DEBUG
        private var posed: [String: DownloadReading] = [:]

        /// Shows these in place of what is on the ledger, which is neither read nor written.
        func pose(_ readings: [DownloadReading]) {
            started = true
            posed = Dictionary(uniqueKeysWithValues: readings.map { ($0.id, $0) })
            records = readings.map(\.record)
            DownloadActivity.shared.start()
            announce()
        }
    #endif

    func reading(_ record: DownloadRecord) -> DownloadReading {
        #if DEBUG
            if let posed = posed[record.id] { return posed }
        #endif
        guard record.phase == .running else { return DownloadReading(record) }
        let meter = meters[record.id]
        return DownloadReading(
            record, received: record.held + transfer.arriving(record.id), rate: meter?.rate(),
            isQuiet: !hasPath || meter?.isQuiet() == true)
    }

    var readings: [DownloadReading] { records.map(reading) }
    var active: [DownloadRecord] { records.filter(\.phase.isActive) }
    var isBusy: Bool { records.contains(where: \.phase.isActive) }

    static var freeSpace: Int {
        let values = try? URL.documentsDirectory.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        return Int(values?.volumeAvailableCapacityForImportantUsage ?? 0)
    }

    /// - Parameter local: the file where this device has it already, which is then only put away.
    @discardableResult
    func begin(_ record: DownloadRecord, local: URL? = nil) -> DownloadRecord {
        if let same = records.last(where: { $0.isSameWish(as: record) && !$0.phase.isOver }) {
            if same.phase == .paused { resume(same.id) }
            return same
        }
        records.removeAll { $0.isSameWish(as: record) && $0.phase == .failed }
        records.append(record)
        MidgarLog.info(
            "download \(record.id): begun, \(record.form.rawValue) for \(record.landing.rawValue)\(local == nil ? "" : ", here already")",
            category: .downloads)
        if let local { adopt(local, for: record) } else { run([.ask(after: 0)], for: record) }
        save()
        announce()
        beatIfNeeded()
        return record
    }

    private func adopt(_ local: URL, for record: DownloadRecord) {
        let shelf = shelf
        disk.async {
            let size = try? shelf.adopt(local, for: record)
            DispatchQueue.main.async {
                MainThread.call {
                    guard let size, let place = self.records.firstIndex(where: { $0.id == record.id }) else {
                        self.apply(.notSized(.missing), to: record.id)
                        return
                    }
                    self.records[place].holdWhole(size)
                    self.apply(.sized(total: size, version: nil), to: record.id)
                }
            }
        }
    }

    func pause(_ id: String) { apply(.pause, to: id) }
    func resume(_ id: String) { apply(.resume, to: id) }

    /// Puts a file that could not go where it was meant to somewhere else, with nothing fetched again.
    func resume(_ id: String, landing: DownloadLanding) {
        guard let place = records.firstIndex(where: { $0.id == id }) else { return }
        records[place].landing = landing
        apply(.resume, to: id)
    }

    /// Stops it and lets go of what is held of it, or takes a finished one off the list. A file that
    /// landed stays where it is.
    func remove(_ id: String) {
        guard let place = records.firstIndex(where: { $0.id == id }) else { return }
        let record = records.remove(at: place)
        MidgarLog.info("download \(id): removed while \(record.phase.rawValue)", category: .downloads)
        run([.stop, .discard], for: record, gone: true)
        closeSession(of: id)
        meters[id] = nil
        save()
        announce()
    }

    func clearFinished() {
        for record in records where record.phase.isOver { remove(record.id) }
    }

    func markSeen() {
        guard records.contains(where: { $0.phase.isOver && !$0.isSeen }) else { return }
        for place in records.indices where records[place].phase.isOver { records[place].isSeen = true }
        save()
        announce()
    }

    private func apply(_ event: DownloadEvent, to id: String) {
        guard let place = records.firstIndex(where: { $0.id == id }) else { return }
        let before = records[place]
        let effects = DownloadMachine.apply(event, to: &records[place])
        let after = records[place]
        guard after != before || !effects.isEmpty else { return }
        run(effects, for: after)
        save()
        guard after.phase != before.phase || after.misses != before.misses else { return }
        MidgarLog.info(
            "download \(id): \(before.phase.rawValue) → \(after.phase.rawValue)\(after.failure.map { ", \($0.rawValue)" } ?? "")"
                + ", \(after.held) of \(after.total ?? 0)", category: .downloads)
        if after.phase == .running, before.phase != .running { meters[id] = DownloadMeter() }
        if after.phase == .done { closeSession(of: id) }
        if after.phase.isOver { DownloadNotices.ended(after) }
        announce()
        beatIfNeeded()
    }

    private func run(_ effects: [DownloadEffect], for record: DownloadRecord, gone: Bool = false) {
        let id = record.id
        for effect in effects {
            switch effect {
            case .ask(let wait): ask(id, after: wait)
            case .fetch(let pieces, let wait): fetch(pieces, of: record, after: wait)
            case .stop:
                asks.removeValue(forKey: id)?.cancel()
                for task in tasks.removeValue(forKey: id)?.values.map({ $0 }) ?? [] { task.cancel() }
                transfer.forget(id)
            case .discard:
                let shelf = shelf
                let current = gone || record.phase == .done ? nil : record.folder
                disk.async { shelf.discard(id, keeping: current) }
            case .land: land(record)
            }
        }
    }

    private func ask(_ id: String, after wait: TimeInterval) {
        asks[id]?.cancel()
        let hold = Self.awake("ask")
        asks[id] = Task { [weak self] in
            defer { hold?.release() }
            if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
            guard !Task.isCancelled, let self, let record = self.record(id) else { return }
            var event: DownloadEvent
            do {
                let source = try await DownloadRequests.source(of: record)
                let size = try await DownloadRequests.size(of: source)
                self.tickets[id] = source.isTicket ? source.request : nil
                event = .sized(total: size.total, version: size.version)
                if case .short = DownloadRoom.verdict(total: size.total, held: record.held, free: Self.freeSpace) {
                    event = .notSized(.noSpace)
                }
            } catch {
                guard !Task.isCancelled else { return }
                MidgarLog.info("download \(id): could not ask, \(error)", category: .downloads)
                event = .notSized(DownloadRequests.trouble(error))
            }
            guard !Task.isCancelled else { return }
            self.asks[id] = nil
            self.apply(event, to: id)
        }
    }

    private func fetch(_ pieces: [Int], of record: DownloadRecord, after wait: TimeInterval) {
        guard let total = record.total, let plan = record.plan else { return }
        Task { [weak self] in
            guard let self else { return }
            let request: URLRequest?
            if record.form == .original {
                request = try? await DownloadRequests.source(of: record).request
            } else {
                request = self.tickets[record.id]
            }
            guard self.record(record.id)?.cut == record.cut, self.record(record.id)?.phase == .running else { return }
            guard let request else {
                self.apply(.pieceFailed(pieces[0], cut: record.cut, .ticketGone), to: record.id)
                return
            }
            self.withSession(of: record.id) { session in
                for index in pieces where self.record(record.id)?.phase == .running {
                    var piece = request
                    let range = plan.range(of: index)
                    piece.setValue("bytes=\(range.lowerBound)-\(range.upperBound)", forHTTPHeaderField: "Range")
                    let task = session.downloadTask(with: piece)
                    task.taskDescription =
                        DownloadSlip(
                            id: record.id, cut: record.cut, folder: record.folder, index: index, total: total,
                            pieceSize: record.pieceSize, version: record.version,
                            ticketed: record.form == .playable
                        ).written
                    task.countOfBytesClientExpectsToReceive = Int64(range.count)
                    if wait > 0 { task.earliestBeginDate = Date().addingTimeInterval(wait) }
                    self.tasks[record.id, default: [:]][index] = task
                    task.resume()
                }
            }
        }
    }

    private func arrived(_ slip: DownloadSlip, _ arrival: DownloadTransfer.Arrival) {
        tasks[slip.id]?[slip.index] = nil
        guard record(slip.id) != nil else {
            let shelf = shelf
            disk.async { shelf.discard(slip.id) }
            return
        }
        switch arrival {
        case .written: apply(.pieceWritten(slip.index, cut: slip.cut), to: slip.id)
        case .failed(let trouble): apply(.pieceFailed(slip.index, cut: slip.cut, trouble), to: slip.id)
        }
    }

    private func land(_ record: DownloadRecord) {
        guard landings.insert(record.id).inserted else { return }
        let hold = Self.awake("land")
        let shelf = shelf
        disk.async {
            let answer: DownloadEvent
            do {
                if record.landing == .photos {
                    answer = Self.addToPhotos(try shelf.lent(record), record)
                } else {
                    answer = .landed(as: try shelf.settle(record).lastPathComponent)
                }
            } catch CocoaError.fileReadCorruptFile {
                answer = .piecesLost
            } catch {
                MidgarLog.error("download \(record.id): not put away: \(error)", category: .downloads)
                answer = .landingFailed(DownloadTransfer.isFull(error) ? .noSpace : .notWritten)
            }
            DispatchQueue.main.async {
                MainThread.call {
                    self.landings.remove(record.id)
                    self.apply(answer, to: record.id)
                    hold?.release()
                }
            }
        }
    }

    /// The library takes the file itself rather than a copy, so a film needs its room once.
    nonisolated private static func addToPhotos(_ file: URL, _ record: DownloadRecord) -> DownloadEvent {
        do {
            try PHPhotoLibrary.shared().performChangesAndWait {
                let options = PHAssetResourceCreationOptions()
                options.shouldMoveFile = true
                options.originalFilename = record.name
                PHAssetCreationRequest.forAsset().addResource(
                    with: record.kind == .picture ? .photo : .video, fileURL: file, options: options)
            }
            return .landed(as: record.name)
        } catch {
            MidgarLog.error("download \(record.id): Photos refused it: \(error)", category: .downloads)
            return .landingFailed(.photosRefused)
        }
    }

    private func save() {
        #if DEBUG
            if !posed.isEmpty { return }
        #endif
        let records = records
        let shelf = shelf
        disk.async {
            do { try shelf.save(records) } catch {
                MidgarLog.error("downloads: ledger not written: \(error)", category: .downloads)
            }
        }
    }

    private func announce() {
        NotificationCenter.default.post(name: Self.changed, object: self)
        DownloadActivity.shared.follow()
    }

    /// Runs on the upkeep's own clock, at launch and every few hours for as long as the process lives.
    func prune() {
        guard isAcquainted else { return }
        let shelf = shelf
        let before = records
        disk.async {
            let kept = shelf.prune(before)
            DispatchQueue.main.async {
                MainThread.call {
                    for record in before where !kept.contains(where: { $0.id == record.id }) {
                        self.records.removeAll { $0.id == record.id && $0.phase.isOver }
                    }
                    for record in kept where record.pieces.isEmpty {
                        guard let known = self.record(record.id), known.phase == .paused || known.phase == .failed
                        else { continue }
                        self.apply(.piecesLost, to: record.id)
                    }
                    self.save()
                    self.announce()
                }
            }
        }
    }

    /// Called when the system starts or wakes the app to hand over what finished while it slept. The
    /// handler is called once the last of it is written, put away and told.
    func awaitBackgroundEvents(of id: String, completion: @escaping () -> Void) {
        systemCompletions[id] = completion
        start()
        withSession(of: id) { [self] _ in
            if record(id) == nil { settled(id) }
        }
    }

    private func settled(_ id: String) {
        Task {
            for _ in 0..<200 where !(isAcquainted && landings.isEmpty && asks.isEmpty) {
                try? await Task.sleep(for: .milliseconds(100))
            }
            if record(id) == nil { closeSession(of: id) }
            await DownloadNotices.flush()
            await DownloadActivity.shared.flush()
            await withCheckedContinuation { waiter in disk.async { waiter.resume() } }
            systemCompletions.removeValue(forKey: id)?()
        }
    }

    static func awake(_ reason: String) -> (any UsageLockHold)? {
        BackgroundTaskLockGuard(application: .shared).holdAwake(reason: "Downloads." + reason)
    }
}

/// The clock and the network.
extension DownloadCenter {
    private func watchNetwork() {
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { path in
            let isUp = path.status == .satisfied
            let isCostly = path.isExpensive || path.isConstrained
            DispatchQueue.main.async {
                MainThread.call { DownloadCenter.shared.pathTurned(isUp: isUp, isCostly: isCostly) }
            }
        }
        monitor.start(queue: DispatchQueue(label: "tailscode.downloads.path", qos: .utility))
        pathMonitor = monitor
    }

    private func pathTurned(isUp: Bool, isCostly: Bool) {
        let returned = isUp && !hasPath
        hasPath = isUp
        self.isCostly = isCostly
        if returned { networkReturned() }
        if records.contains(where: { $0.phase == .running }) {
            NotificationCenter.default.post(name: Self.moved, object: self)
        }
    }

    private func networkReturned() {
        for record in records { apply(.networkReturned, to: record.id) }
        nudged = [:]
    }

    @objc private func cameToFront() {
        for id in meters.keys { meters[id] = DownloadMeter() }
        if hasPath { networkReturned() }
        beatIfNeeded()
    }

    @objc private func left() {
        ticker?.invalidate()
        ticker = nil
    }

    private func beatIfNeeded() {
        let isWanted = UIApplication.shared.applicationState != .background
            && records.contains { $0.phase == .running || $0.phase == .asking }
        guard isWanted != (ticker != nil) else { return }
        ticker?.invalidate()
        ticker = nil
        guard isWanted else { return }
        let ticker = Timer(timeInterval: Self.beat, repeats: true) { _ in
            MainThread.call { DownloadCenter.shared.tick() }
        }
        ticker.tolerance = 0.1
        RunLoop.main.add(ticker, forMode: .common)
        self.ticker = ticker
    }

    private func tick() {
        let now = Date()
        for record in records where record.phase == .running {
            meters[record.id, default: DownloadMeter()].note(record.held + transfer.arriving(record.id), now: now)
            if meters[record.id]?.isQuiet(now: now) == true { nudge(record, now: now) }
        }
        NotificationCenter.default.post(name: Self.moved, object: self)
        DownloadActivity.shared.follow()
    }

    /// A tunnel that went away and came back leaves the system waiting out a pause of its own, which can
    /// be minutes. When the server answers a question while nothing comes, its pieces are asked for anew.
    private func nudge(_ record: DownloadRecord, now: Date) {
        guard hasPath, now.timeIntervalSince(nudged[record.id] ?? .distantPast) > Self.nudgeAfter,
            meters[record.id]?.hasStood(for: Self.nudgeAfter, now: now) == true
        else { return }
        nudged[record.id] = now
        Task {
            guard let source = try? await DownloadRequests.source(of: record),
                (try? await DownloadRequests.size(of: source)) != nil,
                meters[record.id]?.isQuiet() == true
            else { return }
            MidgarLog.info("download \(record.id): the server answers and nothing comes, asking anew", category: .downloads)
            apply(.stalled, to: record.id)
        }
    }
}
