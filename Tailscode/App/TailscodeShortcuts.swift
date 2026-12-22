import AppIntents

/// What Siri, Spotlight, the Shortcuts app and Vocal Shortcuts offer before the person builds
/// anything: a question asked out loud, the quick ask box opened to type in, one of the six models
/// a person carries taken by the name they gave it, the Colosseum, and car mode.
struct TailscodeShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: AskQuestionIntent(),
            phrases: [
                "Ask \(.applicationName)",
                "Ask \(.applicationName) a question",
                "Ask my agent in \(.applicationName)",
            ],
            shortTitle: "Ask a Question",
            systemImageName: "questionmark.bubble")
        AppShortcut(
            intent: QuickAskIntent(),
            phrases: [
                "Quick ask in \(.applicationName)",
                "Open quick ask in \(.applicationName)",
            ],
            shortTitle: "Quick Ask",
            systemImageName: "sparkle")
        AppShortcut(
            intent: UsePartySlotIntent(),
            phrases: [
                "Use \(\.$slot) in \(.applicationName)",
                "Switch \(.applicationName) to \(\.$slot)",
            ],
            shortTitle: "Use a Model",
            systemImageName: "circle.grid.3x3.fill")
        AppShortcut(
            intent: OpenAgentsIntent(),
            phrases: [
                "Open agents in \(.applicationName)",
                "Show my agents in \(.applicationName)",
                "Open the Colosseum in \(.applicationName)",
            ],
            shortTitle: "Colosseum",
            systemImageName: "building.columns")
        AppShortcut(
            intent: StartCarModeIntent(),
            phrases: [
                "Start car mode in \(.applicationName)",
                "\(.applicationName) car mode",
                "Drive with \(.applicationName)",
            ],
            shortTitle: "Car Mode",
            systemImageName: "car.fill")
    }
}
