import Foundation

/// What the GPU renderer is called and how it explains itself, written once so every client that
/// grows the renderer says the same thing about it.
///
/// The name is a promise the person can check: Metal is the graphics framework the words are drawn
/// with, so it stays English in every language, the way a product name does. Every figure in the
/// reasons was measured with `TAILSCODE_BENCH_STREAM` on the named device, Classic against Metal
/// Chat on the same stream, and a reason never names a device it was not measured on.
public enum MetalChatWords {
    public static let name = "Metal Chat"

    public struct Reason: Sendable, Equatable {
        public let symbol: String
        public let title: String
        public let body: String
    }

    public static var tagline: String {
        Localized.text("Every word of every answer, drawn by the GPU.")
    }

    public static func state(on: Bool) -> String {
        on
            ? Localized.text("On. The GPU is writing your answers.")
            : Localized.text("Off. Classic is writing your answers.")
    }

    public static var unavailable: String {
        Localized.text("This device has no GPU Tailscode can reach, so Classic writes every answer.")
    }

    public static var meaningTitle: String { Localized.text("What it means") }

    public static var meaning: String {
        Localized.text(
            "Metal is Apple's framework for drawing on the graphics chip, the one games are made with. With Metal Chat on, the text system still sets every word in its place, and the GPU paints it there. An answer stops being a string that gets recoloured and becomes a scene that gets drawn."
        )
    }

    public static var reasonsTitle: String { Localized.text("Why it's awesome") }

    public static var reasons: [Reason] {
        [
            Reason(
                symbol: "sparkles",
                title: Localized.text("Ink that lands"),
                body: Localized.text(
                    "Each new letter drops in soft and a little high, then snaps sharp into place, while a pen of light rides the newest word and glows back along the line."
                )),
            Reason(
                symbol: "gauge.with.dots.needle.33percent",
                title: Localized.text("Smooth while it writes"),
                body: Localized.text(
                    "The main thread, the one that scrolls and takes your typing, does 3.7 times less work while an answer streams on an iPhone XS, and 5.5 times less on an iPad Pro."
                )),
            Reason(
                symbol: "leaf",
                title: Localized.text("Kinder to the battery"),
                body: Localized.text(
                    "A streaming answer costs a quarter of the energy on an iPad Pro, and over a third less on an iPhone XS."
                )),
            Reason(
                symbol: "checkmark.seal",
                title: Localized.text("Nothing else changes"),
                body: Localized.text(
                    "Selecting, links and VoiceOver work just as before, and anything Metal Chat can't draw is written by Classic, so no word is ever left unwritten."
                )),
        ]
    }

    public static var sideBySideTitle: String { Localized.text("Side by side") }

    public static var alphaNote: String {
        Localized.text(
            "Metal Chat is alpha. A burst too large to be a stream, a row it has no geometry for and code blocks are written by Classic. Reduce Motion turns both hands off and hands every answer over whole."
        )
    }

    /// What the switch says to someone who cannot see it, beyond its name and state.
    public static var hint: String { Localized.text("Switches who writes your answers.") }
}
