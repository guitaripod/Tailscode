import Foundation

/// Where the sculpted characters are read from: `CCastArt`, which only an app links, or the folder named by
/// `TAILSCODE_CAST_ART`. Where nobody registered one, a widget or a tool, every character stays the flat
/// drawing it was.
public enum CastArt {
    public typealias Lookup = @Sendable (_ name: String) -> UnsafeRawBufferPointer?

    private static let shelf = ArtShelf(folder: "TAILSCODE_CAST_ART")

    /// Hands Core the way to the files the app carries, before the first character is drawn. What it answers
    /// must stay where it is for as long as the process runs.
    public static func register(_ lookup: @escaping Lookup) { shelf.lookup = lookup }

    static func bytes(_ name: String) -> RaidArtBytes? { shelf.bytes(name) }
}
