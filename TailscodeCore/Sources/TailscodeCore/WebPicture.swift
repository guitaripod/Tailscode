import CodingAgentKit
import Foundation

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

/// A picture an answer shows by writing where it is on the web.
///
/// An agent asked for photos answers with their addresses, and a line of address is not a photo.
/// An address that names a picture is drawn as one, where it was written, with the address itself
/// one press away in the picture's menu. It is fetched by this device straight from the site, so it
/// follows the same rules a link's card does: only the public web is asked (``LinkReach``), and
/// nothing is when link previews are off.
///
/// A picture is carried as a file whose `url` is its web address, which is what tells it from one
/// on the conversation's machine. A picture the site refuses is a link again
/// (``refuse(_:for:)``), so a dead address never leaves an empty tile.
public enum WebPicture {
    /// The most pictures one piece of text shows; the addresses past it stay links.
    public static let limit = 48

    /// How long an address nobody could reach is left alone before it is tried again.
    static let unreachableMemory: TimeInterval = 600

    /// The picture at `address` as a file. `label` names it when the address has no file name.
    public static func reference(_ address: String, label: String? = nil) -> FileReference {
        let name = lastComponent(of: address)
        let type = type(ofSuffix: suffix(of: name))
        let words = label?.replacingOccurrences(of: "/", with: "-").trimmingCharacters(in: .whitespaces)
        let filename =
            type != nil
            ? name.removingPercentEncoding ?? name
            : words.flatMap { $0.isEmpty ? nil : String($0.prefix(80)) } ?? host(of: address)
        return FileReference(
            mime: type ?? "image/*", url: address,
            filename: filename.replacingOccurrences(of: "/", with: "-"))
    }

    /// The web address a file is read from, or nil for a file on the conversation's machine.
    public static func address(of file: FileReference) -> String? {
        guard file.path == nil, (file.mime ?? "").hasPrefix("image/"), let url = file.url,
            url.hasPrefix("https://") || url.hasPrefix("http://")
        else { return nil }
        return url
    }

    /// The row a picture is, under the name its text's rows share. It carries the address and not a
    /// place in the text, because every client keeps a picture's pixels by its row, and a place is
    /// another picture's the moment one above it turns out to be a dead link.
    public static func rowKey(_ file: FileReference, under base: String) -> String {
        "\(base):\(file.url ?? "")"
    }

    /// Whether an address written in a sentence is drawn as a picture.
    public static func isShown(_ address: String) -> Bool {
        names(address, asPicture: false) && !isRefused(address)
    }

    /// Whether an address names a picture this device may ask for: by its extension or the format
    /// it asks for, or, written as a markdown picture, by not naming anything else.
    static func names(_ address: String, asPicture: Bool) -> Bool {
        let kind = suffix(of: lastComponent(of: address))
        guard type(ofSuffix: kind) != nil || asksForPicture(address) || (asPicture && kind == nil), let url = URL(string: address)
        else { return false }
        return LinkReach.allows(url)
    }

    /// A number that moves when which addresses are refused does, for a client that remembers the
    /// rows it built. A refusal that has run out is dropped as this is read.
    public static var revision: Int {
        lock.withLock {
            guard let soonest, soonest < Date() else { return changes }
            refusals = refusals.filter { $0.value >= Date() }
            self.soonest = refusals.values.min()
            changes += 1
            return changes
        }
    }

    static func isRefused(_ address: String) -> Bool {
        lock.withLock {
            guard let until = refusals[address] else { return false }
            return until >= Date()
        }
    }

    /// Makes a picture its address again: the site has none there, or nobody could reach it. Every
    /// open transcript hears of it the way it hears of a missing file (``MediaMisses/didChange``).
    public static func refuse(_ file: FileReference, for time: TimeInterval = .infinity) {
        guard let address = address(of: file) else { return }
        let added = lock.withLock {
            let isNew = refusals[address].map { $0 < Date() } ?? true
            let until = Date(timeIntervalSinceNow: min(time, 86_400 * 365))
            refusals[address] = until
            soonest = min(soonest ?? until, until)
            changes += 1
            return isNew
        }
        guard added else { return }
        NotificationCenter.default.post(name: MediaMisses.didChange, object: nil, userInfo: ["url": address])
    }

    private static let lock = NSLock()
    nonisolated(unsafe) private static var refusals: [String: Date] = [:]
    /// When the first of the refusals runs out.
    nonisolated(unsafe) private static var soonest: Date?
    nonisolated(unsafe) private static var changes = 0

    /// The type of a picture with this extension. A drawing (`svg`) is a document no client draws,
    /// and is not one.
    private static func type(ofSuffix suffix: String?) -> String? {
        guard let suffix, let media = MediaKind.of(path: "picture.\(suffix)"), media.kind == .picture else { return nil }
        return media.mime
    }

    /// The part of an address after its host and before its query, without its folders.
    private static func lastComponent(of address: String) -> String {
        guard let scheme = address.range(of: "://") else { return "" }
        let path = address[scheme.upperBound...].prefix { $0 != "?" && $0 != "#" }
        guard let slash = path.lastIndex(of: "/") else { return "" }
        return String(path[path.index(after: slash)...])
    }

    private static func suffix(of name: String) -> String? {
        guard let dot = name.lastIndex(of: "."), dot != name.startIndex else { return nil }
        let suffix = name[name.index(after: dot)...].lowercased()
        guard (2...5).contains(suffix.count), suffix.allSatisfy({ $0.isLetter || $0.isNumber }) else { return nil }
        return suffix
    }

    /// Whether the query names a picture format, the way image hosts without file names do.
    private static func asksForPicture(_ address: String) -> Bool {
        guard let mark = address.firstIndex(of: "?") else { return false }
        return address[address.index(after: mark)...].split(separator: "&").contains { item in
            let pair = item.split(separator: "=", maxSplits: 1)
            guard pair.count == 2, pair[0] == "format" || pair[0] == "fm" else { return false }
            return type(ofSuffix: pair[1].lowercased()) != nil
        }
    }

    private static func host(of address: String) -> String {
        URL(string: address)?.host ?? "image"
    }
}

/// The bytes of a picture in a transcript, wherever it is kept.
public enum PictureBytes {
    /// A picture on the web is fetched by this device, anything else through the conversation's
    /// server. A web picture that cannot be had is refused before this throws.
    public static func load(_ file: FileReference, from backend: (any CodingAgentBackend)?) async throws -> Data {
        guard let address = WebPicture.address(of: file) else {
            guard let backend else { throw AgentError.unsupported("attachments") }
            return try await backend.attachmentData(file)
        }
        do {
            return try await WebPictureFetcher.shared.data(at: address)
        } catch {
            if !Task.isCancelled {
                WebPicture.refuse(
                    file, for: error == .refused ? .infinity : WebPicture.unreachableMemory)
            }
            throw error
        }
    }
}

/// Fetches pictures from the public web, a whole one or none.
public final class WebPictureFetcher: Sendable {
    public static let shared = WebPictureFetcher()

    /// The largest picture taken: a full-size photo from a shop, and no more.
    public static let limit = 24 << 20

    public enum Failure: Error, Equatable {
        /// The site answered, and not with a picture anyone can draw.
        case refused
        /// The site could not be reached or is not itself just now.
        case unreachable
    }

    private let downloader: BoundedDownloader
    private let reach: @Sendable (URL) -> Bool

    init(
        configuration: URLSessionConfiguration = WebPictureFetcher.defaultConfiguration(),
        reach: @escaping @Sendable (URL) -> Bool = LinkReach.allows
    ) {
        downloader = BoundedDownloader(configuration: configuration, reach: reach)
        self.reach = reach
    }

    static func defaultConfiguration() -> URLSessionConfiguration {
        let configuration = LinkPreviewFetcher.defaultConfiguration()
        configuration.timeoutIntervalForRequest = 20
        configuration.timeoutIntervalForResource = 120
        return configuration
    }

    public func data(at address: String) async throws(Failure) -> Data {
        guard let url = LinkPreviewFetcher.webURL(address), reach(url) else { throw .refused }
        let outcome = await downloader.outcome(
            url, limit: Self.limit, overflow: .fail, accept: "image/webp,image/png,image/jpeg,image/*;q=0.8",
            accepts: { Self.mayBePicture($0.mimeType) })
        switch outcome {
        case .fetched(let fetched):
            guard ImageBytes.isPicture(fetched.data) else { throw .refused }
            return fetched.data
        case .refused(let status):
            throw status.map { $0 == 408 || $0 == 429 || $0 >= 500 } == true ? .unreachable : .refused
        case .failed:
            throw .unreachable
        }
    }

    /// A picture by its type, or bytes a store hands out without one, which are then looked at.
    private static func mayBePicture(_ type: String?) -> Bool {
        guard let type = type?.lowercased() else { return true }
        return (type.hasPrefix("image/") && !type.hasPrefix("image/svg")) || type.hasSuffix("/octet-stream")
    }
}
