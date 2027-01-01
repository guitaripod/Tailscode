import CodingAgentKit
import Foundation

/// The words of first run. Every sentence a stranger reads between launching the app and their
/// first conversation is here, so a phone, a Mac and a Linux desktop cannot drift into three
/// slightly different explanations of the same machine.
enum FirstRunReading {
    static var intro: String {
        Localized.text(
            "Tailscode drives the coding agent on your computer. Each step below is checked for you.")
    }

    static func headline(_ stage: FirstRunPlan.Stage) -> String {
        switch stage {
        case .connecting: return Localized.text("Connect your computer")
        case .found: return Localized.text("Found your computer")
        case .unfinished: return Localized.text("Almost there")
        case .connected: return Localized.text("You're connected")
        }
    }

    static func guidedIntro(_ stage: FirstRunPlan.Stage) -> String {
        switch stage {
        case .connecting:
            return Localized.text("Your agents run there, and you talk to them from here. You set it up once.")
        case .found: return Localized.text("One press, and your agents are here.")
        case .unfinished: return Localized.text("Your computer is connected. One thing is left.")
        case .connected: return Localized.text("Your agents are here.")
        }
    }

    static var demo: FirstRunPlan.Demo {
        FirstRunPlan.Demo(
            title: Localized.text("Try the demo"),
            detail: Localized.text("Two sample servers. Nothing real."))
    }

    static var checking: String { Localized.text("Checking…") }
    static var notConnected: String { Localized.text("Not connected") }
    static var openTailscale: String { Localized.text("Open Tailscale") }
    static var getTailscaleAction: String { Localized.text("Get Tailscale") }
    static var ahead: String { Localized.text("Start on the computer now") }
    static var ready: String { Localized.text("Ready") }
    static var connect: String { Localized.text("Connect") }
    static var connecting: String { Localized.text("Connecting…") }
    static var later: String { Localized.text("Later") }
    static var back: String { Localized.text("Back") }
    static var notThisOne: String { Localized.text("Not this one") }
    static var waiting: String { Localized.text("Waiting") }
    static var machineTitle: String { Localized.text("Your machine") }
    static var computerTitle: String { Localized.text("Your computer") }
    static var connectedTitle: String { Localized.text("Connected") }
    static var agentsTitle: String { Localized.text("Your agents") }
    static var connectedPill: String { Localized.text("Connected") }
    static var signedOutPill: String { Localized.text("Signed out") }
    static var signInAction: String { Localized.text("Sign in to Claude") }
    static var wantsItsPassword: String { Localized.text("Wants its password") }
    static var saving: String { Localized.text("Connecting…") }

    static var getTailscale: String {
        Localized.text(
            "A free app that links your own devices, so Tailscode reaches your computer from anywhere. Get it, sign in and come back."
        )
    }

    static var turnTailscaleOn: String {
        Localized.text("It is how Tailscode reaches your computer from anywhere. Open it, connect, and come back.")
    }

    static var whatAMachineIs: String {
        Localized.text("A machine is the computer that runs your coding agent, on your Tailscale network.")
    }

    static func tailscaleTitle(_ platform: FirstRunPlatform) -> String {
        switch platform {
        case .iPhone: return Localized.text("Tailscale on this iPhone")
        case .iPad: return Localized.text("Tailscale on this iPad")
        case .mac: return Localized.text("Tailscale on this Mac")
        case .linux: return Localized.text("Tailscale on this computer")
        }
    }

    static func onTailnet(_ platform: FirstRunPlatform) -> String {
        switch platform {
        case .iPhone:
            return Localized.text(
                "This iPhone is on your tailnet. The computer that runs the agent has to be signed into the same account."
            )
        case .iPad:
            return Localized.text(
                "This iPad is on your tailnet. The computer that runs the agent has to be signed into the same account."
            )
        case .mac:
            return Localized.text(
                "This Mac is on your tailnet. The machine that runs the agent has to be signed into the same account."
            )
        case .linux:
            return Localized.text(
                "This computer is on your tailnet. The machine that runs the agent has to be signed into the same account."
            )
        }
    }

    /// Which ways in a list holds. A person who knows their way sees every one; while an install
    /// is awaited the list is what its code and link are taken with, without the scan a phone
    /// already holds as its one press and without the tailnet a desktop is already watching.
    enum WayList: Equatable {
        case everyWay
        case installing(scanIsPrimary: Bool)
    }

    static func ways(_ state: FirstRunState, for list: WayList) -> [FirstRunPlan.Way] {
        var ways: [FirstRunPlan.Way] = []
        if state.platform.scansCodes, list != .installing(scanIsPrimary: true) {
            ways.append(
                FirstRunPlan.Way(
                    kind: .scan, title: scanPrompt,
                    detail: Localized.text("It prints a code and a link when the install finishes.")))
        }
        ways.append(
            FirstRunPlan.Way(
                kind: .link, title: Localized.text("Open or paste a link"),
                detail: state.platform.isPhone
                    ? Localized.text("Open the link on this device, or paste it here.")
                    : Localized.text("Paste the link your machine printed.")))
        if list == .everyWay {
            ways.append(
                FirstRunPlan.Way(
                    kind: .install, title: Localized.text("It isn't set up yet"),
                    detail: Localized.text("One command installs it. You run it on the computer.")))
        }
        if state.offersTailnetScan, offersTailnet(list, on: state.platform) {
            ways.append(
                FirstRunPlan.Way(
                    kind: .tailnet, title: Localized.text("Find it on my tailnet"),
                    detail: Localized.text("For a machine that already runs an agent.")))
        }
        return ways
    }

    private static func offersTailnet(_ list: WayList, on platform: FirstRunPlatform) -> Bool {
        switch list {
        case .everyWay: return true
        case .installing: return !platform.watchesTailnet
        }
    }

    static var listening: FirstRunPlan.Listening {
        FirstRunPlan.Listening(
            title: Localized.text("Listening for your computer"),
            detail: Localized.text(
                "It shows up here by itself when it is ready. Keep this page open, and use the same Tailscale account on both."
            ))
    }

    static var listensOnceConnected: String {
        Localized.text("Once Tailscale is connected above, your computer shows up here by itself.")
    }

    /// For somebody whose computer runs the server already: what makes it call.
    static var listeningForKnown: FirstRunPlan.Listening {
        FirstRunPlan.Listening(
            title: Localized.text("Listening for your computer"),
            detail: Localized.text("Run %@ on it and it shows up here by itself.", "tailscode-server pair"))
    }

    static func arrival(
        _ plan: ConnectLinkPlan, called: Bool, on platform: FirstRunPlatform
    ) -> FirstRunPlan.Arrival {
        guard called else { return FirstRunPlan.Arrival(name: plan.displayName, detail: plan.link.host) }
        return FirstRunPlan.Arrival(
            name: plan.displayName,
            detail: platform == .iPad
                ? Localized.text("It found this iPad by itself.") : Localized.text("It found this iPhone by itself."))
    }

    /// The ways in beside the wait: the code, for a phone that is not being called, and the rest behind one press.
    static func shortcuts(_ state: FirstRunState) -> [FirstRunPlan.Way] {
        [
            FirstRunPlan.Way(kind: .scan, title: Localized.text("Scan its code"), detail: scanPrompt),
            state.mode == .firstRun
                ? FirstRunPlan.Way(
                    kind: .known, title: Localized.text("It's already set up"),
                    detail: Localized.text("For a machine that already runs an agent."))
                : FirstRunPlan.Way(
                    kind: .link, title: Localized.text("Open or paste a link"),
                    detail: Localized.text("Open the link on this device, or paste it here.")),
        ]
    }

    static func reminder(_ date: Date?) -> FirstRunPlan.Reminder {
        guard let date else {
            return FirstRunPlan.Reminder(
                title: Localized.text("Not at your computer? Remind me"), cancelTitle: nil)
        }
        return FirstRunPlan.Reminder(
            title: Localized.text("Reminder: %@", SetupReminder.spoken(date)),
            cancelTitle: Localized.text("Remove the reminder"))
    }

    static var scanPrompt: String { Localized.text("Scan the code your computer printed") }
    static var scanTheCode: String { Localized.text("Scan the code") }

    /// The agents the one server runs, in the order every sentence about it names them.
    static var agentMarks: [FirstRunPlan.AgentMark] {
        [AgentType.claudeCode, .openCode, .omp].map {
            FirstRunPlan.AgentMark(agent: $0, name: ServerLabel.agent($0))
        }
    }

    static var tailnetScanUnavailable: String {
        Localized.text(
            "This copy of Tailscode can't look at your tailnet for machines. Paste the link your machine printed, or its address."
        )
    }

    static func clipboardOffer(_ link: PairingLink) -> FirstRunPlan.Offer {
        let place = "\(link.bracketedHost):\(link.port)"
        return FirstRunPlan.Offer(
            title: Localized.text("Use the link you copied"),
            detail: link.name.map { "\($0) · \(place)" } ?? place)
    }

    static func connectedToast(_ name: String) -> String {
        Localized.text("Connected to %@. Start a chat on it.", name)
    }

    static func paste(_ state: FirstRunState) -> FirstRunPlan.Paste {
        FirstRunPlan.Paste(
            text: state.typed,
            placeholder: Localized.text("Paste a link or an address"),
            reading: addressHint(state),
            offer: state.clipboard.map { Localized.text("Add %@ from your clipboard", ConnectLinkReading.displayName($0)) },
            message: state.notice)
    }

    static func addressHint(_ state: FirstRunState) -> String? {
        let text = state.typed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        switch HostAddress.read(text, defaultPort: HostAddress.port(for: state.agent)) {
        case .empty: return nil
        case .address(let address): return "→ \(address.url.absoluteString)"
        case .bindAll:
            return Localized.text("0.0.0.0 is what the server binds to. Use that machine's own address.")
        case .unsupportedScheme(let scheme):
            return Localized.text("%@:// isn't supported — use http.", scheme)
        case .invalid:
            return Localized.text("An address like 100.101.102.103 or studio:4098.")
        }
    }

    /// The one command, whichever agent the person runs: it installs the server that runs all
    /// three, so nobody is asked which.
    static func commandCard(_ state: FirstRunState) -> FirstRunPlan.CommandCard {
        if state.platform.isPhone { return carriedCard(state) }
        return FirstRunPlan.CommandCard(
            title: Localized.text("Run this on your machine"),
            detail: Localized.text(
                "Paste it in a terminal on the computer your agents run on, which can be this one. It installs one small server that runs every agent there, and prints a code and a link."
            ),
            place: nil,
            command: BridgeInstall.installCommand,
            agents: agentMarks,
            note: Localized.text(
                "Downloads a prebuilt program in seconds. It runs the agents already on that computer and installs none."
            ),
            copyTitle: Localized.text("Copy"),
            sendTitle: nil,
            sharedMessage: SetupHandoff.message)
    }

    /// The same command on a phone, whose computer is somewhere else: an address to open there comes first, because a
    /// person can read it off this screen, and the line itself is there for whoever would rather paste it.
    private static func carriedCard(_ state: FirstRunState) -> FirstRunPlan.CommandCard {
        FirstRunPlan.CommandCard(
            title: Localized.text("On the computer your agents run on, open this page:"),
            detail: Localized.text("It has one line to copy, and that line sets everything up."),
            place: FirstRunPlan.Place(
                address: SetupHandoff.pageAddress, url: SetupHandoff.pageURL,
                otherwise: Localized.text("Or paste the line yourself")),
            command: BridgeInstall.installCommand,
            agents: [],
            note: nil,
            copyTitle: Localized.text("Copy"),
            sendTitle: state.sendsFirst ? nil : SetupHandoff.action,
            sharedMessage: SetupHandoff.message)
    }

    /// What the person waits for, by what this copy can do about it: a desktop that watches its
    /// tailnet sees the machine arrive, a phone scans the code, and a copy that can do neither
    /// takes the link.
    static func waitingForMachine(_ state: FirstRunState) -> String {
        if state.platform.watchesTailnet, state.offersTailnetScan {
            return Localized.text(
                "Waiting for your machine. It shows up here when the install finishes, or paste the link it prints."
            )
        }
        if state.platform.scansCodes {
            return Localized.text(
                "Waiting for your machine. When the install finishes, scan the code it prints or open its link."
            )
        }
        return Localized.text("Waiting for your machine. When the install finishes, paste the link it prints.")
    }

    /// What answered at the machine's address, named as the server it is. A bridge answers for
    /// whichever agents the machine has, and the version beside it is the bridge's own.
    static func answering(_ found: FirstRunState.Found) -> String {
        let name = ServerLabel.server(found.agent)
        guard let version = found.version, !version.isEmpty else { return name }
        return "\(name) \(version)"
    }

    static func holdsKey(_ label: String) -> String {
        Localized.text(
            "%@ answered and wants a password. The link brought it, and it is used when you press Connect.",
            label)
    }

    static func linkCard(_ plan: ConnectLinkPlan, confirmed: Bool) -> FirstRunPlan.LinkCard {
        FirstRunPlan.LinkCard(
            headline: ConnectLinkReading.headline(plan.link),
            lines: plan.lines,
            connectAnywayTitle: plan.isOnTailnet || confirmed ? nil : ConnectLinkReading.connectAnyway)
    }

    static func looking(_ label: String) -> String { Localized.text("Looking for %@…", label) }

    static func savedNothing(_ label: String) -> String {
        Localized.text("Saved nothing yet. Press Connect to add %@.", label)
    }

    static func connectTo(_ label: String) -> String { Localized.text("Connect to %@", label) }
    static func addTitle(_ label: String) -> String { Localized.text("Add %@", label) }

    static func readingMachine(_ name: String) -> String {
        Localized.text("Connected to %@. Reading which agents it runs…", name)
    }

    static var checkAgain: String { Localized.text("Check again") }
    static var noAgentPill: String { Localized.text("No agent yet") }

    static func noAgent(_ name: String) -> String {
        Localized.text(
            "%@ is connected and has no coding agent yet. Install Claude Code, Codex, opencode or Oh My Pi on it, then check again.",
            name)
    }

    static func addingAgents(_ hosted: [FirstRunState.Hosted], to name: String) -> String {
        let names = hosted.filter(\.isBeingAdded).map(\.agent.name).formatted(.list(type: .and))
        return Localized.text("Connected to %@. Adding %@…", name, names)
    }

    /// The machine's other agents as its own Agents section words them, and one being added
    /// in the words of the work under way.
    static func hostedRows(_ hosted: [FirstRunState.Hosted], machine: String) -> [AgentRowReading] {
        hosted.map { entry in
            let row = MachineAgentReading.row(entry.agent, machine: machine)
            guard entry.isBeingAdded else { return row }
            return AgentRowReading(
                id: row.id, title: row.title, subtitle: Localized.text("Adding…"), tone: .working,
                press: nil, pressTitle: nil, initial: row.initial, isBuiltIn: false)
        }
    }

    static func signInCard(_ name: String) -> FirstRunPlan.SignInCard {
        FirstRunPlan.SignInCard(
            title: Localized.text("Claude is signed out on %@", name),
            detail: Localized.text(
                "%@ is connected, but Claude is signed out there. Sign in once and it can start working.",
                name),
            action: signInAction)
    }

    static func signedInDetail(_ name: String, account: String?) -> String {
        guard let account, !account.isEmpty else {
            return Localized.text("Connected to %@. Claude is signed in.", name)
        }
        return Localized.text("Connected to %@, signed in to Claude as %@.", name, account)
    }

    static func connectedDetail(_ name: String) -> String { Localized.text("Connected to %@.", name) }

    static func profileName(for url: URL) -> String {
        guard let host = url.host, !host.isEmpty else { return Localized.text("Server") }
        let label = host.split(separator: ".").first.map(String.init) ?? host
        if Int(label) != nil { return host }
        return label
    }
}
