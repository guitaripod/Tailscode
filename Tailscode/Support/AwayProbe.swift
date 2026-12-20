#if DEBUG
    import MidgarCore
    import TailscodeCore
    import UIKit

    /// `TAILSCODE_AWAY_PROBE=<seconds>` keeps the app up that long once it goes to the background and
    /// rebuilds every row of an open chat two seconds in, the way a silent push or a stream catching
    /// up does, so a device test sees what the transcript draws while away: Metal Chat must log no
    /// `aurora: the GPU refused a frame` line, and every word must be back on return.
    @MainActor
    enum AwayProbe {
        private static var task = UIBackgroundTaskIdentifier.invalid
        private static var observer: NSObjectProtocol?

        static func armIfAsked() {
            guard let seconds = ProcessInfo.processInfo.environment["TAILSCODE_AWAY_PROBE"].flatMap(Double.init)
            else { return }
            observer = NotificationCenter.default.addObserver(
                forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main
            ) { _ in
                MainActor.assumeIsolated { away(seconds) }
            }
        }

        private static func away(_ seconds: Double) {
            task = UIApplication.shared.beginBackgroundTask(withName: "away-probe") {
                MainActor.assumeIsolated { end() }
            }
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(2))
                MidgarLog.info(
                    "away probe: rebuilding rows while away state=\(UIApplication.shared.applicationState.rawValue)",
                    category: .ui)
                NotificationCenter.default.post(name: ChatDensitySetting.didChange, object: nil)
                try? await Task.sleep(for: .seconds(seconds))
                end()
            }
        }

        private static func end() {
            guard task != .invalid else { return }
            UIApplication.shared.endBackgroundTask(task)
            task = .invalid
        }
    }
#endif
