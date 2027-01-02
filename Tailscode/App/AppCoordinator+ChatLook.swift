import TailscodeCore
import UIKit

extension AppCoordinator {
    /// A newcomer whose first machine just connected chooses how the chat list looks before they see
    /// it, in the same run of steps; everybody else goes straight in.
    func offerChatLook() {
        guard ChatLookOffer.isDue(holding: ConnectionController.shared.profiles), !ConnectionController.shared.isDemoMode,
            let nav = window.rootViewController as? UINavigationController
        else { return route(animated: true) }
        let push = {
            guard !(nav.topViewController is ChatLookStepViewController) else { return }
            let step = ChatLookStepViewController()
            step.onFinished = { [weak self] in self?.route(animated: true) }
            nav.pushViewController(step, animated: true)
        }
        guard nav.presentedViewController != nil else { return push() }
        nav.dismiss(animated: true, completion: push)
    }

    #if DEBUG
        /// Opens Settings at a page on launch, so each page can be screenshotted
        /// without driving touches.
        /// `TAILSCODE_SETTINGS_SECTION=<page>` opens Settings on a page. Five slugs name a screen
        /// one press past a page, because a picture of it should not need a finger:
        /// `live-activity`, `theme`, `ears`, `quota-unit` and `chat-list`.
        func openSettingsForDebug(slug: String) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
                let deeper: (page: SettingsViewController.Page, screen: UIViewController)?
                switch slug {
                case "live-activity": deeper = (.notifications, LiveActivityLookViewController())
                case "theme": deeper = (.appearance, ThemePickerViewController())
                case "ears": deeper = (.chat, DictationEarsViewController())
                case "quota-unit": deeper = (.appearance, QuotaUnitViewController())
                case "chat-list": deeper = (.appearance, ChatListSettingsViewController())
                default: deeper = nil
                }
                guard let deeper else {
                    self?.openSettings(page: SettingsViewController.Page(slug: slug))
                    return
                }
                self?.openSettings(page: deeper.page)
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
                    let presenter = self?.home?.navigationController ?? self?.home
                    guard
                        let nav = SettingsViewController.root(in: presenter?.presentedViewController)?
                            .deepestNavigation
                    else { return }
                    nav.pushViewController(deeper.screen, animated: false)
                }
            }
        }

        /// `TAILSCODE_CHAT_LOOK_STEP=1` shows a newcomer's choice of look over whatever the app opened on.
        func openChatLookStepForDebug() {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
                let step = ChatLookStepViewController()
                step.onFinished = { [weak self] in self?.window.rootViewController?.dismiss(animated: true) }
                let nav = UINavigationController(rootViewController: step)
                nav.modalPresentationStyle = .fullScreen
                self?.window.rootViewController?.present(nav, animated: false)
            }
        }
    #endif
}
