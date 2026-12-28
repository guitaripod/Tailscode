import Foundation

/// What a waiting message carries besides its words, as the one mark its row wears for it. Files
/// of more than one kind are told as files.
public enum QueueMedia: Sendable, Hashable, CaseIterable {
    case picture
    case video
    case sound
    case file

    /// The mark for these files, or nil where there are none.
    public init?(mimes: [String]) {
        let kinds = Set(mimes.map(Self.kind))
        guard let first = kinds.first else { return nil }
        self = kinds.count == 1 ? first : .file
    }

    private static func kind(_ mime: String) -> QueueMedia {
        let mime = mime.lowercased()
        if mime.hasPrefix("image/") { return .picture }
        if mime.hasPrefix("video/") { return .video }
        if mime.hasPrefix("audio/") { return .sound }
        return .file
    }

    /// The symbol it wears on the Apple clients.
    public var symbol: String {
        switch self {
        case .picture: return "photo"
        case .video: return "video"
        case .sound: return "waveform"
        case .file: return "paperclip"
        }
    }
}
