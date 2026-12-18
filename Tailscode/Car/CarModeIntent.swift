import AppIntents
import Foundation

/// Car mode from Siri, a Shortcut, the Action button or Control Center, and so from the person's own "when CarPlay
/// connects" or "when the car's Bluetooth connects" automation. Like the other controls it launches the app and leaves a
/// one-shot route flag in the shared App Group, which `AppCoordinator` reads on the next foreground.
struct StartCarModeIntent: AppIntent {
    static let title: LocalizedStringResource = "Start Car Mode"
    static let description = IntentDescription(
        "Open Tailscode in car mode: your agents read aloud, answered by voice, nothing to read while you drive.")
    static let openAppWhenRun = true

    func perform() async throws -> some IntentResult {
        UsageWidgetStore.setPendingControlRoute("car")
        return .result()
    }
}
