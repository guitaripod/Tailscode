import AppIntents
import Foundation

/// Tapping the Agents control, or asking Siri or a Shortcut for the agents, launches the app and
/// drops a one-shot route flag in the shared App Group. `AppCoordinator` reads and clears it on the
/// next foreground and opens the Colosseum over whatever is on screen. A custom-scheme
/// `OpenURLIntent` is deliberately avoided — it is unreliable from a Control without an associated
/// domain.
struct OpenAgentsIntent: AppIntent {
    static let title: LocalizedStringResource = "Open the Colosseum"
    static let description = IntentDescription("Opens the Colosseum, where you see what every agent is doing.")
    static let openAppWhenRun = true

    func perform() async throws -> some IntentResult {
        UsageWidgetStore.setPendingControlRoute("agents")
        return .result()
    }
}
