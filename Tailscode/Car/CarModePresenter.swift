import MidgarCore
import UIKit

/// Where car mode opens from: over whatever is on top of the window, full screen, once.
@MainActor
enum CarModePresenter {
    static let symbol = "car.fill"

    /// Car mode is the phone's: a tablet is not propped on a dashboard.
    static var isAvailable: Bool { UIDevice.current.userInterfaceIdiom == .phone }

    static func present(from presenter: UIViewController) {
        var top = presenter.view.window?.rootViewController ?? presenter
        while let next = top.presentedViewController, !next.isBeingDismissed { top = next }
        guard !(top is CarModeViewController), !top.isBeingDismissed else { return }
        Theme.Haptics.tap()
        MidgarLog.info("car mode presented", category: .ui)
        top.present(CarModeViewController(), animated: true)
    }

    static func presentInKeyWindow() {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let window = scenes.first { $0.activationState == .foregroundActive }?.keyWindow ?? scenes.first?.keyWindow
        guard let root = window?.rootViewController else { return }
        present(from: root)
    }
}
