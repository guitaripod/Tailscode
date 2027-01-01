import CodingAgentKit
import CodingAgentKitApple
import Foundation

/// What a video or a song an agent named says in a transcript, in the same words on every desk.
public enum MediaTileReading {
    /// The name a named file goes by: its own, or the last part of its path.
    public static func name(of file: FileReference) -> String {
        file.filename ?? file.path.map(PictureShowing.basename) ?? Localized.text("file")
    }

    /// Where a playing file is against its length (`0:12 / 1:03`), its length alone before it
    /// plays, or nil while neither is known.
    ///
    /// A length is read to the nearest second, as players print one: a container that says 7.98
    /// seconds is an eight-second song. A position counts whole seconds gone.
    public static func progress(at position: Double?, of duration: Double?) -> String? {
        let length = duration.flatMap { $0.isFinite && $0 > 0 ? $0.rounded() : nil }
        guard let position, position.isFinite, position >= 0 else { return length.map(Elapsed.stopwatch) }
        guard let length else { return Elapsed.stopwatch(position) }
        return "\(Elapsed.stopwatch(min(position, length))) / \(Elapsed.stopwatch(length))"
    }

    /// How far through its length a playing file is, from 0 to 1.
    public static func fraction(at position: Double?, of duration: Double?) -> Double {
        guard let position, let duration, duration.isFinite, duration > 0, position.isFinite else {
            return 0
        }
        return min(1, max(0, position / duration))
    }

    public static func kindWord(_ kind: MediaKind) -> String {
        switch kind {
        case .picture: return Localized.text("Picture")
        case .video: return Localized.text("Video")
        case .audio: return Localized.text("Audio")
        case .model: return Localized.text("3D model")
        case .document: return Localized.text("Document")
        }
    }

    /// The tile's name line: the file's name, and its kind and length once they are known.
    public static func caption(name: String, kind: MediaKind, duration: Double?) -> String {
        var parts = [name, kindWord(kind)]
        if let length = progress(at: nil, of: duration) { parts.append(length) }
        return parts.joined(separator: " · ")
    }

    /// The one quiet line a file stands as when the server has nothing at that path.
    public static func missing(_ name: String) -> String {
        Localized.text("%@ · not found on the server", name)
    }

    /// A server that cannot send this kind of file at all (opencode 1.x sends only pictures).
    public static func unsendable(_ name: String) -> String {
        Localized.text("%@ · this server can't send it", name)
    }

    /// A file this device has no player for: WebM, Matroska and Ogg on Apple's.
    public static func unplayable(_ name: String) -> String {
        Localized.text("%@ · can't play on this device", name)
    }

    /// A fetch that failed for a reason worth trying again.
    public static func unreachable(_ name: String) -> String {
        Localized.text("%@ · couldn't load, try again", name)
    }

    /// Why a file could not be had, read from what the backend threw.
    public static func failure(_ error: any Error) -> NamedMediaFailure {
        switch error {
        case AgentError.http(let status, _) where status == 404 || status == 410:
            return .missing
        case AgentError.http(let status, _) where status == 415 || status == 422:
            return .unplayable
        case AgentError.unsupported:
            return .unsendable
        default:
            return .unreachable
        }
    }

    public static func words(_ failure: NamedMediaFailure, name: String) -> String {
        switch failure {
        case .missing: return missing(name)
        case .unsendable: return unsendable(name)
        case .unplayable: return unplayable(name)
        case .unreachable: return unreachable(name)
        }
    }
}

/// Where a named video or song is played from.
public enum MediaSourcing {
    /// The file itself, when the server that named it is this machine and the file can be read here.
    ///
    /// Asking the server for it would send every byte through a process that keeps out of the way of
    /// the person's own programs, so a busy machine starves the clip on it first. Nil for a server
    /// elsewhere, a path that is not absolute, and a file that cannot be read, which are the server's
    /// to answer.
    public static func localPath(
        of file: FileReference, on server: ConnectionProfile?,
        isThisMachine: (ConnectionProfile) -> Bool = QuickAskLocal.isThisMachine,
        isReadable: (String) -> Bool = isReadableFile
    ) -> String? {
        guard let server, let path = ServerFile.path(of: file) ?? file.path, path.hasPrefix("/"),
            isThisMachine(server), isReadable(path)
        else { return nil }
        return path
    }

    public static func isReadableFile(_ path: String) -> Bool {
        var isDirectory: ObjCBool = false
        let manager = FileManager.default
        return manager.fileExists(atPath: path, isDirectory: &isDirectory) && !isDirectory.boolValue
            && manager.isReadableFile(atPath: path)
    }
}

/// Why a named file is not drawn as a player.
public enum NamedMediaFailure: Error, Sendable, Equatable {
    case missing
    case unsendable
    case unplayable
    case unreachable

    /// Whether asking again could change the answer.
    public var isRetryable: Bool { self == .unreachable }
}
