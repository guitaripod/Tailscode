import StoreKit
import TailscodeCore
import UIKit

/// The way to the App Store's own page for a person's subscriptions, where renewal is turned off: the system's sheet
/// over the app, or the store's page when there is no scene to hang it from or the sheet will not come.
@MainActor
enum ProSubscriptionDoor {
    static func open(from scene: UIWindowScene?) {
        guard let scene else {
            UIApplication.shared.open(ProPlans.manageURL)
            return
        }
        Task {
            do {
                try await AppStore.showManageSubscriptions(in: scene)
                await ProAccess.shared.refreshEntitlements()
            } catch {
                await UIApplication.shared.open(ProPlans.manageURL)
            }
        }
    }
}
