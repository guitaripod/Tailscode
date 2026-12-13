import AVFoundation
import AVKit
import MidgarCore
import UIKit

/// A short looping clip that floats in Picture-in-Picture over Settings, so the person sees which
/// switch to flip while they flip it.
///
/// The clip starts before the app leaves: once the system window is up, `action` opens Settings or
/// Tailscale, and the window stays over whichever app comes to the front. Coming back to Tailscode
/// stops it. Where Picture-in-Picture cannot start, the action runs at once, as it always did.
@MainActor
final class SettingsHandoff: NSObject, @preconcurrency AVPictureInPictureControllerDelegate {
    enum Clip: String {
        case localNetwork = "handoff-local-network"
        case tailscale = "handoff-tailscale"

        fileprivate var url: URL? {
            Bundle.main.url(forResource: rawValue, withExtension: "mp4", subdirectory: "Handoff")
        }
    }

    private static var current: SettingsHandoff?

    private let action: () -> Void
    private let host: UIView
    private let layer = AVPlayerLayer()
    private let queue = AVQueuePlayer()
    private var looper: AVPlayerLooper?
    private var controller: AVPictureInPictureController?
    private var possibleObservation: NSKeyValueObservation?
    private var returnObserver: NSObjectProtocol?
    private var started = false
    private var handedOff = false
    private var finished = false

    private init(action: @escaping () -> Void, host: UIView) {
        self.action = action
        self.host = host
        super.init()
    }

    static func run(_ clip: Clip, from presenter: UIViewController, then action: @escaping () -> Void) {
        guard current == nil, presenter.view.window != nil,
              AVPictureInPictureController.isPictureInPictureSupported(),
              let url = clip.url
        else {
            action()
            return
        }
        let host = UIView(frame: presenter.view.bounds)
        host.isUserInteractionEnabled = false
        presenter.view.insertSubview(host, at: 0)
        let handoff = SettingsHandoff(action: action, host: host)
        current = handoff
        handoff.start(url)
    }

    static func openAppSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url)
    }

    private func start(_ url: URL) {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .moviePlayback)
        try? session.setActive(true)

        queue.isMuted = true
        looper = AVPlayerLooper(player: queue, templateItem: AVPlayerItem(url: url))
        layer.player = queue
        layer.videoGravity = .resizeAspect
        layer.frame = host.bounds
        host.layer.addSublayer(layer)

        returnObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.finish() }
        }

        guard let controller = AVPictureInPictureController(playerLayer: layer) else {
            handOff()
            finish()
            return
        }
        controller.delegate = self
        self.controller = controller
        possibleObservation = controller.observe(\.isPictureInPicturePossible, options: [.new]) { [weak self] controller, _ in
            guard controller.isPictureInPicturePossible else { return }
            Task { @MainActor in self?.startWindow() }
        }
        queue.play()
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(2.5))
            self?.handOff()
        }
    }

    private func startWindow() {
        guard !started, !handedOff, !finished, let controller, controller.isPictureInPicturePossible else { return }
        started = true
        controller.startPictureInPicture()
    }

    private func handOff() {
        guard !handedOff, !finished else { return }
        handedOff = true
        action()
    }

    private func finish() {
        guard !finished else { return }
        finished = true
        possibleObservation = nil
        controller?.stopPictureInPicture()
        controller = nil
        queue.pause()
        queue.removeAllItems()
        looper = nil
        layer.player = nil
        layer.removeFromSuperlayer()
        host.removeFromSuperview()
        if let returnObserver {
            NotificationCenter.default.removeObserver(returnObserver)
        }
        returnObserver = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        Self.current = nil
    }

    func pictureInPictureControllerDidStartPictureInPicture(_ controller: AVPictureInPictureController) {
        handOff()
    }

    func pictureInPictureControllerDidStopPictureInPicture(_ controller: AVPictureInPictureController) {
        finish()
    }

    func pictureInPictureController(
        _ controller: AVPictureInPictureController, failedToStartPictureInPictureWithError error: Error
    ) {
        MidgarLog.info("settings handoff: picture in picture did not start: \(error.localizedDescription)", category: .ui)
        handOff()
        finish()
    }
}
