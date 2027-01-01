import Foundation

/// The setup steps on their way to the computer that will run the agent, which is often across the room from the phone
/// with nothing between them but the person holding both.
///
/// What travels is one address. AirDrop opens it on a Mac with nothing to read or paste first, a message carries it
/// anywhere else, and it is short enough to type off the phone's screen. The page behind it knows the computer's system
/// and has the install line under a Copy button (`src/pages/ts.astro` in Midgar's site).
public enum SetupHandoff: Sendable {
    public static let tailscaleDownloadURL = "https://tailscale.com/download"
    public static let pageAddress = "midgarcorp.cc/ts"
    public static let pageURL = "https://midgarcorp.cc/ts"

    /// The address with a sentence around it, for whatever carries words.
    public static var message: String {
        Localized.text(
            "Set up my coding agents on this computer: open %@ and copy the line it shows into a terminal. Use the same Tailscale account as my phone.",
            pageURL)
    }

    /// What the address is called where a preview of it is drawn.
    public static var previewTitle: String { Localized.text("Set up this computer for Tailscode") }

    public static var action: String { Localized.text("Send to my computer") }
}
