import AVFoundation
import AVKit
import CodingAgentKit
import MidgarCore
import Photos
import TailscodeCore
import UIKit

/// A video an agent named, at the size of the phone. Its name is the title the lock screen and
/// AirPlay show. A clip of a few seconds loops; a longer one opens where it was left, and the place
/// it is left at is kept.
@MainActor
enum NamedVideoTheatre {
    static func present(
        _ ready: NamedMediaStore.Ready, file: FileReference, profileID: String, from presenter: UIViewController
    ) {
        VideoTheatre.present(NamedVideoController(ready: ready, file: file, profileID: profileID), from: presenter)
    }
}

final class NamedVideoController: TheatreController {
    private let key: String
    private let duration: Double?
    private let looping: Bool
    private let keep = DownloadPill(.onPicture)
    private var fading: Task<Void, Never>?

    init(ready: NamedMediaStore.Ready, file: FileReference, profileID: String) {
        key = NamedMediaStore.key(file)
        duration = ready.duration
        looping = MediaLoop.loops(duration: ready.duration)
        let item = AVPlayerItem(url: ready.source)
        let title = AVMutableMetadataItem()
        title.identifier = .commonIdentifierTitle
        title.value = MediaTileReading.name(of: file) as NSString
        title.extendedLanguageTag = "und"
        item.externalMetadata = [title]
        super.init(item: item, loops: looping)
        if !looping, let start = MediaPlayhead.start(for: key) {
            player?.seek(to: CMTime(seconds: start, preferredTimescale: 600))
        }
        canStartPictureInPictureAutomaticallyFromInline = true
        keep.show(DownloadSubject(file, on: profileID, ready: ready))
    }

    /// The player has no place for a control of an app's own, so the pill stands over it under the
    /// volume, comes with a tap as the player's own do, and goes again unless something is under way.
    override func viewDidLoad() {
        super.viewDidLoad()
        keep.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(keep)
        NSLayoutConstraint.activate([
            keep.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -Theme.Spacing.l),
            keep.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 64),
        ])
        let tap = UITapGestureRecognizer(target: self, action: #selector(tapped))
        tap.cancelsTouchesInView = false
        tap.delegate = self
        view.addGestureRecognizer(tap)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        reveal()
    }

    @objc private func tapped() {
        if keep.alpha > 0, !keep.isEngaged { hide() } else { reveal() }
    }

    private func reveal() {
        fading?.cancel()
        UIView.animate(withDuration: 0.2) { self.keep.alpha = 1 }
        fading = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(4))
                guard let self, !Task.isCancelled else { return }
                if self.keep.isEngaged || self.player?.rate == 0 || UIAccessibility.isVoiceOverRunning
                    || self.keep.isHeld
                { continue }
                self.hide()
                return
            }
        }
    }

    private func hide() {
        fading?.cancel()
        UIView.animate(withDuration: 0.3) { self.keep.alpha = 0 }
    }

    override func finish() {
        keepPlace()
        super.finish()
    }

    private func keepPlace() {
        guard !looping, let player else { return }
        let seconds = CMTimeGetSeconds(player.currentTime())
        MediaPlayhead.keep(seconds, of: duration, for: key)
    }
}

extension NamedVideoController: UIGestureRecognizerDelegate {
    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
    ) -> Bool { true }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        !(touch.view?.isDescendant(of: keep) ?? false)
    }
}

/// A named file into the photo library, as the file the server has.
enum NamedMediaExport {
    static func saveVideoToPhotos(_ file: URL) async -> ImageExport.Outcome {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else { return .denied }
        let saved: Bool = await withCheckedContinuation { continuation in
            PHPhotoLibrary.shared().performChanges {
                PHAssetCreationRequest.forAsset().addResource(with: .video, fileURL: file, options: nil)
            } completionHandler: { success, _ in
                continuation.resume(returning: success)
            }
        }
        if !saved { MidgarLog.error("save video to photos failed for \(file.lastPathComponent)", category: .ui) }
        return saved ? .saved : .failed
    }
}
