import UIKit

/// What a window keeps when it is put away, and what it does when a screen over it goes.
extension AppCoordinator {
    /// What iPadOS keeps for this window when it puts it away: the conversation it was showing,
    /// so a window the system brings back opens on that chat rather than on Home. Each window of
    /// an iPad is its own place, and one showing a conversation is expected to be found showing it
    /// again; the phone launches to Home by design and keeps nothing.
    func restorationActivity() -> NSUserActivity? {
        guard showingMain,
            let workspace = window.rootViewController as? WorkspaceSplitViewController,
            let id = workspace.openConversationID,
            let url = SceneRouting.sessionURL(id)
        else { return nil }
        return SceneRouting.activity(for: url)
    }
}

extension AppCoordinator: UIAdaptivePresentationControllerDelegate {
    func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
        reconcileRoot()
    }
}
