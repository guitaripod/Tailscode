import BackgroundTasks
import MidgarCore
import TailscodeCore
import UIKit

/// The download on the system's own card, over the Dynamic Island and the Lock Screen, once the app is left behind.
/// The app runs on meanwhile, so that what came is put together at once. It is asked for as the app is left and not
/// before, because the system lays it over the page that already says all of it.
@MainActor
final class DeviceSetupTask {
    static let shared = DeviceSetupTask()
    private static let identifier = "com.guitaripod.tailscode.device-setup"
    private static let units: Int64 = 1000

    private var task: Any?
    private var isRegistered = false
    private var isAsked = false
    private var onStop: (@MainActor () -> Void)?
    /// Whether the card is still wanted by the time the system hands it over.
    private var isGoing = false

    private init() {
        NotificationCenter.default.addObserver(
            self, selector: #selector(appIsLeft), name: UIApplication.willResignActiveNotification, object: nil)
    }

    /// - Parameter stopped: the card was stopped, by the person or by the system.
    func begin(stopped: @escaping @MainActor () -> Void) {
        guard #available(iOS 26.0, *) else { return }
        onStop = stopped
        isGoing = true
        if !isRegistered {
            isRegistered = BGTaskScheduler.shared.register(forTaskWithIdentifier: Self.identifier, using: .main) { task in
                MainActor.assumeIsolated { Self.shared.take(task) }
            }
        }
    }

    @objc private func appIsLeft() {
        guard #available(iOS 26.0, *), isGoing, !isAsked else { return }
        let request = BGContinuedProcessingTaskRequest(
            identifier: Self.identifier, title: DeviceSetupWords.task, subtitle: DeviceImageGen.title)
        request.strategy = .fail
        do {
            try BGTaskScheduler.shared.submit(request)
            isAsked = true
        } catch {
            MidgarLog.info("device setup: no card, \(error)", category: .deviceImage)
        }
    }

    func show(_ setup: DeviceSetup) {
        guard #available(iOS 26.0, *), let task = task as? BGContinuedProcessingTask else { return }
        task.progress.completedUnitCount = Int64(setup.fraction * Double(Self.units))
        setup.measure().map { task.updateTitle(DeviceSetupWords.task, subtitle: $0) }
    }

    func end(well: Bool) {
        isGoing = false
        isAsked = false
        onStop = nil
        guard #available(iOS 26.0, *), let task = task as? BGContinuedProcessingTask else { return }
        if well { task.progress.completedUnitCount = Self.units }
        task.setTaskCompleted(success: well)
        self.task = nil
    }

    @available(iOS 26.0, *)
    private func take(_ task: BGTask) {
        guard isGoing, let task = task as? BGContinuedProcessingTask else { return task.setTaskCompleted(success: false) }
        self.task = task
        task.progress.totalUnitCount = Self.units
        task.expirationHandler = {
            DispatchQueue.main.async { MainThread.call { Self.shared.expired() } }
        }
    }

    private func expired() {
        let stopped = onStop
        end(well: false)
        stopped?()
    }
}
