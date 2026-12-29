import CodingAgentKit
import Foundation
import MidgarCore
import TailscodeCore

/// Where a download's bytes are asked for, and how large the server says the file is.
@MainActor
enum DownloadRequests {
    struct Source: Sendable {
        let request: URLRequest
        /// Whether the address is a ticket of the server's rather than the file's own.
        let isTicket: Bool
    }

    struct Size: Sendable {
        let total: Int
        let version: String?
    }

    struct Refusal: Error { let trouble: DownloadTrouble }

    /// The file as it stands on its machine is asked for by its own address with the server's
    /// password, which outlives any restart; a copy made for Apple's players has only a ticket.
    static func source(of record: DownloadRecord) async throws -> Source {
        guard let profile = ConnectionController.shared.profiles.first(where: { $0.id == record.profileID }) else {
            throw Refusal(trouble: .missing)
        }
        if record.form == .playable {
            guard let backend = ConnectionController.shared.makeBackend(for: profile) as? any MediaStreamingBackend,
                let stream = try await backend.mediaStream(for: record.file, playback: .apple)
            else { throw Refusal(trouble: .cannotConvert) }
            return Source(request: bare(stream.url, for: record), isTicket: true)
        }
        guard let url = address(of: record.file, on: profile.baseURL) else { throw Refusal(trouble: .missing) }
        var request = bare(url, for: record)
        if let password = ConnectionController.shared.password(for: profile.id) {
            let pair = Data("claude:\(password)".utf8).base64EncodedString()
            request.setValue("Basic \(pair)", forHTTPHeaderField: "Authorization")
        }
        return Source(request: request, isTicket: false)
    }

    /// The address the conversation itself reads the file at, whichever machine that server fetches it
    /// from. One on another host than the server's is never given its password.
    static func address(of file: FileReference, on base: URL) -> URL? {
        let route = file.url ?? file.path.map { ServerFile.reference(path: $0, mime: nil, revision: nil).url ?? "" }
        guard let route, route.hasPrefix("/"), !route.hasPrefix("//") else { return nil }
        var root = base.absoluteString
        while root.hasSuffix("/") { root.removeLast() }
        return URL(string: root + route)
    }

    private static func bare(_ url: URL, for record: DownloadRecord) -> URLRequest {
        var request = URLRequest(url: url)
        request.setValue(record.id, forHTTPHeaderField: "X-Download-ID")
        request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
        request.networkServiceType = .responsiveData
        return request
    }

    /// The size of the file and which bytes it holds, from the first of them.
    static func size(of source: Source) async throws -> Size {
        var request = source.request
        request.setValue("bytes=0-0", forHTTPHeaderField: "Range")
        request.setValue(nil, forHTTPHeaderField: "X-Download-ID")
        request.timeoutInterval = 20
        let (bytes, response) = try await session.bytes(for: request)
        bytes.task.cancel()
        guard let response = response as? HTTPURLResponse else { throw Refusal(trouble: .passing) }
        let answer = DownloadAnswer(
            status: response.statusCode, contentRange: response.value(forHTTPHeaderField: "Content-Range"),
            contentLength: Int(response.expectedContentLength),
            version: response.value(forHTTPHeaderField: DownloadAnswer.versionHeader))
        if response.statusCode == 416, response.value(forHTTPHeaderField: "Content-Range") == "bytes */0" {
            return Size(total: 0, version: answer.version)
        }
        if let trouble = answer.refusal(ticketed: source.isTicket) { throw Refusal(trouble: trouble) }
        guard let total = answer.total, total >= 0 else { throw Refusal(trouble: .passing) }
        return Size(total: total, version: answer.version)
    }

    static func trouble(_ error: any Error) -> DownloadTrouble {
        (error as? Refusal)?.trouble ?? DownloadAnswer.trouble(error)
    }

    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.waitsForConnectivity = false
        return URLSession(configuration: config)
    }()
}
