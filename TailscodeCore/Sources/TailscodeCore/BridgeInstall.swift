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
