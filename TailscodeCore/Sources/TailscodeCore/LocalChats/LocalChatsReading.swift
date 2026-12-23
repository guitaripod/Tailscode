import Foundation

/// The words for the chats already on this computer, one set for both desktops.
public struct LocalChatsReading: Sendable, Equatable {
    public let platform: FirstRunPlatform

    public init(_ platform: FirstRunPlatform) { self.platform = platform }

    private var isMac: Bool { platform == .mac }

    public var offerTitle: String { Localized.text("Your Claude Code chats") }

    /// - Parameter count: how many chats the folder holds, where the app may look before it is asked.
    public func offerDetail(count: Int?) -> String {
        guard let count, count > 1 else {
            return isMac
                ? Localized.text(
                    "See the chats Claude Code keeps on this Mac, live. Read only, and they stay on this Mac.")
                : Localized.text(
                    "See the chats Claude Code keeps on this computer, live. Read only, and they stay on this computer."
                )
        }
        return isMac
            ? Localized.text(
                "Claude Code keeps %d chats on this Mac. See them here, live. Read only, and they stay on this Mac.",
                count)
            : Localized.text(
                "Claude Code keeps %d chats on this computer. See them here, live. Read only, and they stay on this computer.",
                count)
    }

    public var show: String { Localized.text("Show Them") }
    public var showHelp: String {
        Localized.text("Reads the folder Claude Code keeps its chats in. Nothing to install.")
    }

    /// The chat list with nothing in it, while the chats are one press away.
    public var sidebarLine: String {
        isMac
            ? Localized.text("Claude Code keeps chats on this Mac. Show them here, or add a machine.")
            : Localized.text("Claude Code keeps chats on this computer. Show them here, or add a machine.")
    }
    public var sidebarShow: String { Localized.text("Show Claude Code's chats") }

    /// The welcome's own sentence where the chats are one press away.
    public var welcomeDetail: String {
        isMac
            ? Localized.text(
                "Tailscode shows what your coding agents are doing and lets you answer them. Start with the chats already on this Mac."
            )
            : Localized.text(
                "Tailscode shows what your coding agents are doing and lets you answer them. Start with the chats already on this computer."
            )
    }

    /// The panel a sandboxed app asks for the folder with, already standing on it.
    public var panelMessage: String {
        Localized.text("Claude Code keeps your chats in this folder. Press Show Chats and Tailscode can read it.")
    }
    public var panelPrompt: String { Localized.text("Show Chats") }

    /// Why a picked folder is not shown; nil for one that is.
    public func refusal(_ reading: LocalChatsFolder.Reading) -> String? {
        switch reading {
        case .chats, .none: return nil
        case .project:
            return Localized.text("That folder is one project's. Choose the one above it, called projects.")
        case .elsewhere:
            return Localized.text(
                "Claude Code keeps no chats there. Its folder is called projects, usually inside .claude in your home folder.")
        case .unreadable:
            return Localized.text("That folder cannot be read.")
        }
    }
    public var refusalTitle: String { Localized.text("Those are not Claude Code's chats") }
    public var chooseAgain: String { Localized.text("Choose Again") }

    public var pickTitle: String { Localized.text("Pick a chat to read it") }
    public var pickDetail: String {
        isMac
            ? Localized.text("Every Claude Code chat on this Mac is in the list, live.")
            : Localized.text("Every Claude Code chat on this computer is in the list, live.")
    }

    public var emptyTitle: String { Localized.text("No chats yet") }
    public var emptyDetail: String {
        isMac
            ? Localized.text("Start Claude Code in Terminal and its chat shows up here by itself.")
            : Localized.text("Start Claude Code in a terminal and its chat shows up here by itself.")
    }

    /// Said to a press that only the terminal a chat runs in can carry out.
    public var stopThere: String {
        Localized.text("This chat runs in a terminal, so that is where it is stopped.")
    }
    public var deleteThere: String {
        Localized.text("Tailscode only reads this chat. Archive takes it out of the list.")
    }

    /// Under the machine's name where the servers are managed.
    public var machineDetail: String { Localized.text("Claude Code's chats, read only") }
    public static var address: String { Localized.text("Read only") }
    public var switchTitle: String {
        isMac
            ? Localized.text("Show the chats on this Mac")
            : Localized.text("Show the chats on this computer")
    }
    public var answerTitle: String { Localized.text("Answer from here too") }
    public var setUpToAnswer: String { Localized.text("Set Up to Answer") }
    public var stopShowing: String { Localized.text("Stop Showing") }

    /// The folder was moved or the leave to read it was taken back.
    public var goneDetail: String {
        Localized.text("Claude Code's folder cannot be read any more.")
    }
    public var chooseFolder: String { Localized.text("Choose Folder…") }
    public var findTitle: String { Localized.text("Choose the folder again") }
    public var findDetail: String {
        Localized.text("It is called projects, usually inside .claude in your home folder.")
    }
}
