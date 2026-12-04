import CodingAgentKit
import Foundation

/// What the server wants for a password, said once so every desk says the same thing: always
/// one, the password in the install command. A form beside that command says so, a field that
/// stands alone names where the password came from, and a refusal names where it lives on the
/// machine.
public enum ServerPasswordRule {
    /// Beside the install command the app minted.
    public static var line: String {
        Localized.text("claude-bridge always needs a password — the one in the command above.")
    }

    /// Under a password field that stands alone.
    public static var summary: String {
        Localized.text("claude-bridge always wants one — the password you set as BRIDGE_PASSWORD when you installed it.")
    }

    /// What a server that answered and refused is asking for, and where to look for it.
    public static func refusalDetail(host: String) -> String {
        Localized.text(
            "Good news: something is answering at %@. Enter the password it was started with — the one you set as BRIDGE_PASSWORD.",
            host)
    }
}
