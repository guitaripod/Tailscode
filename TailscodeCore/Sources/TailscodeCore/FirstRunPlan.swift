import CodingAgentKit
import Foundation

/// The first run of all three clients as data: the ordered rows, the words in them and the one
/// press that moves on. A client draws what is here and wires each intent to its own door, and
/// invents no sentence, which is how a phone, a Mac and a Linux desktop say the same thing about
/// the same machine in the same order.
public struct FirstRunPlan: Sendable, Equatable {
    public struct Row: Sendable, Equatable, Identifiable {
        public enum ID: String, Sendable, CaseIterable {
            case tailscale, machine, connected
        }

        public enum Glyph: Sendable, Equatable {
            case waiting, current, working, proven, attention
        }

        public let id: ID
        public let number: Int
        public let title: String
        public let glyph: Glyph
        public let pill: String?
        public let detail: String?
        public let blocks: [Block]
    }

    public enum Block: Sendable, Equatable {
        case note(String)
        case ways([Way])
        case paste(Paste)
        /// The agents the connected machine's server runs beside Claude Code, each with where
        /// it stands. Read, never pressed: an agent that wants a key or a sign-in is set up
        /// from the machine's own Agents section.
        case agents([AgentRowReading])
        case command(CommandCard)
        case waiting(String)
        /// A phone is up for computers to call (`PairingCall`), so the one being installed shows up by itself.
        case listening(Listening)
        /// The computer that called, or whose code was read, before it is connected.
        case arrival(Arrival)
        /// The ways in for somebody who will not wait, as quiet presses under what they are waiting for.
        case shortcuts([Way])
        /// Asks to be told later, for somebody who is not at the computer now.
        case reminder(Reminder)
        /// Opens the step after the one in the way.
        case ahead(String)
        case diagnosis(ConnectDiagnosis)
        case link(LinkCard)
        case password(PasswordField)
        case signIn(SignInCard)
        case remedy(TailscaleReading)
    }

    public struct Way: Sendable, Equatable, Identifiable {
        public enum Kind: String, Sendable, Equatable {
            case scan, link, install, tailnet
            /// Every way in, for a machine that is set up already.
            case known
        }

        public let kind: Kind
        public let title: String
        public let detail: String
        public var id: String { kind.rawValue }
    }

    public struct Paste: Sendable, Equatable {
        public let text: String
        public let placeholder: String
        public let reading: String?
        public let offer: String?
        public let message: ConnectLinkReading.Message?
    }

    /// An agent named beside its own mark, which each client draws in the agent's colour.
    public struct AgentMark: Sendable, Equatable, Identifiable {
        public let agent: AgentType
        public let name: String
        public var id: AgentType { agent }
    }

    public struct Listening: Sendable, Equatable {
        public let title: String
        public let detail: String
    }

    public struct Arrival: Sendable, Equatable {
        public let name: String
        public let detail: String
    }

    public struct Reminder: Sendable, Equatable {
        public let title: String
        /// What takes a set reminder back, nil while none is set and a press offers the times.
        public let cancelTitle: String?
    }

    /// The page that sets a computer up, under an address short enough to read off a phone and type.
    public struct Place: Sendable, Equatable {
        public let address: String
        public let url: String
        /// What opens the command itself, for whoever would rather carry the line than the address.
        public let otherwise: String
    }

    public struct CommandCard: Sendable, Equatable {
        public let title: String
        public let detail: String
        /// Where the same command waits with a Copy button, for a phone whose command is run elsewhere.
        public let place: Place?
        public let command: String
        /// The agents the one command serves, drawn as a row of marks under it.
        public let agents: [AgentMark]
        public let note: String?
        public let copyTitle: String
        public let sendTitle: String?
        public let sharedMessage: String
    }

    public struct LinkCard: Sendable, Equatable {
        public let headline: String
        public let lines: [String]
        public let connectAnywayTitle: String?
    }

    public struct PasswordField: Sendable, Equatable {
        public let text: String
        public let note: String?
    }

    public struct SignInCard: Sendable, Equatable {
        public let title: String
        public let detail: String
        public let action: String
    }

    public struct Primary: Sendable, Equatable {
        public enum Intent: Sendable, Equatable {
            case connect, openTailscale, signIn, scan
            /// Hands the setup page to the computer: AirDrop opens it there, and a message carries it.
            case send
            /// Ask the computer that did not answer again (`FirstRunFlow.retry`).
            case retry
            /// Ask the saved machine again which agents it has (`FirstRunFlow.recheck`).
            case recheck
        }

        public let title: String
        public let intent: Intent
        public let isEnabled: Bool
        public let isLoading: Bool
    }

    public struct Demo: Sendable, Equatable {
        public let title: String
        public let detail: String
    }

    /// A link found on the pasteboard, offered and never used: the title and the machine it names,
    /// without the key, which stays in the pairing link until the person presses Connect.
    public struct Offer: Sendable, Equatable {
        public let title: String
        public let detail: String
    }

    public let mode: FirstRunState.Mode
    /// What the page is for, where the page carries its own headline.
    public let headline: String?
    public let intro: String
    public let rows: [Row]
    public let primary: Primary?
    public let later: String?
    public let dismiss: String
    public let back: String?
    public let demo: Demo?
    public let offer: Offer?
    public let isFinished: Bool
    public let outcome: FirstRunState.Outcome?
    public let milestones: Set<FirstRunMilestone>
    /// Why the walk is failing now, when it is.
    public let failure: ConnectDiagnosis.Cause?

    public func row(_ id: Row.ID) -> Row? { rows.first { $0.id == id } }

    /// Whether the page is waiting for a computer to call this device.
    public var isListening: Bool {
        rows.contains { $0.blocks.contains { if case .listening = $0 { true } else { false } } }
    }

    /// The agents one machine's server runs, for a welcome that names them before any setup.
    public static var agentMarks: [AgentMark] { FirstRunReading.agentMarks }

    /// The word that turns down a question asked along the way.
    public static var notNow: String { ConnectLinkReading.notNow }

    public static var openTailscale: String { FirstRunReading.openTailscale }

    /// What a scanner says it is looking for.
    public static var scanPrompt: String { FirstRunReading.scanPrompt }
}

extension FirstRunPlan {
    public static func make(_ state: FirstRunState) -> FirstRunPlan {
        var rows: [Row] = []
        if state.mode == .firstRun { rows.append(tailscaleRow(state)) }
        rows.append(machineRow(state, number: rows.count + 1))
        if !state.isGuided || state.connection != .notYet {
            rows.append(connectedRow(state, number: rows.count + 1))
        }
        return FirstRunPlan(
            mode: state.mode,
            headline: state.isGuided ? FirstRunReading.headline(stage(state)) : nil,
            intro: state.isGuided ? FirstRunReading.guidedIntro(stage(state)) : FirstRunReading.intro,
            rows: rows,
            primary: primary(state),
            later: later(state),
            dismiss: later(state) ?? (state.mode == .addition ? ConnectLinkReading.notNow : FirstRunReading.later),
            back: back(state),
            demo: state.mode == .firstRun && state.offersDemo && !state.hasLiveConnection
                ? FirstRunReading.demo : nil,
            offer: offer(state),
            isFinished: state.finished,
            outcome: state.outcome,
            milestones: FirstRunMilestone.reached(by: state),
            failure: FirstRunMilestone.failure(of: state))
    }

    /// How far a stranger's walk on a phone has come, which is what the page says over its steps.
    enum Stage: Sendable, Equatable {
        case connecting, found, unfinished, connected
    }

    private static func stage(_ state: FirstRunState) -> Stage {
        switch state.connection {
        case .notYet:
            switch state.machine {
            case .found, .holdsKey: return .found
            case .idle, .looking, .failed: return .connecting
            }
        case .saving: return .found
        case .failed: return .connecting
        case .saved:
            switch state.claude {
            case .signedOut: return .unfinished
            case .absent: return state.hostsAnAgent || state.isAddingAgents ? .connected : .unfinished
            case .checking, .notAsked, .signedIn, .cannotSay: return .connected
            }
        }
    }

    /// What takes a person back to where they were. Under a computer that came by itself it turns that computer down.
    private static func back(_ state: FirstRunState) -> String? {
        guard state.way != state.home, !state.hasLiveConnection else { return nil }
        return arrived(state) == nil ? FirstRunReading.back : FirstRunReading.notThisOne
    }

    /// The link a phone draws as a computer rather than as an address: one on the tailnet, with no key to warn about.
    private static func arrived(_ state: FirstRunState) -> ConnectLinkPlan? {
        guard state.way == .link, state.platform.isPhone, let link = state.link, link.isOnTailnet, !link.carriesKey
        else { return nil }
        return link
    }

    private static func offer(_ state: FirstRunState) -> Offer? {
        guard let link = state.clipboard, !state.hasLiveConnection, state.way != .link else {
            return nil
        }
        return FirstRunReading.clipboardOffer(link)
    }

    private static func tailscaleRow(_ state: FirstRunState) -> Row {
        let reading = state.tailscale
        let glyph: Row.Glyph
        var pill: String?
        var detail: String?
        var blocks: [Block] = []
        switch reading {
        case .none:
            glyph = .working
            pill = FirstRunReading.checking
        case .up(let address):
            glyph = .proven
            pill = state.platform.isPhone ? FirstRunReading.connectedPill : address
            detail = state.platform.isPhone ? nil : FirstRunReading.onTailnet(state.platform)
        case .some(let reading):
            glyph = reading.blocksReaching ? .attention : .current
            if state.platform.isPhone {
                pill = reading == .notInstalled ? nil : FirstRunReading.notConnected
                detail = reading == .notInstalled
                    ? FirstRunReading.getTailscale : FirstRunReading.turnTailscaleOn
            } else {
                pill = reading.title
                detail = reading.detail
            }
            blocks = [.remedy(reading)]
        }
        return Row(
            id: .tailscale, number: 1, title: FirstRunReading.tailscaleTitle(state.platform),
            glyph: glyph, pill: pill, detail: detail, blocks: blocks)
    }

    private static func machineRow(_ state: FirstRunState, number: Int) -> Row {
        let title = state.platform.isPhone ? FirstRunReading.computerTitle : FirstRunReading.machineTitle
        if state.waitsForTailscale {
            return Row(
                id: .machine, number: number, title: title, glyph: .waiting, pill: nil, detail: nil,
                blocks: [.ahead(FirstRunReading.ahead)])
        }
        var pill: String?
        var glyph = Row.Glyph.current
        var detail: String? =
            state.way == state.home && !state.isGuided ? FirstRunReading.whatAMachineIs : nil
        switch state.machine {
        case .found(let found):
            glyph = .proven
            pill = state.isGuided ? FirstRunReading.ready : FirstRunReading.answering(found)
        case .holdsKey:
            glyph = .proven
            pill = FirstRunReading.wantsItsPassword
        case .looking:
            glyph = .working
        case .failed:
            glyph = .attention
        case .idle:
            if state.way == .install, !state.listens { pill = FirstRunReading.waiting }
        }
        if state.hasLiveConnection || isSaved(state) { glyph = .proven }
        if case .holdsKey(let label, _, _) = state.machine {
            detail = FirstRunReading.holdsKey(label)
        }
        return Row(
            id: .machine, number: number, title: title, glyph: glyph,
            pill: pill, detail: detail, blocks: machineBlocks(state))
    }

    private static func isSaved(_ state: FirstRunState) -> Bool {
        if case .saved = state.connection { return true }
        return false
    }

    private static func machineBlocks(_ state: FirstRunState) -> [Block] {
        if state.hasLiveConnection { return [] }
        var blocks: [Block] = []
        switch state.way {
        case .choosing:
            blocks.append(.ways(FirstRunReading.ways(state, for: .everyWay)))
            if state.listens { blocks.append(.listening(FirstRunReading.listeningForKnown)) }
            if state.platform.watchesTailnet, !state.offersTailnetScan {
                blocks.append(.note(FirstRunReading.tailnetScanUnavailable))
            }
        case .paste:
            blocks.append(.paste(FirstRunReading.paste(state)))
        case .install:
            blocks.append(.command(FirstRunReading.commandCard(state)))
            if state.listens {
                blocks.append(
                    state.isOffTailnet
                        ? .note(FirstRunReading.listensOnceConnected) : .listening(FirstRunReading.listening))
                blocks.append(.shortcuts(FirstRunReading.shortcuts(state)))
                if state.mode == .firstRun { blocks.append(.reminder(FirstRunReading.reminder(state.reminder))) }
                break
            }
            blocks.append(.waiting(FirstRunReading.waitingForMachine(state)))
            let scanIsPrimary = primary(state)?.intent == .scan
            blocks.append(.ways(FirstRunReading.ways(state, for: .installing(scanIsPrimary: scanIsPrimary))))
            if state.platform.watchesTailnet, !state.offersTailnetScan {
                blocks.append(.note(FirstRunReading.tailnetScanUnavailable))
            }
        case .link:
            if let link = arrived(state) {
                blocks.append(
                    .arrival(FirstRunReading.arrival(link, called: state.wasCalled, on: state.platform)))
            } else if let link = state.link {
                blocks.append(.link(FirstRunReading.linkCard(link, confirmed: state.offTailnetConfirmed)))
            }
        }
        blocks.append(contentsOf: statusBlocks(state))
        if state.passwordShown {
            blocks.append(.password(FirstRunPlan.PasswordField(text: state.password, note: state.passwordNote)))
        }
        return blocks
    }

    private static func statusBlocks(_ state: FirstRunState) -> [Block] {
        switch state.machine {
        case .looking(let label): return [.waiting(FirstRunReading.looking(label))]
        case .failed(let diagnosis):
            return [.diagnosis(fixIntent(state) == nil ? diagnosis : diagnosis.withoutAction)]
        case .idle, .found, .holdsKey: return []
        }
    }

    /// What is wrong, when the page's one press is what puts it right, so the button is not a dead "Connect" under a
    /// card that holds the live one.
    private static func fixIntent(_ state: FirstRunState) -> Primary.Intent? {
        guard case .failed(let diagnosis) = state.machine, state.way == .link || state.way == .paste,
            hasSomethingToConnect(state)
        else { return nil }
        switch diagnosis.fix {
        case .retry: return .retry
        case .openTailscale: return .openTailscale
        case .none, .openAppSettings, .retryOtherPort, .usePlainHTTP, .revealPassword, .seePro, .copyCommand:
            return nil
        }
    }

    private static func connectedRow(_ state: FirstRunState, number: Int) -> Row {
        let title = state.isGuided ? FirstRunReading.agentsTitle : FirstRunReading.connectedTitle
        switch state.connection {
        case .saving:
            return Row(
                id: .connected, number: number, title: title, glyph: .working, pill: nil,
                detail: FirstRunReading.saving, blocks: [])
        case .failed(let diagnosis):
            return Row(
                id: .connected, number: number, title: title, glyph: .attention, pill: nil,
                detail: nil, blocks: [.diagnosis(diagnosis)])
        case .saved(let name):
            return savedRow(state, name: name, title: title, number: number)
        case .notYet:
            return notYetRow(state, title: title, number: number)
        }
    }

    private static func notYetRow(_ state: FirstRunState, title: String, number: Int) -> Row {
        switch state.machine {
        case .found(let found):
            return Row(
                id: .connected, number: number, title: title, glyph: .current, pill: nil,
                detail: FirstRunReading.savedNothing(found.label), blocks: [])
        case .holdsKey(let label, _, _):
            return Row(
                id: .connected, number: number, title: title, glyph: .current, pill: nil,
                detail: FirstRunReading.savedNothing(label), blocks: [])
        case .idle, .looking, .failed:
            return Row(
                id: .connected, number: number, title: title, glyph: .waiting, pill: nil,
                detail: nil, blocks: [])
        }
    }

    private static func savedRow(
        _ state: FirstRunState, name: String, title: String, number: Int
    ) -> Row {
        let agents = FirstRunReading.hostedRows(state.hosted, machine: name)
        let hosted: [Block] = agents.isEmpty ? [] : [.agents(agents)]
        switch state.claude {
        case .checking, .notAsked:
            return Row(
                id: .connected, number: number, title: title, glyph: .working, pill: nil,
                detail: FirstRunReading.readingMachine(name), blocks: [])
        case .signedOut:
            let card = FirstRunReading.signInCard(name)
            return Row(
                id: .connected, number: number, title: title, glyph: .attention,
                pill: FirstRunReading.signedOutPill, detail: card.detail,
                blocks: [.signIn(card)] + hosted)
        case .signedIn(let account):
            return Row(
                id: .connected, number: number, title: title, glyph: .proven,
                pill: FirstRunReading.connectedPill,
                detail: FirstRunReading.signedInDetail(name, account: account), blocks: hosted)
        case .cannotSay:
            return Row(
                id: .connected, number: number, title: title, glyph: .proven,
                pill: FirstRunReading.connectedPill, detail: FirstRunReading.connectedDetail(name),
                blocks: hosted)
        case .absent:
            return agentsOnlyRow(state, name: name, title: title, number: number, hosted: hosted)
        }
    }

    /// A machine without Claude Code: it is being given the agents it has, it works through
    /// them, or it has none and says which to install.
    private static func agentsOnlyRow(
        _ state: FirstRunState, name: String, title: String, number: Int, hosted: [Block]
    ) -> Row {
        if state.isAddingAgents {
            return Row(
                id: .connected, number: number, title: title, glyph: .working, pill: nil,
                detail: FirstRunReading.addingAgents(state.hosted, to: name), blocks: hosted)
        }
        guard state.hostsAnAgent else {
            return Row(
                id: .connected, number: number, title: title, glyph: .attention,
                pill: FirstRunReading.noAgentPill, detail: FirstRunReading.noAgent(name), blocks: [])
        }
        return Row(
            id: .connected, number: number, title: title, glyph: .proven,
            pill: FirstRunReading.connectedPill, detail: FirstRunReading.connectedDetail(name),
            blocks: hosted)
    }

    private static func primary(_ state: FirstRunState) -> Primary? {
        switch state.connection {
        case .saving:
            return Primary(
                title: FirstRunReading.connecting, intent: .connect, isEnabled: false, isLoading: true)
        case .saved:
            switch state.claude {
            case .signedOut:
                return Primary(
                    title: FirstRunReading.signInAction, intent: .signIn, isEnabled: true,
                    isLoading: false)
            case .checking, .notAsked:
                return Primary(
                    title: FirstRunReading.checking, intent: .connect, isEnabled: false,
                    isLoading: true)
            case .signedIn, .cannotSay:
                return nil
            case .absent:
                return agentsOnlyPrimary(state)
            }
        case .notYet, .failed:
            return machinePrimary(state)
        }
    }

    private static func agentsOnlyPrimary(_ state: FirstRunState) -> Primary? {
        if state.isAddingAgents {
            return Primary(
                title: FirstRunReading.checking, intent: .recheck, isEnabled: false, isLoading: true)
        }
        guard !state.hostsAnAgent else { return nil }
        return Primary(
            title: FirstRunReading.checkAgain, intent: .recheck, isEnabled: true, isLoading: false)
    }

    private static func machinePrimary(_ state: FirstRunState) -> Primary? {
        switch state.machine {
        case .found(let found):
            return Primary(
                title: connectTitle(state, label: found.label), intent: .connect, isEnabled: true,
                isLoading: false)
        case .holdsKey(let label, _, _):
            return Primary(
                title: connectTitle(state, label: label), intent: .connect, isEnabled: true,
                isLoading: false)
        case .looking:
            return Primary(
                title: FirstRunReading.checking, intent: .connect, isEnabled: false, isLoading: true)
        case .idle, .failed:
            if state.isGuided, state.isOffTailnet, state.way == .choosing || state.way == .install
            {
                return Primary(
                    title: state.tailscale == .notInstalled
                        ? FirstRunReading.getTailscaleAction : FirstRunReading.openTailscale,
                    intent: .openTailscale, isEnabled: true, isLoading: false)
            }
            if state.sendsFirst {
                return Primary(
                    title: SetupHandoff.action, intent: .send, isEnabled: true, isLoading: false)
            }
            if state.platform.scansCodes, state.way == .install {
                return Primary(
                    title: FirstRunReading.scanTheCode, intent: .scan, isEnabled: true,
                    isLoading: false)
            }
            guard state.way == .link || state.way == .paste, hasSomethingToConnect(state) else {
                return nil
            }
            if case .failed(let diagnosis) = state.machine, let intent = fixIntent(state),
                let title = diagnosis.actionTitle
            {
                return Primary(title: title, intent: intent, isEnabled: true, isLoading: false)
            }
            return Primary(
                title: FirstRunReading.connect, intent: .connect, isEnabled: false, isLoading: false)
        }
    }

    private static func hasSomethingToConnect(_ state: FirstRunState) -> Bool {
        state.way == .link || !state.typed.trimmingCharacters(in: .whitespaces).isEmpty
    }

    private static func connectTitle(_ state: FirstRunState, label: String) -> String {
        state.mode == .addition ? FirstRunReading.addTitle(label) : FirstRunReading.connectTo(label)
    }

    private static func later(_ state: FirstRunState) -> String? {
        guard case .saved = state.connection else { return nil }
        switch state.claude {
        case .signedOut: return FirstRunReading.later
        case .absent: return state.hostsAnAgent || state.isAddingAgents ? nil : FirstRunReading.later
        case .notAsked, .checking, .signedIn, .cannotSay: return nil
        }
    }
}
