import MidgarCore
import TailscodeCore
import UIKit

/// Goes on hearing from the machine for as long as iOS lets an app that has left the screen, and picks up
/// from there when it is back.
///
/// The machine never needed this phone to go on painting. What is lost by leaving is only hearing about it:
/// a picture takes a quarter of a minute and iOS gives about half of one, so most of them land, are written
/// here and are told of while the phone is already in a pocket. Of a render that outlives that `StudioAlarm`
/// or the card has iOS say when it should be here, a server on the same machine wakes the app when it is
/// (`TurnWaitCenter`), and it is followed again from where it is by the next look.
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

    /// The app is awake for as long as a machine owes it anything, whether it was sent from here or from a
    /// button on a notice in an app that never came to the front. What the device paints itself waits for
    /// the app to be in front, and nothing is heard of it before.
    private func restate() {
        let isOut = ImageGenQueue.shared.out.contains { !$0.endpoint.isDevice }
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

    /// A server that watched the machine for this phone woke the app: it hears what became of everything, and
    /// is kept up until it has, or for as long as such a wake is good for.
    func wakeAndHear() async {
        wake()
        for _ in 0..<40 {
            guard !ImageGenQueue.shared.out.isEmpty || ForgeRunner.shared.isRendering || ForgeStore.pending() != nil
            else { break }
            try? await Task.sleep(for: .milliseconds(500))
        }
        try? await Task.sleep(for: .seconds(1))
    }

    @objc private func cameForward() {
        isResting = false
        ImageStudio.resume()
        restate()
    }
}
