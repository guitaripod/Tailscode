import Foundation

/// The Live Activity moment, in the words the chat and the Pro sheet share.
///
/// The free app keeps one card, so a second running session is the first time somebody meets Pro
/// without being told about it: the chat says what the missing card was and the sheet repeats it
/// where a press takes them. `ProOffer`'s stance binds here — a fact about their own turns and what
/// they would get, never a countdown, and never a word about what the app needs.
public enum ProActivityNote: Sendable {
    /// What the chat says where the refusal happened.
    public static var title: String { Localized.text("One turn on the Lock Screen") }

    /// The line under it, naming the limit plainly and what lifts it.
    public static var detail: String { Localized.text("Pro follows every running turn.") }

    public static var action: String { Localized.text("See Pro") }

    /// What the Pro sheet leads with when the limit brought somebody there.
    public static var sheetHeadline: String { Localized.text("Every turn on the Lock Screen") }

    /// The line under that headline: what the buyer gets, on every machine. How Pro is paid for is
    /// the plans' to say, right under it.
    public static var sheetPitch: String {
        Localized.text("Pro keeps a Live Activity for every running session, on every machine.")
    }
}
