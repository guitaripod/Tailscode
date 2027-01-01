import CodingAgentKit
import Foundation

/// Turns a probe outcome into the one thing that is actually wrong and the one
/// tap that fixes it. A failed connection used to read `Unreachable: <URLError>`,
/// which blames the server for what is usually a VPN toggle on this machine.
/// Toolkit-free: `symbol` is an SF Symbols name that desktop clients map to
/// their own glyphs, and `fix` is an intent each client wires to its own door.
public struct ConnectDiagnosis: Equatable, Sendable {
    public enum Fix: Equatable, Sendable {
        case none
        case openTailscale
        case openAppSettings
        case retry
        case retryOtherPort(URL)
        case usePlainHTTP(URL)
        case revealPassword
        case seePro
        /// The thing that is wrong is on the other machine, and what fixes it is a line run there.
        /// The client puts it on the clipboard and says so — never an instruction to go and read
        /// somebody's documentation, which is what "start it there" used to mean.
        case copyCommand(String)
    }

    /// What went wrong, as one of a fixed few, so a failed setup can be counted by why it failed without its words.
    public enum Cause: String, Sendable, CaseIterable {
        case offTailnet, tailnetOnly, passwordMissing, passwordRejected, notAnAgent, https, refused
        case nameNotResolved, localNetwork, noAnswer, needsPro, saveFailed, other
    }

    public let symbol: String
    public let title: String
    public let detail: String
    public let fix: Fix
    public let actionTitle: String?
    public let cause: Cause

    public init(
        symbol: String, title: String, detail: String, fix: Fix, actionTitle: String?, cause: Cause = .other
    ) {
        self.symbol = symbol
        self.title = title
        self.detail = detail
        self.fix = fix
        self.actionTitle = actionTitle
        self.cause = cause
    }

    /// The same words with no press of their own, where the page around them holds it.
    var withoutAction: ConnectDiagnosis {
        ConnectDiagnosis(symbol: symbol, title: title, detail: detail, fix: .none, actionTitle: nil, cause: cause)
    }

    public static func make(
        outcome: ConnectionProbe.Outcome,
        address: HostAddress,
        tailnetAddress: String?,
        alternatePort: URL?,
        sentPassword: Bool,
        reachability: PortReachability.Verdict?,
        deviceName: String = Localized.text("This device"),
        offersLocalNetworkSettings: Bool = false
    ) -> ConnectDiagnosis? {
        switch outcome {
        case .ok:
            return nil
        case .authFailed(.tailnetOnly):
            return ConnectDiagnosis(
                symbol: ServerAccessReading.symbol,
                title: ServerAccessReading.tailnetOnlyTitle(host: address.displayHost),
                detail: ServerAccessReading.tailnetOnlyDetail,
                fix: .openTailscale,
                actionTitle: Localized.text("Open Tailscale"),
                cause: .tailnetOnly)
        case .authFailed:
            guard sentPassword else {
                return ConnectDiagnosis(
                    symbol: "lock",
                    title: Localized.text("This server wants a password"),
                    detail: ServerPasswordRule.refusalDetail(host: address.displayHost),
                    fix: .revealPassword,
                    actionTitle: nil,
                    cause: .passwordMissing)
            }
            return ConnectDiagnosis(
                symbol: "lock.trianglebadge.exclamationmark",
                title: Localized.text("That password was rejected"),
                detail: Localized.text(
                    "The server answered, so the address is right. tailscode-server wants the password you passed as BRIDGE_PASSWORD."
                ),
                fix: .revealPassword,
                actionTitle: nil,
                cause: .passwordRejected)
        case .notAnAgentServer:
            if address.url.scheme == "https", let plain = plainHTTP(for: address.url) {
                return httpsDiagnosis(plain: plain)
            }
            let detail = Localized.text(
                "Something on %@ answered, but not as a coding agent Tailscode knows. Run the install command on that machine again, then try once more.",
                machine(of: address))
            if let alternatePort, let port = alternatePort.port {
                return ConnectDiagnosis(
                    symbol: "questionmark.app",
                    title: Localized.text("That isn't an agent server"),
                    detail: detail,
                    fix: .retryOtherPort(alternatePort),
                    actionTitle: Localized.text("Try port %@", "\(port)"),
                    cause: .notAnAgent)
            }
            return ConnectDiagnosis(
                symbol: "questionmark.app",
                title: Localized.text("That isn't an agent server"),
                detail: detail,
                fix: .retry,
                actionTitle: Localized.text("Try again"),
                cause: .notAnAgent)
        case .unreachable:
            if address.url.scheme == "https", let plain = plainHTTP(for: address.url) {
                return httpsDiagnosis(plain: plain)
            }
            if tailnetAddress == nil, !address.isReachableOffTailnet {
                return offTailnet(deviceName: deviceName)
            }
            switch reachability {
            case .refused:
                return ConnectDiagnosis(
                    symbol: "bolt.horizontal.circle",
                    title: Localized.text("Nothing is listening on %@", address.displayHost),
                    detail: Localized.text(
                        "%@ is reachable, but no coding agent is running on it yet. Run the install command on that machine, or start the agent there if it is already installed.",
                        machine(of: address)),
                    fix: .retry,
                    actionTitle: Localized.text("Try again"),
                    cause: .refused)
            case .nameNotResolved:
                return unresolvable(
                    deviceName: deviceName,
                    host: address.url.host ?? Localized.text("that name"))
            case .listening:
                return ConnectDiagnosis(
                    symbol: "questionmark.app",
                    title: Localized.text("%@ answered, but not as an agent", address.displayHost),
                    detail: Localized.text(
                        "%@ is up and something is listening, but it did not answer as a coding agent. Run the install command on that machine again, then try once more.",
                        machine(of: address)),
                    fix: alternatePort.map { .retryOtherPort($0) } ?? .retry,
                    actionTitle: alternatePort?.port.map { Localized.text("Try port %@", "\($0)") }
                        ?? Localized.text("Try again"),
                    cause: .notAnAgent)
            case .timedOut, .none:
                if offersLocalNetworkSettings, address.isPrivateRange {
                    return ConnectDiagnosis(
                        symbol: "network.slash",
                        title: Localized.text("No answer from %@", address.displayHost),
                        detail: Localized.text(
                            "That is a local-network address. If Local Network access is off for Tailscode, every attempt fails as a timeout — check it in Settings, or use the machine's 100.x tailnet address instead."
                        ),
                        fix: .openAppSettings,
                        actionTitle: Localized.text("Open Settings"),
                        cause: .localNetwork)
                }
                if tailnetAddress == nil {
                    return noAnswerOnThisNetwork(displayHost: address.displayHost)
                }
                return noAnswer(deviceName: deviceName, displayHost: address.displayHost)
            }
        }
    }

    /// The one condition that makes every probe fail identically however right the address is. Said
    /// in one place because the agent connection and the renderer fail the same way when this
    /// machine is not on the tailnet at all, and two wordings would read as two problems.
    public static func offTailnet(deviceName: String) -> ConnectDiagnosis {
        ConnectDiagnosis(
            symbol: "wifi.exclamationmark",
            title: Localized.text("%@ isn't on your tailnet", deviceName),
            detail: Localized.text(
                "Nothing can answer until Tailscale is connected here. Open it, sign in to the same account as your other machine, then come back."
            ),
            fix: .openTailscale,
            actionTitle: Localized.text("Open Tailscale"),
            cause: .offTailnet)
    }

    private static func machine(of address: HostAddress) -> String {
        address.url.host ?? address.displayHost
    }

    static func unresolvable(deviceName: String, host: String) -> ConnectDiagnosis {
        ConnectDiagnosis(
            symbol: "questionmark.circle",
            title: Localized.text("Can't resolve that name"),
            detail: Localized.text(
                "%@ can't turn %@ into an address. MagicDNS may be off — use the machine's 100.x address instead.",
                deviceName, host),
            fix: .retry,
            actionTitle: Localized.text("Try again"),
            cause: .nameNotResolved)
    }

    static func noAnswer(deviceName: String, displayHost: String) -> ConnectDiagnosis {
        ConnectDiagnosis(
            symbol: "moon.zzz",
            title: Localized.text("No answer from %@", displayHost),
            detail: Localized.text(
                "%@ is on the tailnet but that machine never replied. It may be asleep, offline, or signed into a different tailnet.",
                deviceName),
            fix: .retry,
            actionTitle: Localized.text("Try again"),
            cause: .noAnswer)
    }

    /// A machine on this device's own network that never replied while the tailnet is off here, which is no
    /// reason to send the person to Tailscale.
    static func noAnswerOnThisNetwork(displayHost: String) -> ConnectDiagnosis {
        ConnectDiagnosis(
            symbol: "moon.zzz",
            title: Localized.text("No answer from %@", displayHost),
            detail: Localized.text(
                "That machine never replied on this network. It may be asleep, or on another network."),
            fix: .retry,
            actionTitle: Localized.text("Try again"),
            cause: .noAnswer)
    }
}

extension ConnectDiagnosis {
    /// The same service for the renderer, asked of a raw port rather than of an agent.
    ///
    /// ComfyUI is not an agent server and never answers a `health()`, so the only question that can
    /// be asked of it cheaply is whether the port is open — which is exactly the question
    /// `PortReachability` exists to answer, and exactly the three failures the server flow already
    /// explains. Two of the three sentences are therefore literally the server flow's, because they
    /// are true of any machine on a tailnet; only the refusal is the renderer's own, and it is the
    /// one that matters — a port refusing on a machine that is up means ComfyUI is not running
    /// there, or is bound to localhost where nothing else can see it.
    public static func forge(
        verdict: PortReachability.Verdict, endpoint: ForgeEndpoint, tailnet: TailscaleReading?,
        deviceName: String = Localized.text("This device")
    ) -> ConnectDiagnosis? {
        switch verdict {
        case .listening:
            return nil
        case .nameNotResolved:
            return unresolvable(deviceName: deviceName, host: endpoint.host)
        case .refused:
            return forge(comfy: .refused, endpoint: endpoint)
        case .timedOut:
            if let tailnet, !tailnet.isUp { return offTailnet(deviceName: deviceName) }
            return noAnswer(deviceName: deviceName, displayHost: endpoint.displayHost)
        }
    }

    /// The renderer's failures as the doctor tells them apart, which a bare port cannot: a port
    /// that refuses (nothing is there, or ComfyUI listens for its own machine only), a ComfyUI that
    /// is running but bound to loopback — knowable only from the machine it runs on — and an
    /// address that answers as something else.
    public static func forge(comfy: MediaVerdict.Comfy, endpoint: ForgeEndpoint) -> ConnectDiagnosis? {
        switch comfy {
        case .refused:
            return ConnectDiagnosis(
                symbol: "bolt.horizontal.circle",
                title: Localized.text("Nothing is listening on %@ on %@", "\(endpoint.port)", endpoint.host),
                detail: Localized.text(
                    "The machine answered, so the address is right. If ComfyUI is running there, start it listening on its Tailscale address so other machines can reach it."
                ),
                fix: .copyCommand(ForgeSetup.startCommand),
                actionTitle: ForgeSetup.startCommandTitle)
        case .loopbackOnly:
            return ConnectDiagnosis(
                symbol: "bolt.horizontal.circle",
                title: Localized.text(
                    "ComfyUI is running on %@ but only accepts connections from that machine", endpoint.host),
                detail: Localized.text(
                    "It is listening for that machine only, so nothing else on the tailnet can reach it. Start it again listening on its Tailscale address."
                ),
                fix: .copyCommand(ForgeSetup.startCommand),
                actionTitle: ForgeSetup.startCommandTitle)
        case .notComfy:
            return ConnectDiagnosis(
                symbol: "questionmark.app",
                title: Localized.text("That is not ComfyUI"),
                detail: Localized.text(
                    "Something answers on %@, but it does not speak ComfyUI. ComfyUI listens on %@ unless it was told otherwise.",
                    endpoint.displayHost, "\(ForgeEndpoint.defaultPort)"),
                fix: .retry, actionTitle: Localized.text("Try again"))
        case .answering, .starting, .timedOut, .unresolved:
            return nil
        }
    }

    private static func httpsDiagnosis(plain: URL) -> ConnectDiagnosis {
        ConnectDiagnosis(
            symbol: "lock.slash",
            title: Localized.text("https can't work here"),
            detail: Localized.text(
                "A tailnet address can't present a certificate for itself, so TLS fails before the agent is reached. Tailscale already encrypts the link."
            ),
            fix: .usePlainHTTP(plain),
            actionTitle: Localized.text("Use http instead"),
            cause: .https)
    }

    private static func plainHTTP(for url: URL) -> URL? {
        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            return nil
        }
        components.scheme = "http"
        return components.url
    }
}
