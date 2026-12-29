import CodingAgentKit
import Foundation

/// What a server's answer to a request for a range says, read before a byte of it is kept.
public struct DownloadAnswer: Sendable, Equatable {
    public static let versionHeader = "X-File-Version"

    public let status: Int
    /// The first byte the answer holds and the size of the whole file, as `Content-Range` says.
    public let lower: Int?
    public let total: Int?
    public let version: String?

    public init(status: Int, contentRange: String?, contentLength: Int? = nil, version: String?) {
        self.status = status
        let span = contentRange.flatMap(Self.span)
        lower = status == 200 ? 0 : span?.lower
        total = status == 200 ? contentLength : span?.total
        self.version = version.flatMap { $0.isEmpty ? nil : $0 }
    }

    /// `bytes 0-99/1000` as where it begins and how large the whole is.
    static func span(_ header: String) -> (lower: Int, total: Int)? {
        let words = header.split(separator: " ")
        guard words.count == 2, words[0] == "bytes" else { return nil }
        let parts = words[1].split(separator: "/")
        guard parts.count == 2, let total = Int(parts[1]),
            let lower = parts[0].split(separator: "-").first.flatMap({ Int($0) })
        else { return nil }
        return (lower, total)
    }

    /// What is wrong with the answer for everybody, whatever was asked, or nil.
    ///
    /// - Parameter ticketed: the request carried a ticket, so a server that knows nothing of it may
    ///   only have restarted.
    public func refusal(ticketed: Bool) -> DownloadTrouble? {
        switch status {
        case 200, 206: return nil
        case 401, 403: return .signedOut
        case 404, 410: return ticketed ? .ticketGone : .missing
        case 416: return .changed
        case 422: return .cannotConvert
        default: return .passing
        }
    }

    /// What is wrong with `length` bytes that came for one piece of a file, or nil when they are it.
    ///
    /// A server that answers a range with the whole file has done nothing wrong, and its bytes are
    /// the piece only when the piece is the whole file.
    public func trouble(
        piece: ClosedRange<Int>, length: Int, total known: Int, version expected: String?, ticketed: Bool
    ) -> DownloadTrouble? {
        if let refusal = refusal(ticketed: ticketed) { return refusal }
        if let version, let expected, version != expected { return .changed }
        if let total, total != known { return .changed }
        guard lower == piece.lowerBound, length == piece.count else { return .passing }
        return nil
    }

    /// The transport's own errors: what the disk had no room for ends a download, and everything
    /// else passes.
    public static func trouble(code: Int) -> DownloadTrouble {
        let full = [URLError.Code.cannotWriteToFile, .cannotCreateFile].map(\.rawValue)
        return full.contains(code) ? .noSpace : .passing
    }

    /// What a backend threw while it was asked for a ticket.
    public static func trouble(_ error: any Error) -> DownloadTrouble {
        guard case AgentError.http(let status, _) = error else { return .passing }
        return DownloadAnswer(status: status, contentRange: nil, version: nil).refusal(ticketed: false) ?? .passing
    }
}
