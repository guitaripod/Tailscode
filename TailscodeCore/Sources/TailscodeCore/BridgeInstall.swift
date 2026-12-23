import CodingAgentKit
import Foundation

/// The one command that puts a machine on Tailscode, the same for every agent.
///
/// It installs the bridge: one small server that runs Claude Code and hosts opencode and Oh My Pi
/// beside it, so which agent a person uses changes nothing about what they run. The command
/// carries no password. The bridge asks tailscaled who is on the other end of a connection and
/// admits a node signed into the machine's own Tailscale account without one
/// (`BRIDGE_TAILNET_AUTH`, default `same-user`), and for every other device the installer mints a
/// password itself and prints it inside a pairing link and a code, which is how a phone takes it.
public enum BridgeInstall {
    /// Installs or updates the bridge: a prebuilt program, its config, and a service that
    /// survives a reboot.
    public static let installCommand =
        "curl -fsSL https://raw.githubusercontent.com/guitaripod/tailscode-server/master/install.sh | bash"

    /// The same line with a password this app already holds in it, for the computer the app runs on:
    /// the app connects by itself once the server answers, with nothing to copy back. An install that
    /// is already there keeps its own password.
    ///
    /// - Parameter claudeFolder: the folder Claude Code keeps its chats and its sign-in in, when somebody
    ///   moved it (``LocalChatsFolder/moved(_:home:)``). The shell the line is pasted into may not name it,
    ///   and a server that is not told goes by `~/.claude`.
    public static func installCommand(carrying password: String, claudeFolder: String? = nil) -> String {
        let folder = claudeFolder.map { "CLAUDE_CONFIG_DIR='" + $0.replacingOccurrences(of: "'", with: "'\\''") + "' " }
        return installCommand.replacingOccurrences(
            of: "| bash", with: "| BRIDGE_PASSWORD=\(password) \(folder ?? "")bash")
    }

    /// Prints the pairing link of the server that is already on this computer, with the server's
    /// password in it whatever its tailnet vouches for: the app asks for it only where that did not
    /// let it in. On a Mac the link goes to the clipboard, so it is never on a screen.
    public static func linkCommand(on platform: FirstRunPlatform) -> String {
        let link = "BRIDGE_TAILNET_AUTH=off ~/.tailscode-server/bin/tailscode-server pair --link-only --any-host"
        return platform == .mac ? "\(link) | pbcopy" : link
    }

    /// A password nobody has to read out or type: a hundred random bits in letters and digits a shell
    /// takes as they are.
    public static func mintPassword() -> String {
        let alphabet = Array("abcdefghijkmnpqrstuvwxyz23456789")
        var random = SystemRandomNumberGenerator()
        return String((0..<20).map { _ in alphabet[Int.random(in: 0..<alphabet.count, using: &random)] })
    }

    /// Pulls a password out of whatever was pasted: the whole
    /// `BRIDGE_PASSWORD=… tailscode-server` line off the other machine's terminal
    /// carries it, so take it rather than making the user retype.
    public static func password(in text: String) -> String? {
        for token in text.split(whereSeparator: { $0.isWhitespace }) {
            guard let separator = token.range(of: "="),
                token[token.startIndex..<separator.lowerBound].uppercased().hasSuffix("PASSWORD")
            else { continue }
            let value = token[separator.upperBound...].trimmingCharacters(
                in: CharacterSet(charactersIn: "\"'"))
            guard !value.isEmpty else { continue }
            return value
        }
        return nil
    }
}
