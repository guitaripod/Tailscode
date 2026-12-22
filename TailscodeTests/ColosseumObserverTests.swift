import Foundation
import Testing
import UIKit

@testable import Tailscode

/// Low Power Mode, the thermal state and the battery reach the Colosseum from whichever thread
/// noticed them. A main-actor observer that ran on that thread trapped (Lifestream 368e8cc74f794763,
/// 1.85 on an iPhone 14 Pro Max).
@MainActor
struct ColosseumObserverTests {
    @Test(arguments: [
        Notification.Name.NSProcessInfoPowerStateDidChange, ProcessInfo.thermalStateDidChangeNotification,
        UIDevice.batteryStateDidChangeNotification, UIDevice.batteryLevelDidChangeNotification,
    ])
    func aChangeHeardOffTheMainThreadDoesNotTrap(_ name: Notification.Name) async {
        let colosseum = ColosseumViewController(door: ColosseumDoor(nil, in: nil), standalone: true)
        colosseum.loadViewIfNeeded()
        colosseum.resume()
        await Task.detached { NotificationCenter.default.post(name: name, object: nil) }.value
        await Task { @MainActor in }.value
        #expect(colosseum.isViewLoaded)
        colosseum.suspend()
    }
}
