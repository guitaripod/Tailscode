import AVFoundation
import UIKit

/// The clip, playing where it was made.
///
/// A generated video is a few seconds long, so it loops rather than ending — `AVPlayerLooper` over
/// a queue player, which repeats without the black frame a seek-on-end leaves. The layer is the
/// view's own, so nothing has to be resized by hand when the stage changes shape between a
/// landscape render and a portrait one.
///
/// The system stops a player whose app leaves the screen and does not start it again, so the loop
/// is started again when the app comes back, unless the person had paused it.
@MainActor
final class ClipPlayerView: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }

    private var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    private var player: AVQueuePlayer?
    private var looper: AVPlayerLooper?
    private var sound: ClipAudio.Claim?
    private(set) var url: URL?

    /// Whether the clip is meant to be moving: what was asked, not what the player is doing at the
    /// moment, since the player waits for the session before it starts.
    private(set) var isPlaying = false

    /// Whether the clip is heard. LTX renders audio with the picture, so a clip that came back
    /// silent is a fact about the render rather than about the player — but a card that starts
    /// talking the moment a render lands is a card nobody wants on a train, so the loop begins
    /// muted and the sound is asked for.
    private(set) var isMuted = true

    /// Called when something else took the sound from a clip that was heard.
    var onSilenced: (() -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        playerLayer.videoGravity = .resizeAspect
        isUserInteractionEnabled = false
        let center = NotificationCenter.default
        center.addObserver(
            self, selector: #selector(comeBack), name: UIApplication.didBecomeActiveNotification,
            object: nil)
        center.addObserver(
            self, selector: #selector(fallSilent), name: UIApplication.didEnterBackgroundNotification,
            object: nil)
        center.addObserver(
            self, selector: #selector(interrupted), name: AVAudioSession.interruptionNotification,
            object: nil)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// Points the player at a clip. The same URL twice is left alone, because a stage that
    /// reconfigures on every frame off the socket would otherwise restart the clip a dozen times a
    /// second the moment it arrived.
    func show(_ url: URL) {
        guard url != self.url else { return }
        self.url = url
        let item = AVPlayerItem(url: url)
        let queue = AVQueuePlayer()
        queue.isMuted = isMuted
        queue.actionAtItemEnd = .advance
        looper = AVPlayerLooper(player: queue, templateItem: item)
        playerLayer.player = queue
        player = queue
        setPlaying(true)
    }

    func clear() {
        setPlaying(false)
        playerLayer.player = nil
        looper = nil
        player = nil
        url = nil
        sound = nil
    }

    func setPlaying(_ playing: Bool) {
        isPlaying = playing
        guard playing, player != nil else {
            player?.pause()
            sound?.pause()
            return
        }
        if !isMuted {
            sound = ClipAudio.claim()
            VideoTheatre.hush()
            NamedMediaStore.shared.stop()
        }
        ClipAudio.settled { [weak self] in
            guard let self, self.isPlaying else { return }
            self.player?.play()
        }
    }

    /// Back to the clip's first frame, going on as it was.
    func startOver() { player?.seek(to: .zero, toleranceBefore: .zero, toleranceAfter: .zero) }

    /// Where the clip is.
    var seconds: Double? {
        guard let time = player?.currentTime(), time.isNumeric else { return nil }
        return time.seconds
    }

    func togglePlaying() {
        setPlaying(!isPlaying)
    }

    /// The loop stops for the moment the sound is given back: the session cannot be let go of under a
    /// player that is running.
    func setMuted(_ muted: Bool) {
        guard muted != isMuted else { return }
        isMuted = muted
        player?.isMuted = muted
        if muted {
            player?.pause()
            sound = nil
        }
        if isPlaying { setPlaying(true) }
    }

    @objc private func comeBack() {
        if isPlaying { setPlaying(true) }
    }

    /// A clip nobody sees any more, or one whose sound a call or another app has just taken, goes
    /// on without: starting it again with sound would take the sound back from what the person has
    /// turned to since.
    @objc private func fallSilent() {
        guard !isMuted else { return }
        setMuted(true)
        onSilenced?()
    }

    @objc private nonisolated func interrupted(_ note: Notification) {
        let type = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
        guard type == AVAudioSession.InterruptionType.began.rawValue else { return }
        Task { @MainActor [weak self] in self?.fallSilent() }
    }
}

/// Playing a clip of the Studio at the size of the phone rather than the size of a card.
@MainActor
enum ClipTheatre {
    /// `onFinish` is told when the player is neither on the screen nor in a corner any more, so
    /// whatever was playing underneath can go back to what it was doing: two of one clip are heard
    /// as an echo, so the one below waits.
    static func present(
        _ url: URL, loops: Bool = false, from presenter: UIViewController,
        onFinish: (@MainActor @Sendable () -> Void)? = nil
    ) {
        VideoTheatre.present(
            TheatreController(item: AVPlayerItem(url: url), loops: loops, onFinish: onFinish),
            from: presenter)
    }
}
