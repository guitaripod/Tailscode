import CodingAgentKit
import Foundation

/// What kind of media a file is, read from its type or, failing that, its extension.
public enum MediaKind: String, Sendable, CaseIterable {
    case picture
    case video
    case audio
    /// A 3D model, which a client shows as something to turn (`Model3DReading`).
    case model
    /// Words or a page to read (`DocumentKind`), which a client that has a reader shows as a card.
    case document

    /// Whether a player opens it, rather than an eye or a hand.
    public var isPlayed: Bool { self == .video || self == .audio }

    /// The kind and type a path's extension names, or nil for anything that is not media.
    public static func of(path: String) -> (kind: MediaKind, mime: String)? {
        guard let dot = path.lastIndex(of: "."), path[dot...].count > 1 else { return nil }
        let ext = path[path.index(after: dot)...].lowercased()
        guard !ext.contains("/") else { return nil }
        return types[ext]
    }

    /// Whether AVFoundation plays a file of this extension. WebM, Matroska and Ogg are mpv's alone,
    /// so an Apple client says it cannot play them rather than showing a player that never starts.
    public static func playsOnApple(path: String) -> Bool {
        guard let dot = path.lastIndex(of: ".") else { return false }
        return applePlayable.contains(path[path.index(after: dot)...].lowercased())
    }

    private static let applePlayable: Set<String> = [
        "mp4", "m4v", "mov", "mp3", "m4a", "aac", "wav", "flac", "aif", "aiff", "caf",
    ]

    private static let types: [String: (kind: MediaKind, mime: String)] = [
        "png": (.picture, "image/png"), "jpg": (.picture, "image/jpeg"),
        "jpeg": (.picture, "image/jpeg"), "gif": (.picture, "image/gif"),
        "webp": (.picture, "image/webp"), "heic": (.picture, "image/heic"),
        "heif": (.picture, "image/heif"), "avif": (.picture, "image/avif"),
        "bmp": (.picture, "image/bmp"), "tif": (.picture, "image/tiff"),
        "tiff": (.picture, "image/tiff"),
        "mp4": (.video, "video/mp4"), "m4v": (.video, "video/x-m4v"),
        "mov": (.video, "video/quicktime"), "webm": (.video, "video/webm"),
        "mkv": (.video, "video/x-matroska"),
        "mp3": (.audio, "audio/mpeg"), "m4a": (.audio, "audio/mp4"), "aac": (.audio, "audio/aac"),
        "wav": (.audio, "audio/wav"), "flac": (.audio, "audio/flac"), "ogg": (.audio, "audio/ogg"),
        "oga": (.audio, "audio/ogg"), "opus": (.audio, "audio/ogg"), "aif": (.audio, "audio/aiff"),
        "aiff": (.audio, "audio/aiff"), "caf": (.audio, "audio/x-caf"),
        "blend": (.model, "model/x-blend"), "usdz": (.model, "model/vnd.usdz+zip"),
        "usd": (.model, "model/vnd.usd"), "usda": (.model, "model/vnd.usd"),
        "usdc": (.model, "model/vnd.usd"), "glb": (.model, "model/gltf-binary"),
        "gltf": (.model, "model/gltf+json"), "fbx": (.model, "model/x-fbx"),
        "obj": (.model, "model/obj"), "stl": (.model, "model/stl"), "ply": (.model, "model/x-ply"),
        "md": (.document, "text/markdown"), "markdown": (.document, "text/markdown"),
        "html": (.document, "text/html"), "htm": (.document, "text/html"),
    ]
}
