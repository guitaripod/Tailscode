import Foundation

/// Localized text for code that lives in this package rather than in an app target.
///
/// The string catalogue stays where it is — in each app's own resources — because `String
/// (localized:)` resolves against `Bundle.main` by default and a package's `.module` bundle would
/// silently fall back to the English key in every other language. `bundle:` is not an option
/// either: that overload does not exist on Linux, where `Bundle.localizedString` is the whole of
/// the API.
///
/// Arguments go through `String(format:)` rather than Swift interpolation, because a catalogue
/// entry may reorder them (`%2$@ … %1$@`) for a language whose word order differs.
public enum Localized {
    public static func text(_ key: String) -> String { catalogue.entry(for: key) }

    public static func text(_ key: String, _ arguments: CVarArg...) -> String {
        String(format: catalogue.entry(for: key), arguments: arguments)
    }

    private static let catalogue = LocalizedCatalogue()
}

/// The catalogue's entries as they were first read. A bundle bridges a key and looks it up again
/// each time it is asked, and one Megatron card asks for dozens while the page it comes into view
/// on is moving. The language of a running app never changes, so an entry is read once.
private final class LocalizedCatalogue: @unchecked Sendable {
    /// More entries than any catalogue here has; a key made from other words is not kept past it.
    private static let limit = 16_384

    private let lock = NSLock()
    private var entries: [String: String] = [:]

    func entry(for key: String) -> String {
        if let known = lock.withLock({ entries[key] }) { return known }
        let read = Bundle.main.localizedString(forKey: key, value: key, table: nil)
        lock.withLock {
            if entries.count < Self.limit { entries[key] = read }
        }
        return read
    }
}
