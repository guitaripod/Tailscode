import AVFoundation
import AVKit
import UIKit

/// Opening a video at the size of the phone, from the Studio or from a chat. One is heard at a time: a
/// song of the chat stops for it, and so does a video that was still playing in a corner, which in turn
/// stands still for a song or a clip of the Studio.
@MainActor
enum VideoTheatre {
    /// The player that went small, held while it plays in Picture in Picture: the screen that
    /// presented it may be gone by the time the person asks for it back.
    private static var floating: TheatreController?

    static func present(_ controller: TheatreController, from presenter: UIViewController) {
        NamedMediaStore.shared.stop()
        if let floating { controller.replace(floating) }
        controller.home = presenter
        presenter.frontmostPresented.present(controller, animated: true) { controller.begin() }
    }

    /// Lets what somebody starts elsewhere in the app be heard alone.
    static func hush() { floating?.hush() }

    fileprivate static func keep(_ controller: TheatreController) { floating = controller }

    fileprivate static func release(_ controller: TheatreController) {
        if floating === controller { floating = nil }
    }
}

/// The system's own player: scrubbing, AirPlay, speed and the full-screen gesture are all things it
/// already has. What it adds is what a room of this app needs of a player (Crucible's lessons):
/// Picture in Picture, so a video keeps playing small while the person does something else, and
/// comes back from there at full size; a clip of a few seconds that loops like a picture that
/// moves; and an ending the room under it is told of, so a loop that was put aside for it goes on
/// only once this one is no longer heard.
class TheatreController: AVPlayerViewController, @preconcurrency AVPlayerViewControllerDelegate {
    fileprivate final weak var home: UIViewController?
    private final let asset: AVAsset
    private final var looper: AVPlayerLooper?
    private final var sound: ClipAudio.Claim?
    /// Whether the video has sound, and whether it stands still with it.
    private final var isHeard = false
    private final var isStill = false
    private final var following: NSKeyValueObservation?
    private final var inPicture = false
    private final var isOver = false
    private final var endings: [@MainActor @Sendable () -> Void] = []

    init(item: AVPlayerItem, loops: Bool, onFinish: (@MainActor @Sendable () -> Void)? = nil) {
        asset = item.asset
        super.init(nibName: nil, bundle: nil)
        if loops {
            let queue = AVQueuePlayer()
            looper = AVPlayerLooper(player: queue, templateItem: item)
            player = queue
        } else {
            player = AVPlayer(playerItem: item)
        }
        if let onFinish { endings = [onFinish] }
        allowsPictureInPicturePlayback = true
        delegate = self
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        guard isBeingDismissed, !inPicture else { return }
        finish()
    }

    /// Starts the video, which takes the phone's sound only when it has some of its own: a recording
    /// of a screen has none, and whoever opens it goes on hearing their music.
    fileprivate final func begin() {
        Task { [weak self, asset] in
            let tracks = try? await asset.loadTracks(withMediaType: .audio)
            guard let self, !self.isOver else { return }
            self.isHeard = tracks?.isEmpty != true
            self.sound = ClipAudio.claim(isHeard: self.isHeard)
            ClipAudio.settled { [weak self] in
                guard let self, !self.isOver else { return }
                self.player?.play()
                self.follow()
            }
        }
    }

    /// The system's own buttons stop it and start it again, here, in a corner and on the lock screen.
    private final func follow() {
        guard isHeard else { return }
        following = player?.observe(\.timeControlStatus) { [weak self] player, _ in
            let isStill = player.timeControlStatus == .paused
            DispatchQueue.main.async { MainThread.call { self?.moved(isStill: isStill) } }
        }
    }

    /// Asks for the sound anew when it goes on: a call, a dictation or a song may have had it since.
    private final func moved(isStill: Bool) {
        guard !isOver, isStill != self.isStill else { return }
        self.isStill = isStill
        guard !isStill else {
            sound?.pause()
            return
        }
        sound = ClipAudio.claim()
        NamedMediaStore.shared.stop()
    }

    fileprivate final func hush() {
        if isHeard { player?.pause() }
    }

    /// The video is neither on the screen nor in a corner any more.
    func finish() {
        isOver = true
        following = nil
        player?.pause()
        sound = nil
        VideoTheatre.release(self)
        let told = endings
        endings = []
        guard !told.isEmpty else { return }
        ClipAudio.settled { told.forEach { $0() } }
    }

    /// Takes the place of a video still playing in a corner. What waited for that one waits for
    /// this one now.
    fileprivate final func replace(_ other: TheatreController) {
        endings += other.endings
        other.endings = []
        other.finish()
    }

    func playerViewControllerShouldAutomaticallyDismissAtPictureInPictureStart(
        _ playerViewController: AVPlayerViewController
    ) -> Bool { true }

    func playerViewControllerWillStartPictureInPicture(_ playerViewController: AVPlayerViewController) {
        inPicture = true
        VideoTheatre.keep(self)
    }

    func playerViewControllerDidStopPictureInPicture(_ playerViewController: AVPlayerViewController) {
        inPicture = false
        guard presentingViewController == nil else { return }
        finish()
    }

    /// The person asked for the small player back: it opens full size again from the room it came
    /// from, or from whatever is in front when that room is gone.
    func playerViewController(
        _ playerViewController: AVPlayerViewController,
        restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completionHandler:
            @escaping (Bool) -> Void
    ) {
        let presenter =
            home.flatMap { $0.viewIfLoaded?.window == nil ? nil : $0 }
            ?? UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }
                .first?.rootViewController
        guard let presenter else {
            completionHandler(false)
            return
        }
        presenter.frontmostPresented.present(self, animated: true) { completionHandler(true) }
    }
}
