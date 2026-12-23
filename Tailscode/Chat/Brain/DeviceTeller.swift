import CodingAgentKit
import MidgarCore
import TailscodeCore
import TailscodeOnDevice
import UIKit

/// Hands the desk that tells turns in short the model inside this phone or iPad, where Apple
/// Intelligence is on, and tells it whether the app is in front: the model writes only while it
/// is, since a telling from behind spends power on a screen nobody is looking at. The same model
/// picks the Shipped commit a search means when no model of the person's own can.
@MainActor
enum DeviceTeller {
    static func install() {
        let surface: CleanSurface = UIDevice.current.userInterfaceIdiom == .phone ? .small : .regular
        ReplyStyleSource.set { chat in CleanBrief.current(chat: chat, surface: surface) ?? "" }
        CleanDesk.shared.onOutcome = { MidgarLog.info($0, category: .chat) }
        NeuralGistDesk.shared.onOutcome = { MidgarLog.info($0, category: .chat) }
        guard #available(iOS 26.0, *) else { return }
        let place =
            UIDevice.current.userInterfaceIdiom == .pad ? NeuralGistDeviceWords.thisIPad : NeuralGistDeviceWords.thisIPhone
        let model = AppleGistModel(name: NeuralGistDeviceWords.appleIntelligence, place: place)
        model.setInFront(UIApplication.shared.applicationState == .active)
        NeuralGistDesk.shared.useDevice(model)
        CleanDesk.shared.useDevice(model)
        let center = NotificationCenter.default
        center.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { _ in
            model.setInFront(true)
        }
        center.addObserver(forName: UIApplication.willResignActiveNotification, object: nil, queue: .main) { _ in
            model.setInFront(false)
        }
    }
}
