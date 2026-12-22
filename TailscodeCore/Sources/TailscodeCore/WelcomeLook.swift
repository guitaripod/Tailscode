import Foundation

/// The look a newcomer starts in, and the one small choice the welcome offers about it.
///
/// Someone opening the app for the first time is dressed in Outer Rim, a theme that is a place as
/// well as a palette, because a first screen in the system's plain colours says nothing about
/// what the app can look like. It is a start and not a rule: the welcome draws it beside Cloud
/// Nine, the other place, as two previews one press apart, says in a sentence what the two have
/// that a palette has not, and leaves every other theme to Settings. Nobody who was here before is
/// repainted: a client that already holds servers, or a choice, is only marked as welcomed.
public struct WelcomeLook: Sendable, Equatable {
    public struct Choice: Sendable, Equatable, Identifiable {
        public let theme: AppTheme
        public let isChosen: Bool
        public var id: String { theme.id }
        public var title: String { theme.name }
    }

    /// What the pair of previews is called to somebody who cannot see them.
    public let title: String
    /// Why these two, and where the rest are, a line each.
    public let caption: String
    public let choices: [Choice]

    /// The theme a first launch wears.
    public static let newcomerID = AppTheme.outerRim.id

    /// Set once a client has decided whether its person is new, so the decision is made once.
    public static let welcomedKey = "tailscode.theme.welcomed"

    /// The theme to store for this launch, or nil to leave everything as it is: only somebody
    /// new, who has chosen nothing, is dressed.
    public static func themeForNewcomer(isNewcomer: Bool, stored: String?) -> String? {
        isNewcomer && stored == nil ? newcomerID : nil
    }

    /// The choice the welcome draws. Somebody wearing neither, who has a theme from before and no
    /// server left, sees both with neither chosen.
    public static func reading(wearing: String) -> WelcomeLook {
        let shelf = ThemeShelf.places
        return WelcomeLook(
            title: Localized.text("Look"),
            caption: [shelf.reason, Localized.text("Every other theme is in Settings.")]
                .compactMap { $0 }.joined(separator: "\n"),
            choices: shelf.themes.map { Choice(theme: $0, isChosen: wearing == $0.id) })
    }
}

extension ThemeSelection {
    /// Decides, once, whether this is somebody's first launch, and dresses a newcomer. A client
    /// calls it at the point where it knows whether anything was here before, which is never
    /// before saved state can be read. True when it changed what the app wears.
    @discardableResult
    public static func welcome(newcomer: Bool) -> Bool {
        let store = UserDefaults.standard
        guard !store.bool(forKey: WelcomeLook.welcomedKey) else { return false }
        store.set(true, forKey: WelcomeLook.welcomedKey)
        guard
            let id = WelcomeLook.themeForNewcomer(
                isNewcomer: newcomer, stored: store.string(forKey: themeKey))
        else { return false }
        setThemeID(id)
        return true
    }

    /// The welcome's choice as things stand.
    public static var welcomeLook: WelcomeLook {
        WelcomeLook.reading(wearing: themeID)
    }
}
