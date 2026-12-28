import Foundation

/// The words a selection puts on the clipboard: the letters a reader selected and nothing about how
/// they were set, so a paste into a mail or a document takes that document's own type.
public enum CopiedWords {
    /// A picture drawn among the words (`CleanMark`'s glyph, a rule) stands in the text as one
    /// character that means nothing anywhere else, so it is left out with the space that held it.
    public static func plain(_ selected: String) -> String {
        selected
            .replacingOccurrences(of: "\u{00A0}\u{FFFC}", with: "")
            .replacingOccurrences(of: "\u{FFFC}", with: "")
    }
}
