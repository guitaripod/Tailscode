import Foundation

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

/// Why setting the model up stopped.
public enum OwnModelFailure: Error, Sendable, Equatable {
    /// The network went away; what has arrived is kept.
    case offline
    /// The disk would not take it.
    case disk(String)
    /// What arrived is not what was published.
    case damaged
    /// The engine would not run here.
    case engine(String)
    /// It runs, and never answered.
    case silent
}

/// Brings one published file to disk, telling how many of its bytes are there.
protocol OwnModelFetching: Sendable {
    func fetch(_ file: OwnModelFile, to part: URL, progress: @escaping @Sendable (Int64) -> Void) async throws
}

/// Fetches a file a stretch at a time, each an ask of its own, so a download of more than a gigabyte can be
/// stopped at any moment and goes on where it was, after a pause, a lost network or a restart. What is in hand
/// is one stretch and never the file. A stretch grows while it lands quickly and shrinks while it does not, so
/// the bar moves about once a second on any line.
struct OwnModelFetcher: OwnModelFetching {
    static let smallest: Int64 = 1 << 20
    static let largest: Int64 = 32 << 20
    /// The waits between tries of one stretch before the line is called gone.
    static let waits: [Double] = [1, 2, 4, 8]

    /// One session for as long as the app lives: on Linux one that is let go while a task still ends takes the
    /// app down with it.
    private static let line: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 30
        configuration.urlCache = nil
        return URLSession(configuration: configuration)
    }()

    var session = OwnModelFetcher.line
    var waits = OwnModelFetcher.waits

    func fetch(_ file: OwnModelFile, to part: URL, progress: @escaping @Sendable (Int64) -> Void) async throws {
        let handle = try open(part)
        defer { try? handle.close() }
        var done = Int64((try? handle.seekToEnd()) ?? 0)
        if done > file.bytes {
            try? handle.truncate(atOffset: 0)
            done = 0
        }
        progress(done)
        var address = file.url
        var step = Self.smallest * 2
        while done < file.bytes {
            let range = done..<min(done + step, file.bytes)
            let began = ProcessInfo.processInfo.systemUptime
            let (data, from) = try await stretch(range, of: file, at: address)
            try Task.checkCancellation()
            do { try handle.write(contentsOf: data) } catch {
                throw OwnModelFailure.disk(error.localizedDescription)
            }
            done = range.upperBound
            address = from
            progress(done)
            step = Self.next(step, took: ProcessInfo.processInfo.systemUptime - began)
        }
    }

    private func open(_ part: URL) throws -> FileHandle {
        let files = FileManager.default
        if !files.fileExists(atPath: part.path) { files.createFile(atPath: part.path, contents: nil) }
        guard let handle = try? FileHandle(forWritingTo: part) else {
            throw OwnModelFailure.disk(part.deletingLastPathComponent().path)
        }
        return handle
    }

    static func next(_ step: Int64, took seconds: Double) -> Int64 {
        if seconds < 0.6 { return min(step * 2, largest) }
        return seconds > 2.5 ? max(step / 2, smallest) : step
    }

    /// One stretch and the address that gave it. A publisher sends an ask on to where the file lies, so the next
    /// stretch is asked for there, and at the published address again once that one has lapsed.
    private func stretch(_ range: Range<Int64>, of file: OwnModelFile, at address: URL) async throws -> (Data, URL) {
        var address = address
        for wait in waits + [nil] {
            try Task.checkCancellation()
            var request = URLRequest(url: address)
            request.setValue("bytes=\(range.lowerBound)-\(range.upperBound - 1)", forHTTPHeaderField: "Range")
            if let (data, response) = try? await session.data(for: request),
                (response as? HTTPURLResponse)?.statusCode == 206, data.count == range.count
            {
                return (data, response.url ?? address)
            }
            try Task.checkCancellation()
            guard let wait else { break }
            address = file.url
            try await Task.sleep(for: .seconds(wait))
        }
        throw OwnModelFailure.offline
    }
}
