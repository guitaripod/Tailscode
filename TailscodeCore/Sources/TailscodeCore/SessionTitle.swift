import Foundation

/// What a conversation is called once this app's own summoning word is taken off its head.
///
/// A chat sent at ultracode leads its prompt with the word (``UltracodeSwitch/prompt(_:effort:)``),
/// and the agents name a chat after the words they were sent. Left alone, every list, notice and
/// card would read "Ultracode: fix the login" beside a rainbow chip that already says ultracode —
/// the word is the mechanism, never the subject. Text that does not open with it is returned
/// untouched, and a title that is nothing but the word keeps it rather than becoming nameless.
///
/// Shared with the notification service, which dresses titles it did not write, so it depends on
/// nothing but Foundation.
public enum SessionTitle {
    /// The word an ultracode prompt leads with, in the one spelling every client and agent uses.
    public static let summoningWord = "ultracode"

    private static let summoning = try! NSRegularExpression(
        pattern: #"^\s*ultracode\b(?:\s*[:：]\s*|\s*[—–]\s*|\s+)"#,
        options: [.caseInsensitive])

    /// A title as a person should read it: the leading word and its separator gone, the rest of
    /// the title as the server wrote it with its first letter raised, because a prompt begins in
    /// lower case and the server only capitalised the word in front of it.
    public static func plain(_ title: String) -> String {
        guard title.range(of: summoningWord, options: .caseInsensitive) != nil else { return title }
        let range = NSRange(title.startIndex..., in: title)
        guard let match = summoning.firstMatch(in: title, options: [], range: range),
            let stripped = Range(match.range, in: title)
        else { return title }
        let rest = title[stripped.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines)
        guard !rest.isEmpty else { return title.trimmingCharacters(in: .whitespacesAndNewlines) }
        return rest.prefix(1).uppercased() + String(rest.dropFirst())
    }
}
