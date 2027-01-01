import Foundation

/// The control that opens the forge, and what it says on each of the three desks.
///
/// Video generation was reachable through a settings menu on one client and a menu-bar item on
/// another, which is where a preference lives rather than where an action does. It is an action —
/// the same weight as starting a chat — so it gets a control of its own beside the app's other
/// primary ones, wearing one title, one symbol and one glyph everywhere.
public enum ForgeEntryPoint {
    public static var title: String { Localized.text("Video") }

    /// The title on a menu row, where the ellipsis is the convention for "this opens something".
    public static var menuTitle: String { Localized.text("Video…") }

    /// SF Symbols for the Apple clients; the text clients map it to `glyph`, the way every other
    /// toolkit-free icon in this package is carried.
    public static var symbol: String { "film.stack" }

    public static var glyph: String { "▶" }

    /// What the control promises, which is a different promise before a renderer exists: one opens
    /// a box you describe a video in, the other opens the setup that makes that possible.
    public static func tooltip(configured: Bool) -> String {
        configured
            ? Localized.text("Describe a video and watch it be made")
            : Localized.text("Set up the machine that makes videos")
    }

    public static func accessibilityLabel(rendering: Bool) -> String {
        rendering ? Localized.text("Video: rendering") : title
    }

    /// The mark the control wears while a render is out, so a person who closed the surface can
    /// still see that the other machine is working. Nil when nothing is running — a badge on an
    /// idle control is a decoration, and this vocabulary has none.
    public static func activity(rendering: Bool) -> ActivityKind? {
        rendering ? .working : nil
    }
}
