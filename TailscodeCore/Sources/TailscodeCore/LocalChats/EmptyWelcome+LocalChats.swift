import CodingAgentKitApple
import Foundation

/// The welcome of a computer that already has chats of its own, before they are shown and after.
extension EmptyWelcome {
    /// The welcome with the chats already on this computer as its one step: they are here, they take
    /// one press and no install, and a machine to answer from comes after them. Whatever Tailscale is
    /// missing is not in the way of reading a folder, so it is not said.
    public static func make(
        showing reading: LocalChatsReading, count: Int?, demoActive: Bool = false
    ) -> EmptyWelcome {
        let show = Action(intent: .showLocalChats, title: reading.show, help: reading.showHelp)
        let words = FirstRunReading.demo
        let demo = demoActive ? nil : Action(intent: .tryDemo, title: words.title, help: words.detail)
        return EmptyWelcome(
            title: welcomeTitle, detail: reading.welcomeDetail, agents: [],
            step: Step(
                title: reading.offerTitle, detail: reading.offerDetail(count: count), fix: show,
                offers: true),
            primary: nil, secondary: [setUpMachine, pasteLink] + [demo].compactMap { $0 })
    }

    /// The empty pane beside this computer's own chats: which to read is the list's question, and
    /// what is left to say is how to answer them.
    public static func make(
        watching reading: LocalChatsReading, hasChats: Bool, answer: LocalAnswerCard
    ) -> EmptyWelcome {
        EmptyWelcome(
            title: hasChats ? reading.pickTitle : reading.emptyTitle,
            detail: hasChats ? reading.pickDetail : reading.emptyDetail, agents: [],
            step: Step(
                title: answer.title, detail: answer.detail ?? answer.foot ?? "", fix: nil, offers: true,
                answer: answer),
            primary: nil, secondary: [setUpMachine, pasteLink])
    }

    /// The empty pane while the folder on show cannot be read any more, which choosing it again settles.
    public static func make(lost reading: LocalChatsReading) -> EmptyWelcome {
        EmptyWelcome(
            title: reading.offerTitle, detail: reading.goneDetail, agents: [],
            step: Step(
                title: reading.findTitle, detail: reading.findDetail,
                fix: Action(intent: .showLocalChats, title: reading.chooseFolder, help: reading.findDetail),
                offers: true),
            primary: nil, secondary: [setUpMachine, pasteLink])
    }

    /// Whether what it takes to answer is all that is new against `shown`. Its card takes that in where
    /// it stands, so the keyboard stays on the press it is on.
    public func movesOnlyTheAnswer(since shown: EmptyWelcome?) -> Bool {
        guard let shown, shown.step.answer != nil, step.answer != nil else { return false }
        return shown.title == title && shown.detail == detail && shown.actions == actions
    }
}
