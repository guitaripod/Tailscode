import AppKit
import TailscodeCore

/// Everything a picker is drawn from that is not what it says: the theme, light or dark, and how
/// large the words are. A colour on the Mac belongs to the theme it was asked of and a font to the
/// size it was made at, so a picker kept from before a change is let go of, never recoloured.
@MainActor
struct PickerLook: Equatable {
    private let theme = ThemeSelection.themeID
    private let isDark = ThemePalette.appearance.isDark
    private let zoom = MacTheme.UIScale.zoom
    private let type = TypeScaleStore.current()

    static var current: PickerLook { PickerLook() }
}
