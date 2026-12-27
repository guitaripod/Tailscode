import Foundation

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

/// Fetches a file over HTTP straight to disk, so nothing the size of a model is ever held in memory.
struct SpeechDownloader: SpeechFetching {
    func fetch(
        _ url: URL, to destination: URL, quietly: Bool, progress: @escaping @Sendable (Int64) -> Void
    ) async throws {
        guard FileManager.default.createFile(atPath: destination.path, contents: nil),
            let handle = try? FileHandle(forWritingTo: destination)
        else { throw SpeechPackError.io("cannot write \(destination.lastPathComponent)") }
        defer { try? handle.close() }
        let receiver = SpeechReceiver(handle: handle, progress: progress)
        let task = (quietly ? SpeechLine.quiet : SpeechLine.asked).task(url, for: receiver)
        try await withTaskCancellationHandler {
            try await receiver.receive(task)
        } onCancel: {
            receiver.cancel(task)
        }
    }
}

/// The two lines downloads come over, each one session that lives as long as the app. A session made for one transfer
/// and let go when it ended took the Linux app down with it now and then: there its last reference can be dropped by
/// the task's own work, and Foundation aborts on a session that is released while it is being taken apart.
private final class SpeechLine: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    static let quiet = SpeechLine(quietly: true)
    static let asked = SpeechLine(quietly: false)

    private let quietly: Bool
    private let lock = NSLock()
    private var receivers: [Int: SpeechReceiver] = [:]
    private var made: URLSession?

    private init(quietly: Bool) { self.quietly = quietly }

    func task(_ url: URL, for receiver: SpeechReceiver) -> URLSessionDataTask {
        lock.withLock {
            let session = made ?? URLSession(configuration: configuration, delegate: self, delegateQueue: nil)
            made = session
            let task = session.dataTask(with: url)
            receivers[task.taskIdentifier] = receiver
            return task
        }
    }

    private var configuration: URLSessionConfiguration {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 30
        #if canImport(Darwin)
            configuration.allowsExpensiveNetworkAccess = !quietly
            configuration.allowsConstrainedNetworkAccess = !quietly
        #endif
        return configuration
    }

    private func receiver(of task: URLSessionTask) -> SpeechReceiver? {
        lock.withLock { receivers[task.taskIdentifier] }
    }

    func urlSession(
        _ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
        completionHandler: @escaping (URLSession.ResponseDisposition) -> Void
    ) {
        completionHandler(receiver(of: dataTask)?.accepts(response) == true ? .allow : .cancel)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        if receiver(of: dataTask)?.take(data) != true { dataTask.cancel() }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        lock.withLock { receivers.removeValue(forKey: task.taskIdentifier) }?.finish(error)
    }
}

/// One transfer. What arrives is written at once, and told at most five times a second.
private final class SpeechReceiver: @unchecked Sendable {
    private static let tick: TimeInterval = 0.2

    private let handle: FileHandle
    private let progress: @Sendable (Int64) -> Void
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Void, Error>?
    private var isCancelled = false
    private var received: Int64 = 0
    private var reported: TimeInterval = 0
    private var failure: SpeechPackError?

    init(handle: FileHandle, progress: @escaping @Sendable (Int64) -> Void) {
        self.handle = handle
        self.progress = progress
    }

    func receive(_ task: URLSessionDataTask) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            let isCancelled = lock.withLock {
                self.continuation = continuation
                return self.isCancelled
            }
            task.resume()
            if isCancelled { task.cancel() }
        }
    }

    func cancel(_ task: URLSessionDataTask) {
        let isUnderWay = lock.withLock {
            isCancelled = true
            return continuation != nil
        }
        if isUnderWay { task.cancel() }
    }

    func accepts(_ response: URLResponse) -> Bool {
        let status = (response as? HTTPURLResponse)?.statusCode ?? 200
        if status != 200 { failure = .http(status) }
        return status == 200
    }

    /// Whether the bytes were written.
    func take(_ data: Data) -> Bool {
        do {
            try handle.write(contentsOf: data)
        } catch {
            failure = .io(error.localizedDescription)
            return false
        }
        received += Int64(data.count)
        let now = ProcessInfo.processInfo.systemUptime
        guard now - reported > Self.tick else { return true }
        reported = now
        progress(received)
        return true
    }

    func finish(_ error: Error?) {
        let (continuation, isCancelled) = lock.withLock {
            defer { self.continuation = nil }
            return (self.continuation, self.isCancelled)
        }
        if isCancelled {
            continuation?.resume(throwing: SpeechPackError.cancelled)
        } else if let failure {
            continuation?.resume(throwing: failure)
        } else if let error {
            continuation?.resume(throwing: SpeechPackError.io(error.localizedDescription))
        } else {
            progress(received)
            continuation?.resume()
        }
    }
}
