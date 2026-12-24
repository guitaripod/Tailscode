import UIKit

/// The one menu item that ends work an agent left running between turns, the same words in the
/// chat list, on Home and in the chat itself.
@MainActor
enum BackgroundStop {
    static var title: String { String(localized: "Stop background work") }
    static var stopped: String { String(localized: "Stopped the background work.") }

    static func action(explained: Bool = true, _ stop: @escaping @MainActor () -> Void) -> UIAction {
        UIAction(
            title: explained ? title : String(localized: "Stop work"),
            subtitle: explained
                ? String(localized: "End the command the agent left running on the machine") : nil,
            image: UIImage(systemName: "stop.circle")
        ) { _ in stop() }
    }
}
