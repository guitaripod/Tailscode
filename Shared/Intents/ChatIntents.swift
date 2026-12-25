import AppIntents
import Foundation
import TailscodeCore

typealias ChatKey = ArchivedChatStore.ChatKey

/// What Siri and Shortcuts need of the app they run in: whether words may be sent, the sending
/// itself and the way to a chat. Each app says so once at launch.
@MainActor
enum ChatIntentHost {
    /// Whether a send may go out now, spending what the app's own Send would.
    static var maySteer: () -> Bool = { false }
    static var send: (_ words: String, _ chat: ChatKey) async -> Bool = { _, _ in false }
    static var open: (_ chat: ChatKey) -> Void = { _ in }
}

/// What Siri says when nothing was sent.
struct ChatIntentRefusal: LocalizedError, CustomLocalizedStringResourceConvertible {
    let words: String
    var errorDescription: String? { words }
    var localizedStringResource: LocalizedStringResource { "\(words)" }
}

/// A chat as Siri, Spotlight and the Shortcuts app know it: its title, with the project and the
/// machine beneath.
struct ChatEntity: AppEntity {
    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Chat")
    static let defaultQuery = ChatEntityQuery()

    let id: String
    let title: String
    let detail: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(title)", subtitle: "\(detail)")
    }

    var key: ChatKey? {
        guard let slash = id.firstIndex(of: "/") else { return nil }
        return ChatKey(profileID: String(id[..<slash]), sessionID: String(id[id.index(after: slash)...]))
    }

    init(_ entry: SessionEntry) {
        id = "\(entry.profileID)/\(entry.session.id)"
        title = ChatTitleWords.shown(entry.session.title)
        let project = entry.session.directory.map { ($0 as NSString).lastPathComponent }
        detail = [project, entry.profileName].compactMap { $0 }.joined(separator: " · ")
    }
}

/// The chats this device last listed, newest first, without asking any machine.
struct ChatEntityQuery: EntityStringQuery {
    /// The most offered at once, which is more than anybody reads down.
    private static let offered = 24

    func entities(for identifiers: [String]) async throws -> [ChatEntity] {
        let wanted = Set(identifiers)
        return Self.listed().map(ChatEntity.init).filter { wanted.contains($0.id) }
    }

    func entities(matching string: String) async throws -> [ChatEntity] {
        Self.listed().matching(string).prefix(Self.offered).map(ChatEntity.init)
    }

    func suggestedEntities() async throws -> [ChatEntity] {
        Self.listed().prefix(Self.offered).map(ChatEntity.init)
    }

    private static func listed() -> [SessionEntry] {
        let archived = ArchivedChatStore.keys()
        return SessionListCache.load()
            .filter { !archived.contains(ChatKey(profileID: $0.profileID, sessionID: $0.session.id)) }
            .sorted { $0.session.updatedAt > $1.session.updatedAt }
    }
}

struct OpenChatIntent: AppIntent {
    static let title: LocalizedStringResource = "Open a Chat"
    static let description = IntentDescription("Open one of your chats in Tailscode.")
    static let openAppWhenRun = true

    @Parameter(title: "Chat")
    var chat: ChatEntity

    static var parameterSummary: some ParameterSummary { Summary("Open \(\.$chat)") }

    @MainActor
    func perform() async throws -> some IntentResult {
        if let key = chat.key { ChatIntentHost.open(key) }
        return .result()
    }
}

/// Words sent to a chat from outside the app. The chat is read back before they leave, because a
/// misheard title would put an agent to work in the wrong project.
struct SendToChatIntent: AppIntent {
    static let title: LocalizedStringResource = "Send to a Chat"
    static let description = IntentDescription(
        "Send a message to one of your chats. The agent goes to work on its machine; Tailscode tells you when it is done.")
    static let openAppWhenRun = false
    static let authenticationPolicy = IntentAuthenticationPolicy.requiresAuthentication

    @Parameter(title: "Message", requestValueDialog: IntentDialog("What do you want to say?"))
    var words: String

    @Parameter(title: "Chat", requestValueDialog: IntentDialog("Which chat?"))
    var chat: ChatEntity

    static var parameterSummary: some ParameterSummary { Summary("Send \(\.$words) to \(\.$chat)") }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let words = words.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !words.isEmpty else { throw $words.needsValueError(IntentDialog("What do you want to say?")) }
        guard let key = chat.key else { throw ChatIntentRefusal(words: DeviceChatWords.gone) }
        try await requestConfirmation(
            actionName: .send, dialog: IntentDialog(stringLiteral: ChatIntentWords.confirm(words, chat: chat.title)))
        guard ChatIntentHost.maySteer() else { throw ChatIntentRefusal(words: ProSteering.requirement) }
        guard await ChatIntentHost.send(words, key) else {
            throw ChatIntentRefusal(words: ChatIntentWords.failed(chat: chat.title))
        }
        return .result(dialog: IntentDialog(stringLiteral: ChatIntentWords.sent(chat: chat.title)))
    }
}

/// A question the model inside the device answers in place, with no server and no chat kept.
struct AskDeviceModelIntent: AppIntent {
    static let title: LocalizedStringResource = "Ask Apple Intelligence in Tailscode"
    static let description = IntentDescription(
        "Ask the small model inside this device, privately and offline. It knows which of your chats are running. It cannot run commands, and it is often wrong about code.")
    static let openAppWhenRun = false
    static let authenticationPolicy = IntentAuthenticationPolicy.requiresAuthentication

    @Parameter(title: "Question", requestValueDialog: IntentDialog("What do you want to ask?"))
    var question: String

    static var parameterSummary: some ParameterSummary { Summary("Ask the model on this device \(\.$question)") }

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        let words = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !words.isEmpty else { throw $question.needsValueError(IntentDialog("What do you want to ask?")) }
        guard ChatIntentHost.maySteer() else { throw ChatIntentRefusal(words: ProSteering.requirement) }
        do {
            let answer = try await DeviceChatDesk.shared.answer(once: words)
            return .result(value: answer, dialog: IntentDialog(stringLiteral: answer))
        } catch {
            throw ChatIntentRefusal(words: AgentErrorText.readable(error))
        }
    }
}
