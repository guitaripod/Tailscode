import CodingAgentKit
import Foundation

/// What Siri says around a message sent to a chat. It says the message left, never that the work
/// is done.
public enum ChatIntentWords {
    public static func confirm(_ words: String, chat: String) -> String {
        Localized.text("Send “%@” to “%@”?", words, chat)
    }

    public static func sent(chat: String) -> String { Localized.text("Sent to “%@”.", chat) }

    public static func failed(chat: String) -> String {
        Localized.text("The machine “%@” is on did not take the message. Nothing was sent.", chat)
    }
}

/// A chat's title as it is said aloud and in a picker, where an untitled one needs a name too.
public enum ChatTitleWords {
    public static func shown(_ title: String) -> String {
        AgentSession.isPlaceholderTitle(title) ? Localized.text("New conversation") : title
    }
}

extension Sequence<SessionEntry> {
    /// The chats whose title, project or machine begins a word with every word of `words`, in the
    /// order they came.
    public func matching(_ words: String) -> [SessionEntry] {
        let wanted = Self.tokens(words)
        guard !wanted.isEmpty else { return Array(self) }
        return filter { entry in
            let project = entry.session.directory.map { ($0 as NSString).lastPathComponent } ?? ""
            let said = Self.tokens([entry.session.title, project, entry.profileName].joined(separator: " "))
            return wanted.allSatisfy { word in said.contains { $0.hasPrefix(word) } }
        }
    }

    private static func tokens(_ words: String) -> [String] {
        words.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }
}
