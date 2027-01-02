import MidgarCore
import UIKit

/// Gets the keys for a box that is written in while the system holds its window back.
///
/// The keyboard is drawn by the system, and not for a window that lies under a full-screen sheet of the system's
/// own. Such a sheet can be there without anything of it to be seen: on iPadOS 27.4 the one that offers a choice of
/// browser in Europe lay over two apps side by side, both answered every touch, the box went up for a keyboard and
/// no keys came. All an app is told of it is that its window is not active. Asking for the window to be brought
/// forward has the system put the sheet away, and the keys come by themselves.
@MainActor
final class KeyboardClaim {
    private static let shared = KeyboardClaim()

    /// How long a window may take to become active by itself, as it does where the app opens on a box to write in.
    private static let patience = DispatchTimeInterval.milliseconds(350)

    /// Listens for anybody beginning to write, for as long as the app runs.
    static func watch() { _ = shared }

    private init() {
        for name in [UITextView.textDidBeginEditingNotification, UITextField.textDidBeginEditingNotification] {
            NotificationCenter.default.addObserver(self, selector: #selector(begins), name: name, object: nil)
        }
    }

    @objc private func begins(_ note: Notification) {
        guard let box = note.object as? UIView, Self.isHeldBack(box) else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.patience) { [weak box] in
            guard let box, Self.isHeldBack(box), let session = box.window?.windowScene?.session else { return }
            MidgarLog.info("keyboard: the window is held back while it is written in, asking for it", category: .ui)
            UIApplication.shared.activateSceneSession(for: UISceneSessionActivationRequest(session: session)) { error in
                MidgarLog.error("keyboard: the window was not given: \(error.localizedDescription)", category: .ui)
            }
        }
    }

    /// Whether `box` has the cursor in a window that can be seen and is not active.
    private static func isHeldBack(_ box: UIView) -> Bool {
        box.isFirstResponder && holdsKeysBack(box.window?.windowScene?.activationState)
    }

    /// Whether the system draws no keyboard for a window in this state, though the person looks at it.
    static func holdsKeysBack(_ state: UIScene.ActivationState?) -> Bool { state == .foregroundInactive }
}
