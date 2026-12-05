import Foundation
import Testing
import UIKit

@testable import Tailscode

/// Low Power Mode and the thermal state reach the Agents board from whichever thread noticed them.
/// The board's main-actor observer used to run on that thread, which traps (Lifestream
/// 368e8cc74f794763, 1.85 on an iPhone 14 Pro Max).
@MainActor
struct WatchObserverTests {
    @Test(arguments: [Notification.Name.NSProcessInfoPowerStateDidChange, ProcessInfo.thermalStateDidChangeNotification])
    func aPowerOrHeatChangeHeardOffTheMainThreadDoesNotTrapTheBoard(_ name: Notification.Name) async {
        let board = WatchViewController(source: .demo(""), standalone: true)
        board.loadViewIfNeeded()
        await Task.detached { NotificationCenter.default.post(name: name, object: nil) }.value
        await Task { @MainActor in }.value
        #expect(board.isViewLoaded)
    }
}
