import CodingAgentKit
import Foundation

/// Which client is asking, because a few facts differ by desk and none of them is a reason for the
/// words to: a phone can scan a code and hand a message to the share sheet, a desktop can read
/// its own tailnet and watch for a machine to appear.
public enum FirstRunPlatform: String, Sendable, CaseIterable {
    case iPhone, iPad, mac, linux

    public var scansCodes: Bool { self == .iPhone || self == .iPad }
    public var sharesToComputer: Bool { self == .iPhone || self == .iPad }
    public var readsTailscale: Bool { self == .mac || self == .linux }
    public var watchesTailnet: Bool { self == .mac || self == .linux }
    public var isPhone: Bool { scansCodes }

    public var thisDevice: String {
        switch self {
        case .iPhone: return Localized.text("This iPhone")
        case .iPad: return Localized.text("This iPad")
        case .mac: return Localized.text("This Mac")
        case .linux: return Localized.text("This computer")
        }
    }
}

/// Everything first run knows, in one value the plan is drawn from. The engine changes it, the
/// plan reads it, and nothing else holds a fact about where the person is in the checklist.
public struct FirstRunState: Sendable, Equatable {
    public enum Mode: Sendable, Equatable {
        case firstRun
        case addition
    }

    public enum Way: Sendable, Equatable {
        case choosing
        case paste
        case install
        case link
    }

    public struct Found: Sendable, Equatable {
        public let agent: AgentType
        public let version: String?
        public let url: URL
        public let label: String

        public init(agent: AgentType, version: String?, url: URL, label: String) {
            self.agent = agent
            self.version = version
            self.url = url
            self.label = label
        }
    }

    public enum Machine: Sendable, Equatable {
        case idle
        case looking(label: String)
        case found(Found)
        case holdsKey(label: String, agent: AgentType, url: URL)
        case failed(ConnectDiagnosis)
    }

    public enum Connection: Sendable, Equatable {
        case notYet
        case saving
        case saved(name: String)
        case failed(ConnectDiagnosis)
    }

    public enum Claude: Sendable, Equatable {
        case notAsked
        case checking
        case signedIn(account: String?)
        case signedOut
        case cannotSay
        /// The machine's server said Claude Code is not on it: it works through the other
        /// agents it runs, and nobody is asked to sign in to Claude there.
        case absent
    }

    /// An agent the machine's server runs beside Claude Code, or one it found on the machine
    /// and is adding now.
    public struct Hosted: Sendable, Equatable {
        public var agent: MachineAgent
        public var isBeingAdded: Bool

        public init(agent: MachineAgent, isBeingAdded: Bool = false) {
            self.agent = agent
            self.isBeingAdded = isBeingAdded
        }
    }

    public enum Outcome: Sendable, Equatable {
        case openExisting(profileID: String)
        /// The link was the bridge of a machine this device reached through an agent's own
        /// server, and that saved server is the bridge now.
        case moved(profileID: String)

        public var profileID: String {
            switch self {
            case .openExisting(let id), .moved(let id): return id
            }
        }
    }

    public var mode: Mode = .firstRun
    public var platform: FirstRunPlatform
    public var offersTailnetScan = true
    /// False once the demo's servers are what the app already holds: offering it again would be a
    /// press that does nothing.
    public var offersDemo = true
    public var tailscale: TailscaleReading?
    public var agent: AgentType = .claudeCode
    public var way: Way = .choosing
    /// The person said their machine is already set up, so the ways in lead instead of the
    /// command that sets one up.
    public var alreadySetUp = false
    public var link: ConnectLinkPlan?
    public var typed = ""
    public var password = ""
    public var passwordShown = false
    public var passwordNote: String?
    public var machine: Machine = .idle
    public var connection: Connection = .notYet
    public var claude: Claude = .notAsked
    public var hosted: [Hosted] = []
    public var clipboard: PairingLink?
    public var notice: ConnectLinkReading.Message?
    public var offTailnetConfirmed = false
    /// Whether this device was off the tailnet at some point of the walk, which a walk that ends on it shows as
    /// Tailscale joined along the way.
    public var tailnetWasMissing = false
    /// Whether the machine's failure came from an attempt the person meant: a press, a link, Tailscale coming up. A
    /// probe made while they paused typing finds half an address and is no pairing that failed.
    public var machineFailureIsSettled = true
    public var finished = false
    public var outcome: Outcome?

    public init(platform: FirstRunPlatform, mode: Mode = .firstRun) {
        self.platform = platform
        self.mode = mode
        way = home
    }

    /// Where the machine row rests, and where Back leads. A stranger has no machine, so theirs
    /// rests on the one command that sets one up; a person adding another machine, or one who
    /// said theirs is set up, rests on the ways in.
    public var home: Way {
        mode == .firstRun && !alreadySetUp ? .install : .choosing
    }

    /// Whether the machine's server runs an agent a chat can start on besides Claude Code.
    public var hostsAnAgent: Bool { hosted.contains { $0.agent.added } }

    public var isAddingAgents: Bool { hosted.contains(where: \.isBeingAdded) }

    public var hasLiveConnection: Bool {
        switch connection {
        case .saving, .saved: return true
        case .notYet, .failed: return false
        }
    }
}

extension TailscaleReading {
    /// The address a diagnosis is told this device has on the tailnet: its own when up, nothing
    /// when it is known not to be on one, and "unknown" while the answer is not in or cannot be had
    /// (a sandbox), which keeps a diagnosis from blaming the tailnet for what it cannot see.
    public static func diagnosisAddress(_ reading: TailscaleReading?) -> String? {
        switch reading {
        case .up(let address): return address
        case .none, .some(.sandboxed): return "unknown"
        case .some: return nil
        }
    }

    /// Whether nothing can answer until this is fixed. A sandbox that cannot see the host's
    /// Tailscale is not that: it may well be connected, so the probe is allowed to find out.
    public var blocksReaching: Bool {
        switch self {
        case .up, .sandboxed: return false
        case .loggedOut, .daemonDown, .notInstalled: return true
        }
    }
}
