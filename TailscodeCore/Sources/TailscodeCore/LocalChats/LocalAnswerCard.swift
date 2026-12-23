import Foundation

/// What a client draws where an answer was asked for and this computer has no server yet: one line
/// to paste, and what happens to the words meanwhile. A client draws it and invents no sentence.
public struct LocalAnswerCard: Sendable, Equatable {
    public enum Press: Sendable, Equatable {
        case copy(String)
        /// Reads the pasteboard, which is only ever done on this press.
        case pasteLink
        case retry
        case pro
    }

    public struct Button: Sendable, Equatable {
        public let press: Press
        public let title: String
    }

    /// What the person was doing when the card came up, which is what it promises to finish.
    public enum Asked: Sendable, Equatable {
        case answer
        /// The words were changed after they were sent on their way: they are a draft again, and a
        /// draft goes out when the person sends it.
        case draft
        case newChat
        /// Nothing waits: the card stands in an empty pane.
        case nothing
    }

    public let title: String
    /// Nil while there is only waiting to do, which the foot says beside its spinner.
    public let detail: String?
    public let command: String?
    public let buttons: [Button]
    /// Said under the line, with a spinner while there is something to wait for.
    public let foot: String?
    public let isWaiting: Bool

    /// - Parameters:
    ///   - said: what goes out where no box shows it (`LocalAnswerWait.said`).
    ///   - startsWeek: whether the first answer starts the Pro week of this copy.
    public static func make(
        _ phase: LocalAnswer.Phase, on platform: FirstRunPlatform, asked: Asked, said: String? = nil,
        startsWeek: Bool
    ) -> LocalAnswerCard {
        let isMac = platform == .mac
        switch phase {
        case .idle, .looking:
            return LocalAnswerCard(
                title: isMac
                    ? Localized.text("Looking for a server on this Mac")
                    : Localized.text("Looking for a server on this computer"),
                detail: nil, command: nil, buttons: [],
                foot: asked == .answer
                    ? kept(said) : Localized.text("This connects by itself once it answers."),
                isWaiting: true)
        case .line(let line, let copied):
            return LocalAnswerCard(
                title: lineTitle(isMac: isMac, asked: asked), detail: whatItInstalls(isMac: isMac), command: line, buttons: [Button(press: .copy(line), title: Localized.text("Copy"))],
                foot: foot(copied: copied, asked: asked, said: said, startsWeek: startsWeek), isWaiting: copied)
        case .locked(let line, let refused):
            return LocalAnswerCard(
                title: isMac
                    ? Localized.text("This Mac already has a server")
                    : Localized.text("This computer already has a server"),
                detail: refused
                    ? Localized.text("That was not its link. Run the line again, then press Paste Link.")
                    : isMac
                        ? Localized.text(
                            "Paste this in Terminal. It copies this Mac's link. Then press Paste Link.")
                        : Localized.text(
                            "Paste this in a terminal and copy the link it prints. Then press Paste Link."),
                command: line,
                buttons: [
                    Button(press: .copy(line), title: Localized.text("Copy")),
                    Button(press: .pasteLink, title: Localized.text("Paste Link")),
                ],
                foot: foot(copied: false, asked: asked, said: said, startsWeek: startsWeek), isWaiting: false)
        case .connecting:
            return LocalAnswerCard(
                title: isMac
                    ? Localized.text("Connecting to this Mac") : Localized.text("Connecting to this computer"),
                detail: nil, command: nil, buttons: [],
                foot: asked == .answer
                    ? foot(copied: false, asked: asked, said: said, startsWeek: startsWeek)
                    : Localized.text("Its server answers."),
                isWaiting: true)
        case .failed(let reason):
            let title = isMac
                ? Localized.text("This Mac's server is not connected yet")
                : Localized.text("This computer's server is not connected yet")
            guard let reason else {
                return LocalAnswerCard(
                    title: title, detail: ProOffer.requirement, command: nil,
                    buttons: [Button(press: .pro, title: Localized.text("Get Tailscode Pro"))], foot: nil, isWaiting: false)
            }
            return LocalAnswerCard(
                title: title, detail: reason, command: nil,
                buttons: [Button(press: .retry, title: Localized.text("Try Again"))], foot: nil,
                isWaiting: false)
        }
    }

    /// Said once the server took over with nothing waiting to go out.
    public static func connectedToast(on platform: FirstRunPlatform) -> String {
        platform == .mac
            ? Localized.text("This Mac is set up. You can answer its chats from here now.")
            : Localized.text("This computer is set up. You can answer its chats from here now.")
    }

    /// What the line does, and what changes with it: a chat that asked in its terminal before it did
    /// something is run with every permission once it is answered from here.
    private static func whatItInstalls(isMac: Bool) -> String {
        let server = isMac
            ? Localized.text("It installs tailscode-server, which runs Claude Code on this Mac for you.")
            : Localized.text("It installs tailscode-server, which runs Claude Code on this computer for you.")
        return server + " " + Localized.text("Claude then works without asking for permission first.")
    }

    private static func lineTitle(isMac: Bool, asked: Asked) -> String {
        switch asked {
        case .answer, .draft, .nothing:
            return isMac
                ? Localized.text("To answer from here, paste this in Terminal")
                : Localized.text("To answer from here, paste this in a terminal")
        case .newChat:
            return isMac
                ? Localized.text("To start a chat from here, paste this in Terminal")
                : Localized.text("To start a chat from here, paste this in a terminal")
        }
    }

    /// What becomes of the answer, which is quoted where the person cannot see it in their box.
    private static func kept(_ said: String?) -> String {
        guard let said else { return Localized.text("Your answer is kept and goes out by itself.") }
        return Localized.text("“%@” is kept and goes out by itself.", said)
    }

    private static func waiting(_ said: String?) -> String {
        guard let said else { return Localized.text("Waiting for the server. Your answer goes out by itself.") }
        return Localized.text("Waiting for the server. “%@” goes out by itself.", said)
    }

    private static func foot(copied: Bool, asked: Asked, said: String?, startsWeek: Bool) -> String {
        let promise: String
        switch (asked, copied) {
        case (.answer, false): promise = kept(said)
        case (.answer, true): promise = waiting(said)
        case (_, false): promise = Localized.text("This connects by itself once it is installed.")
        case (_, true): promise = Localized.text("Waiting for the server. This connects by itself.")
        }
        guard startsWeek else { return promise }
        return promise + " "
            + Localized.text("The first answer starts your free Pro week: seven days of use.")
    }
}
