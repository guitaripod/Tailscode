import MidgarCore
import UIKit

/// The Colosseum in a window of its own, for a Stage Manager desk or a monitor: a scene that connects
/// with this activity builds one as its root and nothing else, and closing it closes the scene. The
/// activity keeps the name it was given when the window held a wall, so a window the system restores
/// still opens.
@MainActor
enum ColosseumWindow {
    static let activityType = "com.guitaripod.tailscode.watch"

    static var isAvailable: Bool {
        UIDevice.current.userInterfaceIdiom == .pad && UIApplication.shared.supportsMultipleScenes
    }

    static func activity() -> NSUserActivity {
        let activity = NSUserActivity(activityType: activityType)
        activity.title = "Colosseum"
        return activity
    }

    static func wants(_ options: UIScene.ConnectionOptions, session: UISceneSession) -> Bool {
        options.userActivities.contains { $0.activityType == activityType }
            || session.stateRestorationActivity?.activityType == activityType
    }

    static func open() {
        UIApplication.shared.requestSceneSessionActivation(nil, userActivity: activity(), options: nil) { error in
            MidgarLog.error("colosseum window failed: \(error.localizedDescription)", category: .lifecycle)
        }
    }

    /// Brings the app's own window forward, for a chat opened from this one, or makes one where there is
    /// none, which finds the chat waiting for it.
    static func activateApp() {
        let app = UIApplication.shared
        let main = app.openSessions.first { ($0.scene?.delegate as? SceneDelegate)?.hostsApp == true }
        app.requestSceneSessionActivation(main, userActivity: nil, options: nil, errorHandler: nil)
    }
}
