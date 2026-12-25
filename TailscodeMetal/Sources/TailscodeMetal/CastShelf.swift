import CCastArt
import TailscodeCore

/// The sculpted characters as this program carries them.
public enum CastShelf {
    /// Hands Core the way to them, before the first face or icon is drawn.
    public static func open() { _ = opened }

    private static let opened: Void = CastArt.register { name in
        var length = 0
        return tailscode_cast_art(name, &length).map { UnsafeRawBufferPointer(start: $0, count: length) }
    }
}
