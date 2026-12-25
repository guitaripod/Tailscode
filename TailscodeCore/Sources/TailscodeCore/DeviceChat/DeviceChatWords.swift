import Foundation
import Synchronization

/// What the app says of the model inside the device: why it is there, what it cannot do, and each
/// limit again at the moment somebody meets it.
public enum DeviceChatWords {
    /// The device a client runs on, as a sentence names it ("this iPhone").
    public static var device: String { place.withLock { $0.name } ?? Localized.text("this device") }

    /// What the model is called wherever a chat names the one it runs on.
    public static var model: String { Localized.text("On-device model") }

    private static let place = Mutex<(name: String?, stopsBehind: Bool)>((nil, false))

    /// - Parameter stopsBehind: whether the system holds the model back once the app is not on the
    ///   screen, as a phone and a tablet do and a computer does not.
    public static func setDevice(_ name: String, stopsBehind: Bool) {
        place.withLock { $0 = (name, stopsBehind) }
    }

    public static var purpose: String {
        Localized.text(
            "For quick questions, summaries and wording a task: private, offline, and without spending any of your plan.")
    }

    /// The limits, in the order they are met, at the size the model on this device says it holds.
    public static var limits: [String] {
        limits(window: DeviceChatDesk.shared.window, stopsBehind: place.withLock { $0.stopsBehind })
    }

    static func limits(window: Int, stopsBehind: Bool) -> [String] {
        var limits = [
            Localized.text("It is a small model. It summarizes and rewords well, and is often wrong about code and facts."),
            Localized.text(
                "It holds about %@ words at a time. When a chat grows past that, a line shows which messages it no longer reads.",
                DeviceChatWindow.words(tokens: window > 0 ? window : DeviceChatWindow.usual).formatted()),
            Localized.text("It cannot run commands, open files, change code or search the web. Continue with an agent for that."),
            Localized.text(
                "It sees your newest chats with agents, and opens at most %@ of them for one answer.",
                DeviceChatRoom.mostLookups.formatted()),
        ]
        if stopsBehind {
            limits.append(Localized.text("It answers only while Tailscode is on the screen."))
        }
        return limits
    }

    public static var privacy: String {
        Localized.text("Nothing you write here is sent to a server or to Apple. The chats are kept on %@.", device)
    }

    /// What stands over the message box of every one of these chats for good, and the line under
    /// it: what the model cannot do and how much of its memory the chat has used, or why it cannot
    /// answer now.
    public static var headline: String { Localized.text("Small model on %@", device) }

    public static func standing(used: Int?) -> String {
        let desk = DeviceChatDesk.shared
        return standing(used: used, window: desk.window, readiness: desk.readiness)
    }

    static func standing(used: Int?, window: Int, readiness: DeviceChatReadiness) -> String {
        guard readiness == .ready else { return said(of: readiness) }
        guard let used, window > 0, used > 0 else { return Localized.text("No commands, files or web") }
        let share = min(100, Int((Double(used) / Double(window) * 100).rounded()))
        return Localized.text("No commands, files or web · %@ of its memory used", percent(share))
    }

    private static func percent(_ share: Int) -> String {
        (Double(share) / 100).formatted(.percent.precision(.fractionLength(0)))
    }

    public static var continueWithAgent: String { Localized.text("Continue with an agent") }
    /// The same on a button with room for two words.
    public static var toAgent: String { Localized.text("Use an agent") }

    /// Drawn where the part the model still reads begins.
    public static var forgets: String {
        Localized.text("The model no longer reads what is above this line")
    }

    public static func tooLong(takes: Int, most: Int) -> String {
        Localized.text(
            "That message is about %@ words, and this model can take about %@. Shorten it, or continue with an agent.",
            max(100, DeviceChatWindow.words(tokens: takes)).formatted(),
            DeviceChatWindow.words(tokens: most).formatted())
    }

    static func said(of failure: DeviceChatFailure) -> String {
        switch failure {
        case .tooLong:
            return Localized.text("The answer ran past what this model holds at once. Ask for less, or start a new chat.")
        case .refused:
            return Localized.text("Apple's safety rules stopped this answer. Word it differently, or ask an agent.")
        case .language:
            return Localized.text("Apple's model does not speak this language yet.")
        case .notReady:
            return said(of: .off)
        case .heldBack:
            return Localized.text("The system held the model back because Tailscode was not on the screen. Ask again.")
        case .broken(let words):
            return Localized.text("Apple's model stopped: %@", words)
        }
    }

    public static func said(of readiness: DeviceChatReadiness) -> String {
        switch readiness {
        case .ready: return purpose
        case .off:
            return Localized.text("Apple Intelligence is off. Turn it on in the system's settings to chat here.")
        case .fetching:
            return Localized.text("The system is still fetching Apple's model. It is ready on its own in a while.")
        case .missing:
            return Localized.text("This device has no model of Apple's for the language Tailscode speaks.")
        }
    }

    /// Under Delete, where a server's chat says it leaves its server.
    public static var keptNowhereElse: String { Localized.text("Kept on %@ and nowhere else", device) }
    /// What the empty box says.
    public static var message: String { Localized.text("Message %@…", DeviceChat.agentName) }
    /// The menu item that starts one.
    public static var newChat: String { Localized.text("New Chat with %@", DeviceChat.agentName) }

    public static func deletes(_ title: String) -> String {
        Localized.text("“%@” will be deleted from %@. It is kept nowhere else.", title, device)
    }

    static var busy: String { Localized.text("It is still answering. One answer at a time.") }
    public static var gone: String { Localized.text("This chat was deleted.") }
    static var onlyPictures: String { Localized.text("This model reads words and pictures, not other files.") }
    static var noPictures: String { Localized.text("This model reads words only on %@.", device) }
}
