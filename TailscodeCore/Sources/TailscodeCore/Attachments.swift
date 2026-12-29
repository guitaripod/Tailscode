import CodingAgentKit
import Foundation

/// A file waiting in the composer: read fully at pick time, so a file edited or deleted between
/// picking and sending still sends the bytes that were chosen. The id is what a chip's remove
/// button holds — two queued clicks by position would delete the wrong file.
///
/// A video, and any file too large to ride inside a message, is not read at all: the upload desk
/// keeps it (``carried``) and takes it to the server while the message is still being written.
public struct PendingAttachment: Sendable {
    public let id = UUID()
    public let name: String
    public let mime: String
    /// The file's bytes, empty for one the desk carries.
    public let data: Data
    public let carried: CarriedFile?

    public init(name: String, mime: String, data: Data) {
        self.name = name
        self.mime = mime
        self.data = data
        carried = nil
    }

    public init(carried: CarriedFile) {
        name = carried.name
        mime = carried.mime
        data = Data()
        self.carried = carried
    }

    /// What was in hand before it was sent, given back to a composer.
    public init(_ sent: PromptAttachment) {
        name = sent.filename ?? "attachment"
        mime = sent.mime
        data = sent.data ?? Data()
        carried = sent.carriedID.map {
            CarriedFile(id: $0, name: sent.filename ?? "attachment", mime: sent.mime, size: sent.size ?? 0)
        }
    }

    public var size: Int { carried?.size ?? data.count }
    /// Where the upload desk keeps the file, for one it carries.
    public var file: URL? { carried.flatMap { UploadDesk.shared.url(of: $0.id) } }
    public var isVideo: Bool { mime.hasPrefix("video/") }

    public var prompt: PromptAttachment {
        carried.map(PromptAttachment.carried) ?? PromptAttachment(mime: mime, filename: name, data: data)
    }
}

public enum AttachmentIntake {
    public struct Refusal: Error, Sendable {
        public let message: String

        public init(message: String) {
            self.message = message
        }
    }

    /// What a file that travels ahead of its message may weigh, which is what the desk keeps.
    public static let carryCap = 4 << 30

    public static let byteCap = 8 * 1024 * 1024

    /// `carrying` is whether the server takes a large file ahead of its message
    /// (`ModelAbilities.uploads`); `moving` takes the file itself, for a copy made only to be sent.
    public static func read(
        path: String, name: String? = nil, carrying: Bool = false, moving: Bool = false
    ) -> Result<PendingAttachment, Refusal> {
        let url = URL(fileURLWithPath: path)
        let name = name ?? url.lastPathComponent
        let size = (try? FileManager.default.attributesOfItem(atPath: url.resolvingSymlinksInPath().path))?[.size] as? Int
        let film = MediaKind.of(path: path).flatMap { $0.kind == .video ? $0.mime : nil }
        if carrying, let size, size > carryCap {
            return .failure(tooLarge(name, bytes: size))
        }
        if carrying, film != nil || (size ?? 0) > byteCap {
            return carry(url, name: name, mime: film ?? mime(forExtension: url.pathExtension), moving: moving)
        }
        if let size, size > byteCap {
            return .failure(film == nil ? oversize(name, bytes: size) : needsNewerServer(name))
        }
        guard let data = try? Data(contentsOf: url) else {
            return .failure(unreadable(name))
        }
        guard data.count <= byteCap else {
            return .failure(oversize(name, bytes: data.count))
        }
        return .success(
            PendingAttachment(name: name, mime: film ?? mime(forExtension: url.pathExtension), data: data))
    }

    /// Gives a file to the upload desk, which costs nothing on a disk that can share it.
    public static func carry(
        _ url: URL, name: String, mime: String, moving: Bool = false
    ) -> Result<PendingAttachment, Refusal> {
        do {
            return .success(
                PendingAttachment(
                    carried: try UploadDesk.shared.keep(url, name: name, mime: mime, moving: moving)))
        } catch {
            return .failure(unreadable(name))
        }
    }

    private static func unreadable(_ name: String) -> Refusal {
        Refusal(message: Localized.text("Could not read %@", name))
    }

    /// The refusal for a file past what any server takes.
    public static func tooLarge(_ name: String, bytes: Int) -> Refusal {
        Refusal(message: Localized.text("%1$@ is %2$@. 4 GB is the most that can be sent.", name, sizeText(bytes)))
    }

    /// The refusal for a video on a server older than videos.
    public static func needsNewerServer(_ name: String) -> Refusal {
        Refusal(message: Localized.text("%@ stays here: this server is too old for videos. Update it and add it again.", name))
    }

    /// The refusal for a file past the cap, said before a byte of it is read: a film copied in a
    /// file manager is gigabytes, and reading it to learn it is too big is the app falling over.
    public static func oversize(_ name: String, bytes: Int) -> Refusal {
        Refusal(message: Localized.text("%@ is %@ — the cap is 8 MB", name, sizeText(bytes)))
    }

    public static func mime(forExtension ext: String) -> String {
        switch ext.lowercased() {
        case "png": return "image/png"
        case "jpg", "jpeg": return "image/jpeg"
        case "gif": return "image/gif"
        case "webp": return "image/webp"
        case "heic": return "image/heic"
        case "svg": return "image/svg+xml"
        case "pdf": return "application/pdf"
        case "json": return "application/json"
        case "zip": return "application/zip"
        case "mp3", "m4a", "aac", "wav", "flac", "ogg", "opus", "aiff", "caf":
            return MediaKind.of(path: "a." + ext)?.mime ?? "application/octet-stream"
        case "": return "application/octet-stream"
        default:
            guard let media = MediaKind.of(path: "." + ext), media.kind == .video || media.kind == .model
            else { return "text/plain" }
            return media.mime
        }
    }

    public static func sizeText(_ bytes: Int) -> String {
        if bytes >= 1024 * 1024 * 1024 {
            return String(format: "%.1f GB", Double(bytes) / (1024 * 1024 * 1024))
        }
        if bytes >= 1024 * 1024 {
            return String(format: "%.1f MB", Double(bytes) / (1024 * 1024))
        }
        if bytes >= 1024 { return String(format: "%.0f KB", Double(bytes) / 1024) }
        return "\(bytes) B"
    }
}
