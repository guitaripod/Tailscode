import Foundation
import MediaAccessibility
import TailscodeCore

/// Keeps Core's faces told whether the person asked the system to dim flashing lights, now and
/// whenever they change it, so a transformation's silhouette brightens steadily for them instead
/// of strobing.
enum FlashingLights {
    /// Set once from the app's launch on the main thread and never read anywhere else.
    nonisolated(unsafe) private static var watch: NSObjectProtocol?

    static func follow() {
        FaceFlashes.dimmed = MADimFlashingLightsEnabled()
        guard watch == nil else { return }
        watch = NotificationCenter.default.addObserver(
            forName: kMADimFlashingLightsChangedNotification as Notification.Name, object: nil, queue: .main
        ) { _ in FaceFlashes.dimmed = MADimFlashingLightsEnabled() }
    }
}
