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
        try await withTaskCancellationHandler {
            try await receiver.receive(url, configuration: Self.configuration(quietly: quietly))
        } onCancel: {
            receiver.cancel()
        }
    }

    private static func configuration(quietly: Bool) -> URLSessionConfiguration {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 30
        #if canImport(Darwin)
            configuration.allowsExpensiveNetworkAccess = !quietly
            configuration.allowsConstrainedNetworkAccess = !quietly
        #endif
        return configuration
    }
}

/// One transfer. What arrives is written at once, and told at most five times a second.
private final class SpeechReceiver: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    private static let tick: TimeInterval = 0.2

    private let handle: FileHandle
    private let progress: @Sendable (Int64) -> Void
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Void, Error>?
    private var session: URLSession?
    private var isCancelled = false
    private var received: Int64 = 0
    private var reported: TimeInterval = 0
    private var failure: SpeechPackError?

    init(handle: FileHandle, progress: @escaping @Sendable (Int64) -> Void) {
        self.handle = handle
        self.progress = progress
    }

    func receive(_ url: URL, configuration: URLSessionConfiguration) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            let session = URLSession(configuration: configuration, delegate: self, delegateQueue: nil)
            let isCancelled = lock.withLock {
                self.continuation = continuation
                self.session = session
                return self.isCancelled
            }
            session.dataTask(with: url).resume()
            if isCancelled { session.invalidateAndCancel() }
        }
    }

    func cancel() {
        let session = lock.withLock {
            isCancelled = true
            return self.session
        }
        session?.invalidateAndCancel()
    }

    func urlSession(
        _ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
        completionHandler: @escaping (URLSession.ResponseDisposition) -> Void
    ) {
        let status = (response as? HTTPURLResponse)?.statusCode ?? 200
        if status != 200 { failure = .http(status) }
        completionHandler(status == 200 ? .allow : .cancel)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        do {
            try handle.write(contentsOf: data)
        } catch {
            failure = .io(error.localizedDescription)
            dataTask.cancel()
            return
        }
        received += Int64(data.count)
        let now = ProcessInfo.processInfo.systemUptime
        guard now - reported > Self.tick else { return }
        reported = now
        progress(received)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        let (continuation, isCancelled) = lock.withLock {
            defer { self.continuation = nil }
            return (self.continuation, self.isCancelled)
        }
        session.finishTasksAndInvalidate()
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
