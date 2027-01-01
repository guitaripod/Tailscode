import Foundation

/// How making a picture is reached, and what the control promises before it is pressed. The video
/// forge's own entry point, said about the other thing that machine does — one title, one SF
/// Symbol and one text glyph everywhere, so a menu row, a lane pill and a phone's button cannot
/// disagree about what they open.
public enum ImageGenEntryPoint {
    public static var title: String { Localized.text("Image") }

    /// The title on a menu row, where the ellipsis is the convention for "this opens something".
    public static var menuTitle: String { Localized.text("Image…") }

    public static var symbol: String { "photo.on.rectangle.angled" }

    public static var glyph: String { "◼" }

    /// What the control promises, which is a different promise before a renderer exists: one
    /// opens a box you describe a picture in, the other opens the setup that makes that possible.
    public static func tooltip(configured: Bool) -> String {
        configured
            ? Localized.text("Describe a picture and watch it be made")
            : Localized.text("Set up the machine that makes pictures")
    }
}
