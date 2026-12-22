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
        _ ready: NamedMediaStore.Ready, file: FileReference, from presenter: UIViewController
    ) {
        VideoTheatre.present(NamedVideoController(ready: ready, file: file), from: presenter)
    }
}

final class NamedVideoController: TheatreController {
    private let key: String
    private let duration: Double?
    private let looping: Bool

    init(ready: NamedMediaStore.Ready, file: FileReference) {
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
