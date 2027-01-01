import CodingAgentKit
import Foundation

/// The files the agent named that turned out not to be there, so a picture that is gone stands as
/// one quiet line like a missing video does, rather than as an empty tile.
///
/// A client notes a miss where its fetch learns of it (`note(_:)`), and `MediaMentions` reads the
/// set when it builds the parts: a picture it names that is missed is drawn under
/// `MediaMisses.missingMime`, which every client draws as `MediaTileReading.missing`. A client
/// listens for `didChange` to build its rows again.
public enum MediaMisses {
    public static let didChange = Notification.Name("MediaMisses.didChange")

    /// The type a missed picture is carried under: no client draws it as a picture.
    public static let missingMime = "application/x-tailscode-missing"

    private static let lock = NSLock()
    nonisolated(unsafe) private static var urls: Set<String> = []
    nonisolated(unsafe) private static var drawn: Set<String> = []
    private static let capacity = 8192

    /// Says this device has a picture's pixels, whole or cut down, so the file going away is no
    /// longer the picture going away: what has been seen stays where it was seen. Pressed to be seen
    /// whole, a picture whose file its agent had cleaned up since used to leave the chat under the
    /// finger.
    public static func hold(_ file: FileReference) {
        guard let url = address(of: file) else { return }
        let found = lock.withLock {
            if drawn.count >= capacity { drawn.removeAll(keepingCapacity: true) }
            drawn.insert(url)
            guard urls.remove(url) != nil else { return false }
            changes += 1
            return true
        }
        if found { NotificationCenter.default.post(name: didChange, object: nil, userInfo: ["url": url]) }
    }

    /// The address a file is known by whichever size of it was asked for.
    private static func address(of file: FileReference) -> String? {
        guard let url = file.url, ServerFile.path(of: file) != nil else { return nil }
        return url.range(of: "&fit=", options: .backwards).map { String(url[..<$0.lowerBound]) } ?? url
    }

    /// Records that a named file is not on its server. Only a reference an agent named counts, and
    /// only one this device holds nothing of (`hold(_:)`).
    public static func note(_ file: FileReference) {
        guard let url = address(of: file) else { return }
        let added = lock.withLock {
            guard !drawn.contains(url), urls.insert(url).inserted else { return false }
            changes += 1
            return true
        }
        guard added else { return }
        NotificationCenter.default.post(name: didChange, object: nil, userInfo: ["url": url])
    }

    /// Whether an error a fetch threw says the file is not there.
    public static func isMissing(_ error: any Error) -> Bool {
        if case AgentError.http(let status, _) = error { return status == 404 || status == 410 }
        return false
    }

    public static func contains(_ url: String) -> Bool {
        lock.withLock { urls.contains(url) }
    }

    /// How many times the files known to be missing have changed, so a number that stands is the same
    /// files.
    static var revision: Int { lock.withLock { changes } }
    nonisolated(unsafe) private static var changes = 0

    public static func isMissed(_ file: FileReference) -> Bool { file.mime == missingMime }
}

/// Where each named video or song was left, so opening it again starts there. A file of a few
/// seconds starts from the top, and so does one left within its last few seconds.
public enum MediaPlayhead {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var positions: [String: Double] = [:]

    public static func keep(_ seconds: Double, of duration: Double?, for key: String) {
        lock.withLock {
            guard seconds.isFinite, seconds > 3 else {
                positions[key] = nil
                return
            }
            if let duration, duration.isFinite, seconds > duration - 3 {
                positions[key] = nil
                return
            }
            if positions.count > 256, positions[key] == nil { positions.removeAll() }
            positions[key] = seconds
        }
    }

    public static func start(for key: String) -> Double? {
        lock.withLock { positions[key] }
    }
}

/// How a named video plays: one of a few seconds loops like a picture that moves, anything longer
/// plays once.
public enum MediaLoop {
    public static let longest: Double = 20

    public static func loops(duration: Double?) -> Bool {
        guard let duration, duration.isFinite, duration > 0 else { return false }
        return duration <= longest
    }
}

/// What this app tells every server it shows, on every request (`ClientFeatures`): a bridge then
/// starts a conversation's agent knowing that a path it writes shows the file, and holds the
/// leave a hosted agent asks for until a card here has answered it. What only some servers are
/// told, the chats a bridge's hosted agents hold themselves, is said server by server
/// (``AgentChatsGate``).
public enum TailscodeClientFeatures {
    public static func declare() {
        ClientFeatures.declare([ClientFeatures.mediaByPath, ClientFeatures.modelsByPath, ClientFeatures.permissions])
    }
}

/// What a file is, for one that has not proved to be something else.
extension MediaKind {
    public static func of(_ file: FileReference) -> MediaKind? {
        guard !MediaMisses.isMissed(file) else { return nil }
        let mime = (file.mime ?? "").lowercased()
        if mime.hasPrefix("image/") { return .picture }
        if mime.hasPrefix("video/") { return .video }
        if mime.hasPrefix("audio/") { return .audio }
        if mime.hasPrefix("model/") { return .model }
        return (file.filename ?? file.path).flatMap { of(path: $0)?.kind }
    }
}
