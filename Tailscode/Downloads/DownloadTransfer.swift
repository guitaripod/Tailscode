import Foundation
import MidgarCore
import TailscodeCore

/// What travels with a request for one piece, so an answer that arrives in another process than the
/// one that asked still says what it is.
struct DownloadSlip: Codable, Sendable {
    let id: String
    let cut: Int
    let folder: String
    let index: Int
    let total: Int
    let pieceSize: Int
    let version: String?
    /// Whether it was asked for with a ticket of the server's, which a restart of it forgets.
    let ticketed: Bool

    var plan: DownloadPieces { DownloadPieces(total: total, size: pieceSize) }

    var written: String? { (try? JSONEncoder().encode(self)).map { String(decoding: $0, as: UTF8.self) } }

    static func read(_ task: URLSessionTask) -> DownloadSlip? {
        task.taskDescription.flatMap { try? JSONDecoder().decode(DownloadSlip.self, from: Data($0.utf8)) }
    }
}

/// The background sessions behind the downloads, and their delegate: it judges what comes, writes it
/// into the file there and then, since the system deletes it the moment the callback returns, and tells
/// the main thread in the order things happened.
///
/// Each download has a session of its own, because the system wakes a sleeping app once a session has
/// nothing left to do: with one for all of them a small file would not be put away, or said to be here,
/// before the largest was.
final class DownloadTransfer: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    enum Arrival: Sendable {
        case written
        case failed(DownloadTrouble)
    }

    private static let prefix = "com.guitaripod.tailscode.downloads."

    static func identifier(_ id: String) -> String { prefix + id }

    /// The download a session's name is for, or nil for a session of something else.
    static func download(in identifier: String?) -> String? {
        guard let identifier, identifier.hasPrefix(prefix) else { return nil }
        return String(identifier.dropFirst(prefix.count))
    }

    /// Two streams fill a link as well as more do, and what a pause throws away is what is under way.
    private static let streams = 2

    private let shelf: DownloadShelf
    private let onArrival: @MainActor @Sendable (DownloadSlip, Arrival) -> Void
    private let onSettled: @MainActor @Sendable (String) -> Void
    private let lock = NSLock()
    private var underWay: [String: [Int: Int]] = [:]
    private var outcomes: [Int: Arrival] = [:]
    private var lastWord = Date.distantPast

    init(
        shelf: DownloadShelf, onArrival: @escaping @MainActor @Sendable (DownloadSlip, Arrival) -> Void,
        onSettled: @escaping @MainActor @Sendable (String) -> Void
    ) {
        self.shelf = shelf
        self.onArrival = onArrival
        self.onSettled = onSettled
    }

    /// Made off the main thread: it waits on a daemon that is not always up.
    func makeSession(for id: String) async -> URLSession {
        await Task.detached(priority: .userInitiated) { [self] in
            let config = URLSessionConfiguration.background(withIdentifier: Self.identifier(id))
            config.sessionSendsLaunchEvents = true
            config.isDiscretionary = false
            config.httpMaximumConnectionsPerHost = Self.streams
            config.timeoutIntervalForResource = DownloadShelf.patience
            config.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
            config.urlCache = nil
            config.httpShouldSetCookies = false
            let queue = OperationQueue()
            queue.maxConcurrentOperationCount = 1
            queue.qualityOfService = .userInitiated
            return URLSession(configuration: config, delegate: self, delegateQueue: queue)
        }.value
    }

    /// The bytes of a download that have come of pieces still under way.
    func arriving(_ id: String) -> Int { lock.withLock { underWay[id]?.values.reduce(0, +) ?? 0 } }

    func seed(_ slip: DownloadSlip, bytes: Int) {
        lock.withLock { underWay[slip.id, default: [:]][slip.index] = bytes }
    }

    func forget(_ id: String) { lock.withLock { underWay[id] = nil } }

    /// How long ago the system last said anything, for a launch that waits for it to have said all.
    var silence: TimeInterval { lock.withLock { Date().timeIntervalSince(lastWord) } }

    func urlSession(
        _ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64
    ) {
        guard let slip = DownloadSlip.read(downloadTask), downloadTask.state == .running,
            (downloadTask.response as? HTTPURLResponse)?.statusCode != 404
        else { return }
        seed(slip, bytes: min(Int(totalBytesWritten), slip.plan.length(of: slip.index)))
    }

    func urlSession(
        _ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL
    ) {
        guard let slip = DownloadSlip.read(downloadTask) else { return }
        let outcome = keep(location, slip, downloadTask.response as? HTTPURLResponse)
        lock.withLock { outcomes[downloadTask.taskIdentifier] = outcome }
    }

    private func keep(_ location: URL, _ slip: DownloadSlip, _ response: HTTPURLResponse?) -> Arrival {
        guard let response else { return .failed(.passing) }
        let answer = DownloadAnswer(
            status: response.statusCode, contentRange: response.value(forHTTPHeaderField: "Content-Range"),
            contentLength: Int(response.expectedContentLength),
            version: response.value(forHTTPHeaderField: DownloadAnswer.versionHeader))
        let length = (try? location.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
        let trouble = answer.trouble(
            piece: slip.plan.range(of: slip.index), length: length, total: slip.total, version: slip.version,
            ticketed: slip.ticketed)
        if let trouble {
            MidgarLog.info(
                "download \(slip.id): piece \(slip.index) answered \(answer.status) with \(length) bytes, \(trouble)",
                category: .downloads)
            return .failed(trouble)
        }
        do {
            try shelf.take(location, as: slip.index, in: slip.folder)
            try shelf.write(slip.index, in: slip.folder, plan: slip.plan)
            return .written
        } catch {
            MidgarLog.error("download \(slip.id): piece \(slip.index) not written: \(error)", category: .downloads)
            return .failed(Self.isFull(error) ? .noSpace : .passing)
        }
    }

    static func isFull(_ error: any Error) -> Bool {
        let error = error as NSError
        if error.domain == NSCocoaErrorDomain, error.code == CocoaError.fileWriteOutOfSpace.rawValue { return true }
        if error.domain == NSPOSIXErrorDomain, error.code == Int(ENOSPC) { return true }
        return (error.userInfo[NSUnderlyingErrorKey] as? any Error).map(isFull) ?? false
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
        let kept = lock.withLock { () -> Arrival? in
            lastWord = Date()
            return outcomes.removeValue(forKey: task.taskIdentifier)
        }
        guard let slip = DownloadSlip.read(task) else { return }
        let code = (error as? URLError)?.code
        guard code != .cancelled else { return }
        let outcome: Arrival
        if let error {
            MidgarLog.info(
                "download \(slip.id): piece \(slip.index) failed: \((error as NSError).domain) \((error as NSError).code)",
                category: .downloads)
            outcome = .failed(code.map { DownloadAnswer.trouble(code: $0.rawValue) } ?? .passing)
        } else {
            outcome = kept ?? .failed(.passing)
        }
        DispatchQueue.main.async { [self] in
            MainThread.call {
                lock.withLock { underWay[slip.id]?[slip.index] = nil }
                onArrival(slip, outcome)
            }
        }
    }

    func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        guard let id = Self.download(in: session.configuration.identifier) else { return }
        DispatchQueue.main.async { [self] in MainThread.call { onSettled(id) } }
    }
}
