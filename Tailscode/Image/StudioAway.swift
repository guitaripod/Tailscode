import MidgarCore
import TailscodeCore
import UIKit

/// Goes on hearing from the machine for as long as iOS lets an app that has left the screen, and picks up
/// from there when it is back.
///
/// The machine never needed this phone to go on painting. What is lost by leaving is only hearing about it:
/// a picture takes a quarter of a minute and iOS gives about half of one, so most of them land, are written
/// here and are told of while the phone is already in a pocket. Of a render that outlives that `StudioAlarm`
/// has iOS say when it should be here, and it is followed again from where it is by the next look.
@MainActor
final class StudioAway: NSObject {
    static let shared = StudioAway()

    private var hold = UIBackgroundTaskIdentifier.invalid
    /// Whether the pictures still out are nobody's to hear about until the app is run again.
    private(set) var isResting = false
    private var started = false

    func start() {
        guard !started else { return }
        started = true
        let keeper = BackgroundTaskLockGuard(application: .shared)
        ImageGenQueue.shared.stayAwake {
            let hold = keeper.holdAwake(reason: "StudioAway.stop")
            return { hold?.release() }
        }
        ImageGenQueue.shared.watch { [weak self] event in
            switch event {
            case .progressed, .sketched: return
            case .moved, .landed, .failed, .removed: break
            }
            DispatchQueue.main.async { [weak self] in
                MainThread.call { self?.restate() }
            }
        }
        NotificationCenter.default.addObserver(
            self, selector: #selector(cameForward), name: UIApplication.didBecomeActiveNotification,
            object: nil)
        ImageStudio.resume()
        restate()
    }

    /// The app is awake for as long as anything is out, whether it was sent from here or from a button on
    /// a notice in an app that never came to the front.
    private func restate() {
        let isOut = !ImageGenQueue.shared.out.isEmpty
        if isOut, hold == .invalid, !isResting { take() }
        if !isOut { release() }
    }

    private func take() {
        hold = UIApplication.shared.beginBackgroundTask(withName: "StudioAway.hear") { [weak self] in
            MainThread.call { self?.rest() }
        }
    }

    private func release() {
        guard hold != .invalid else { return }
        UIApplication.shared.endBackgroundTask(hold)
        hold = .invalid
    }

    /// The time is up. The sockets are closed rather than left to a machine that would go on writing to a
    /// phone that is not reading.
    private func rest() {
        StudioAlarm.shared.follow()
        isResting = true
        MidgarLog.info(
            "studio: resting with \(ImageGenQueue.shared.out.count) picture(s) out", category: .lifecycle)
        ImageGenQueue.shared.rest()
        release()
    }

    /// Somebody pressed a button on a notice, for which iOS runs the app without bringing it forward and
    /// gives it half a minute, as it did when the app was left.
    func wake() {
        guard UIApplication.shared.applicationState == .background else { return }
        release()
        cameForward()
        ForgeRunner.shared.wake()
    }

    @objc private func cameForward() {
        isResting = false
        ImageStudio.resume()
        restate()
    }
}
