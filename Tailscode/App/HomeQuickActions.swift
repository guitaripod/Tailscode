import UIKit

/// The Home-screen long-press jump list. The app's own three items live in the Info.plist
/// (`UIApplicationShortcutItems` in project.yml) and this type names them for the coordinator.
/// iOS shows four and puts the Info.plist's first, so the fourth place is MidgarKit's Report a Bug,
/// and a fourth item here would push it out.
enum HomeQuickActions {
    static let newChat = "com.guitaripod.tailscode.compose"
    static let usage = "com.guitaripod.tailscode.usage"
    static let quickAsk = "com.guitaripod.tailscode.ask"
    static let resume = "com.guitaripod.tailscode.resume"

    /// Takes away the Resume item that copies up to 2.0 left on the Home Screen. It never found
    /// room there, but it stands before Report a Bug and would take its place.
    static func retireResume() {
        let items = UIApplication.shared.shortcutItems ?? []
        guard items.contains(where: { $0.type == resume }) else { return }
        UIApplication.shared.shortcutItems = items.filter { $0.type != resume }
    }
}
