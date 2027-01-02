import TailscodeCore
import UIKit

/// Keeps the screen on under a Colosseum in front, when its style asks for that and the battery can
/// bear it. Every one that is open asks for itself, so closing one never puts the screen to sleep
/// under another, and the battery is only watched while one is.
@MainActor
final class ColosseumAwake: NSObject {
    /// Below this the screen is left to sleep unless the device is charging.
    private static let lowBattery: Float = 0.2
    private static var wanting: Set<UUID> = []
    private static var watching: Set<UUID> = []
    private static var wasMonitoring = false

    var keep = ColosseumStyleStore.current.keepAwake { didSet { settle() } }
    private var isUp = false
    private let id = UUID()

    deinit {
        let id = id
        Task { @MainActor in
            Self.want(id, false)
            Self.watch(id, false)
        }
    }

    func begin() {
        guard !isUp else { return }
        isUp = true
        Self.watch(id, true)
        for name in [UIDevice.batteryStateDidChangeNotification, UIDevice.batteryLevelDidChangeNotification] {
            NotificationCenter.default.addObserver(self, selector: #selector(batteryChanged), name: name, object: nil)
        }
        settle()
    }

    func end() {
        guard isUp else { return }
        isUp = false
        NotificationCenter.default.removeObserver(self)
        Self.watch(id, false)
        settle()
    }

    @objc nonisolated private func batteryChanged() {
        Task { @MainActor [weak self] in self?.settle() }
    }

    private func settle() { Self.want(id, isUp && wants) }

    private var wants: Bool {
        let device = UIDevice.current
        let isCharging = device.batteryState == .charging || device.batteryState == .full
        let isLow = device.batteryLevel >= 0 && device.batteryLevel < Self.lowBattery && !isCharging
        switch keep {
        case .always: return !isLow
        case .whileCharging: return isCharging
        case .never: return false
        }
    }

    /// Counts one more or one fewer that needs the screen on, for whatever else in the app does.
    static func want(_ id: UUID, _ wants: Bool) {
        let before = wanting.isEmpty
        if wants { wanting.insert(id) } else { wanting.remove(id) }
        guard before != wanting.isEmpty else { return }
        UIApplication.shared.isIdleTimerDisabled = !wanting.isEmpty
    }

    private static func watch(_ id: UUID, _ begins: Bool) {
        let before = watching.isEmpty
        if begins { watching.insert(id) } else { watching.remove(id) }
        guard before != watching.isEmpty else { return }
        if before { wasMonitoring = UIDevice.current.isBatteryMonitoringEnabled }
        UIDevice.current.isBatteryMonitoringEnabled = before || wasMonitoring
    }
}
