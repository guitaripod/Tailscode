import AppIntents

/// What Siri, Spotlight and the Shortcuts app offer on a Mac before the person builds anything: a
/// chat written to or opened by its name, and a question for the model inside this Mac.
struct MacShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: SendToChatIntent(),
            phrases: [
                "Send a message to a chat in \(.applicationName)",
                "Tell \(\.$chat) in \(.applicationName)",
            ],
            shortTitle: "Send to a Chat",
            systemImageName: "paperplane")
        AppShortcut(
            intent: OpenChatIntent(),
            phrases: [
                "Open a chat in \(.applicationName)",
                "Open \(\.$chat) in \(.applicationName)",
            ],
            shortTitle: "Open a Chat",
            systemImageName: "bubble.left.and.text.bubble.right")
        AppShortcut(
            intent: AskDeviceModelIntent(),
            phrases: [
                "Ask the model on this device in \(.applicationName)",
                "Ask \(.applicationName) offline",
            ],
            shortTitle: "Ask Offline",
            systemImageName: "cpu")
    }
}
