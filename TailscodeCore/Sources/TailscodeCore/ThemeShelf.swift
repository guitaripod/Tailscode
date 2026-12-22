import Foundation

/// The catalog as a picker lays it out: the themes that are a place as well as a palette on a
/// shelf of their own at the top, with the one sentence that says why they are there, and every
/// other theme on the shelf under it.
public struct ThemeShelf: Sendable, Equatable {
    public let title: String
    /// Why these themes stand apart, or nil for the shelf that needs no reason.
    public let reason: String?
    public let themes: [AppTheme]

    /// Outer Rim and Cloud Nine: what a newcomer chooses between, and what every picker lists
    /// first.
    public static var places: ThemeShelf {
        ThemeShelf(
            title: Localized.text("Recommended"),
            reason: Localized.text(
                "More than colours: each draws its own sky behind your chats, one for night and one for day, and its lines glow in the dark."),
            themes: AppTheme.places)
    }

    public static var palettes: ThemeShelf {
        ThemeShelf(title: Localized.text("More themes"), reason: nil, themes: AppTheme.palettes)
    }
}
