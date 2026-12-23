import AppKit
import CodingAgentKit
import MidgarCore
import TailscodeCore
import TailscodeOnDevice

/// Hands the desk that tells turns in short the model inside this Mac, where Apple Intelligence is
/// on, and tells it whether any of the app's windows can be seen: a telling for a covered or
/// hidden app spends power on words nobody reads. The same model picks the Shipped commit a search
/// means when no model of the person's own can.
@MainActor
enum DeviceTeller {
    static func install() {
        ReplyStyleSource.set { chat in CleanBrief.current(chat: chat, surface: .regular) ?? "" }
        CleanDesk.shared.onOutcome = { MidgarLog.info($0, category: .chat) }
        NeuralGistDesk.shared.onOutcome = { MidgarLog.info($0, category: .chat) }
        let model = AppleGistModel(name: NeuralGistDeviceWords.appleIntelligence, place: NeuralGistDeviceWords.thisMac)
        model.setInFront(NSApp.occlusionState.contains(.visible))
        NeuralGistDesk.shared.useDevice(model)
        CleanDesk.shared.useDevice(model)
        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeOcclusionStateNotification, object: nil, queue: .main
        ) { _ in
            MainActor.assumeIsolated { model.setInFront(NSApp.occlusionState.contains(.visible)) }
        }
    }
}
