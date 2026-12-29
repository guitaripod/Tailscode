import CodingAgentKit
import CodingAgentKitApple
import Foundation

/// What the main pane says when the app holds no real server, as data every desktop draws. A blank
/// transcript is a dead end for a stranger, so the pane asks the one question that is open: the
/// next step is read from the same `FirstRunPlan` the first-run window draws (Tailscale's own
/// remedy, then the machine, then Claude's sign-in), and the buttons open that window rather than
/// repeating it. A client decides only how the welcome is drawn and invents no sentence.
public struct EmptyWelcome: Sendable, Equatable {
    public enum Intent: Sendable, Equatable {
        case setUpMachine
        case pasteLink
        case tryDemo
        case openTailscale
        case signIn
        /// The move to one server's own answer, where the move stands in for the welcome.
        case move
        /// The chats Claude Code already keeps on this computer (``LocalChats``).
        case showLocalChats
        case copyCommand
        /// The Studio, for somebody with no machine yet: a cloud picture needs none.
        case makePicture
    }

    public struct Action: Sendable, Equatable, Identifiable {
        public let intent: Intent
        public let title: String
        public let help: String
        public var id: Intent { intent }
    }

    /// The one thing that stands between this person and a conversation, with the press that
    /// settles it when the app can do that press itself.
    public struct Step: Sendable, Equatable {
        public let title: String
        public let detail: String
        public let fix: Action?
        /// A line the person runs on the machine themselves, drawn to be read and copied.
        public var command: String?
        /// Whether the step is something to have and not something in the way.
        public var offers = false
        /// What it takes to answer this computer's chats, where the step is that.
        public var answer: LocalAnswerCard?

        public init(
            title: String, detail: String, fix: Action?, command: String? = nil, offers: Bool = false,
            answer: LocalAnswerCard? = nil
        ) {
            self.title = title
            self.detail = detail
            self.fix = fix
            self.command = command
            self.offers = offers
            self.answer = answer
        }
    }

    public let title: String
    public let detail: String
    /// The agents a machine's one server runs, named under the sentence while the step ahead is
    /// the machine itself. None while something else stands in the way and has the floor.
    public let agents: [FirstRunPlan.AgentMark]
    public let step: Step
    /// The press that takes the next step. None while work is under way and there is nothing to press.
    public let primary: Action?
    public let secondary: [Action]
    /// The offer of the move to one server this welcome stands for, where it stands for one.
    public var moving: BridgeMoveOffer?

    public var actions: [Action] { (primary.map { [$0] } ?? []) + secondary }

    /// Whether the app has no server of the person's own: demo servers are a place to look around,
    /// this computer's own folder of chats is read with no server at all, and neither stops the
    /// welcome.
    public static func holdsNoRealServer(_ profiles: [ConnectionProfile]) -> Bool {
        !profiles.contains(where: \.isOwnServer)
    }

    public static var sidebarLine: String {
        Localized.text("No servers yet — add the machine your agent runs on")
    }

    public static var setUpTitle: String { Localized.text("Set up a machine") }

    /// - Parameter demoActive: whether the demo's servers are already what the app holds, in which
    ///   case offering the demo again would be a button that does nothing.
    /// - Parameter paints: whether this copy can make a picture with no machine at all.
    public static func make(_ state: FirstRunState, demoActive: Bool = false, paints: Bool = false) -> EmptyWelcome {
        let plan = FirstRunPlan.make(state)
        let setUp = setUpMachine
        let paste = pasteLink
        let demo = demoActive ? nil : plan.demo.map {
            Action(intent: .tryDemo, title: $0.title, help: $0.detail)
        }
        let step = nextStep(plan)
        if let fix = step.fix, fix.intent == .signIn {
            let alone = Step(title: step.title, detail: step.detail, fix: nil)
            return EmptyWelcome(
                title: welcomeTitle, detail: intro, agents: [], step: alone, primary: fix, secondary: [])
        }
        return EmptyWelcome(
            title: welcomeTitle, detail: intro, agents: step.fix == nil ? FirstRunPlan.agentMarks : [],
            step: step, primary: setUp,
            secondary: [paste] + (demo.map { [$0] } ?? []) + (paints ? [makePicture] : []))
    }

    /// The one thing to do here that takes no machine. It is offered only where the cloud paints, and opens the
    /// Studio on its first picture page, which says who paints.
    public static var makePicture: Action {
        Action(
            intent: .makePicture, title: Localized.text("Make a picture, no machine needed"),
            help: Localized.text("Opens the Studio. The page there says who paints it and what it costs."))
    }

    static var setUpMachine: Action {
        Action(
            intent: .setUpMachine, title: setUpTitle,
            help: Localized.text("Checks Tailscale, then connects your computer's agents with one command."))
    }

    static var pasteLink: Action {
        Action(
            intent: .pasteLink, title: Localized.text("Paste a link"),
            help: Localized.text("Paste the link your machine printed when its install finished."))
    }

    static var welcomeTitle: String { Localized.text("Welcome to Tailscode") }

    private static var intro: String {
        Localized.text(
            "Tailscode drives the coding agent on your computer, over your Tailscale network. Add the machine it runs on to begin."
        )
    }

    private static func nextStep(_ plan: FirstRunPlan) -> Step {
        if let step = tailscaleStep(plan) { return step }
        if let card = signInCard(plan) {
            return Step(
                title: card.title, detail: card.detail,
                fix: Action(intent: .signIn, title: card.action, help: card.detail))
        }
        return Step(
            title: FirstRunReading.machineTitle, detail: FirstRunReading.whatAMachineIs, fix: nil)
    }

    private static func tailscaleStep(_ plan: FirstRunPlan) -> Step? {
        guard let row = plan.row(.tailscale),
            let reading = row.blocks.compactMap({ block -> TailscaleReading? in
                if case .remedy(let reading) = block { return reading }
                return nil
            }).first,
            reading.blocksReaching
        else { return nil }
        let title = reading.actionTitle ?? FirstRunReading.openTailscale
        return Step(
            title: row.title, detail: reading.detail ?? "",
            fix: Action(intent: .openTailscale, title: title, help: reading.detail ?? title))
    }

    private static func signInCard(_ plan: FirstRunPlan) -> FirstRunPlan.SignInCard? {
        plan.row(.connected)?.blocks.compactMap { block -> FirstRunPlan.SignInCard? in
            if case .signIn(let card) = block { return card }
            return nil
        }.first
    }
}
