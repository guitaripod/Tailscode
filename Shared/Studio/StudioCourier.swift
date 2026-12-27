import AVFoundation
import ImageIO
import MidgarCore
import TailscodeCore
import UniformTypeIdentifiers

/// Brings a picture, or a frame of a clip, from anywhere in the app to the Studio.
///
/// The bytes are given a file of the Studio's own off the main thread, and a frame is read on this device
/// out of the clip it belongs to, so nothing is sent to the machine that renders until its own button is
/// pressed. Each client's half of this says how its Studio comes up.
enum StudioCourier {
    /// A picture's own bytes, as the lane of `errand` will hold them. Nil for bytes no render could start
    /// from.
    static func parcel(of data: Data, named name: String, for errand: StudioErrand) async -> StudioParcel? {
        guard let lane = errand.lane else { return nil }
        return await Task.detached(priority: .userInitiated) {
            StudioParcel.pack(data, named: name, for: lane)
        }.value
    }

    /// One frame of a clip: the one shown at `seconds`, or where the clip ends when it is nil.
    static func parcel(
        clip source: URL, named name: String, at seconds: Double? = nil, for errand: StudioErrand
    ) async -> StudioParcel? {
        guard let lane = errand.lane else { return nil }
        guard let still = await ClipStills.still(of: source, at: seconds) else {
            MidgarLog.error("studio: no frame of \(name) at \(seconds.map { "\($0)" } ?? "the end")", category: .ui)
            return nil
        }
        let frames = seconds == nil ? nil : await ClipStills.frames(of: source)
        let called = ClipFrames.name(of: name, at: seconds.map { frames?.start(at: $0) ?? $0 })
        return await Task.detached(priority: .userInitiated) {
            ClipStills.png(still.image).flatMap {
                StudioParcel.pack($0, named: called, for: lane)
            }
        }.value
    }
}

/// The frames of a clip as pictures, read where the clip is and at the size it has.
enum ClipStills {
    /// How far back the picture of a moment may be looked for when the moment itself has none.
    private static let slack = CMTime(seconds: 0.5, preferredTimescale: 600)

    /// How long a clip is and how fast it runs, or nil when it cannot be read.
    static func frames(of source: URL) async -> ClipFrames? {
        let asset = AVURLAsset(url: source)
        guard let track = try? await asset.loadTracks(withMediaType: .video).first,
            let (range, rate) = try? await track.load(.timeRange, .nominalFrameRate),
            range.duration.isNumeric
        else { return nil }
        return ClipFrames(duration: range.duration.seconds, rate: Double(rate))
    }

    static func still(of source: URL, at seconds: Double?) async -> (image: CGImage, seconds: Double)? {
        var moment = seconds
        if moment == nil { moment = await frames(of: source)?.last }
        guard let moment else { return nil }
        let reader = AVAssetImageGenerator(asset: AVURLAsset(url: source))
        reader.appliesPreferredTrackTransform = true
        reader.dynamicRangePolicy = .forceSDR
        reader.requestedTimeToleranceAfter = .zero
        let time = CMTime(seconds: moment, preferredTimescale: 60_000)
        for tolerance in [CMTime.zero, slack] {
            reader.requestedTimeToleranceBefore = tolerance
            if let read = try? await reader.image(at: time) { return (read.image, moment) }
        }
        return nil
    }

    static func png(_ image: CGImage) -> Data? {
        let written = NSMutableData()
        guard
            let page = CGImageDestinationCreateWithData(
                written, UTType.png.identifier as CFString, 1, nil)
        else { return nil }
        CGImageDestinationAddImage(page, image, nil)
        return CGImageDestinationFinalize(page) ? written as Data : nil
    }
}

/// The one attached clip a frame is being read out of. An attachment is held in memory and a clip is read
/// from a file, so it is given one, and the one before it goes.
enum AttachedClip {
    static func keep(_ data: Data, named name: String, mime: String) -> URL? {
        let folder = FileManager.default.temporaryDirectory.appending(path: "studio-clip", directoryHint: .isDirectory)
        try? FileManager.default.removeItem(at: folder)
        let stem = ((name as NSString).lastPathComponent as NSString).deletingPathExtension
        let ext = UTType(mimeType: mime)?.preferredFilenameExtension ?? "mp4"
        let file = folder.appending(path: "\(stem.isEmpty ? "clip" : stem).\(ext)")
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try data.write(to: file)
            return file
        } catch {
            return nil
        }
    }
}
