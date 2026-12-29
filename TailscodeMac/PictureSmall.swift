import AppKit
import CodingAgentKit
import TailscodeCore

/// Small copies of pictures, cut down by the server to a tile's size, for the feed, its line and the
/// viewer's filmstrip. They are kept apart from the transcript's own pictures, so a feed of three hundred
/// versions never pushes out the screenshot somebody is reading beside, and are bounded by count and by
/// what they weigh.
@MainActor
final class PictureSmall {
    static let shared = PictureSmall()
    /// Posted with the picture's key when its small copy landed, or when it is known to be gone.
    static let landed = Notification.Name("tailscode.mac.picture.small")
    static let keyInfo = "key"

    /// The longest side asked for: a tile of the feed on a retina display.
    nonisolated static let fit = 640
    /// The longest side of the copy a picture is drawn from where it leads a scene of the feed's story.
    nonisolated static let leadFit = 1_440
    private static let mostPictures = 320
    private static let mostBytes = 128 << 20

    private var held: [String: NSImage] = [:]
    private var order: [String] = []
    private var bytes = 0
    private var asked: Set<String> = []
    private var gone: Set<String> = []

    nonisolated static func key(_ file: FileReference, leads: Bool = false) -> String {
        (leads ? "lead:" : "small:") + (file.url ?? file.path ?? "")
    }

    /// The reference the small copy is asked for by, which a server that cuts none answers whole.
    nonisolated static func copy(of file: FileReference, leads: Bool = false) -> FileReference {
        ServerFile.preview(of: file, fit: leads ? leadFit : fit) ?? file
    }

    /// The small copy, or the preview the transcript holds of the same picture.
    func picture(_ file: FileReference, rows: [String] = [], leads: Bool = false) -> NSImage? {
        let key = Self.key(file, leads: leads)
        if let own = held[key] {
            order.removeAll { $0 == key }
            order.append(key)
            return own
        }
        return rows.lazy.compactMap { ImageStore.shared.entry(forKey: $0)?.preview }.first
    }

    func isGone(_ file: FileReference) -> Bool {
        gone.contains(Self.key(file)) || gone.contains(Self.key(file, leads: true))
    }

    /// Asks for the small copy, from this Mac's disk first, unless it is held, on its way or known to
    /// be gone. The whole picture's own bytes on disk do as well as the server's cut of it.
    func ask(_ file: FileReference, from backend: (any CodingAgentBackend)?, leads: Bool = false) {
        let key = Self.key(file, leads: leads)
        guard held[key] == nil, !asked.contains(key), !gone.contains(key) else { return }
        asked.insert(key)
        Task { [weak self] in
            let answer = await Self.load(file, from: backend, leads: leads)
            guard let self else { return }
            guard let picture = answer.picture else {
                guard answer.isGone else {
                    try? await Task.sleep(for: .seconds(4))
                    self.asked.remove(key)
                    return
                }
                self.asked.remove(key)
                self.gone.insert(key)
                self.tell(key)
                return
            }
            self.asked.remove(key)
            MediaMisses.hold(file)
            self.keep(picture, as: key)
        }
    }

    private struct Answer: @unchecked Sendable {
        var picture: NSImage?
        var isGone = false
    }

    nonisolated private static func load(
        _ file: FileReference, from backend: (any CodingAgentBackend)?, leads: Bool
    ) async -> Answer {
        let small = copy(of: file, leads: leads)
        let decode: @Sendable (Data) -> NSImage? = { decode($0, fit: leads ? leadFit : fit) }
        let kept = await Task.detached(priority: .utility) {
            Answer(picture: (ImageDisk.load(small) ?? ImageDisk.load(file)).flatMap(decode))
        }.value
        if kept.picture != nil { return kept }
        do {
            let data = try await PictureBytes.load(small, from: backend)
            return await Task.detached(priority: .utility) {
                ImageDisk.save(data, for: small)
                return Answer(picture: decode(data))
            }.value
        } catch {
            let isMissing = MediaMisses.isMissing(error)
            let older = await Task.detached(priority: .utility) {
                Answer(picture: ImageDisk.loadOlder(file).flatMap(decode), isGone: isMissing)
            }.value
            if older.picture == nil, isMissing { MediaMisses.note(file) }
            return older
        }
    }

    nonisolated private static func decode(_ data: Data, fit: Int) -> NSImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: fit,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary).map {
            NSImage(cgImage: $0, size: .zero)
        }
    }

    private func keep(_ picture: NSImage, as key: String) {
        bytes += Self.weight(picture) - (held[key].map(Self.weight) ?? 0)
        held[key] = picture
        order.removeAll { $0 == key }
        order.append(key)
        while order.count > Self.mostPictures || bytes > Self.mostBytes, order.count > 1 {
            bytes -= held.removeValue(forKey: order.removeFirst()).map(Self.weight) ?? 0
        }
        tell(key)
    }

    private static func weight(_ picture: NSImage) -> Int {
        Int(picture.size.width * picture.size.height) * 4
    }

    /// Gives the small copies back when the Mac is short of memory: each is one read of the disk away.
    func relieve() {
        held = [:]
        order = []
        bytes = 0
    }

    private func tell(_ key: String) {
        NotificationCenter.default.post(name: Self.landed, object: nil, userInfo: [Self.keyInfo: key])
    }
}

/// Draws a picture filling a rounded tile, or the quiet ground one waits on.
@MainActor
enum PictureTilePaint {
    static func draw(_ picture: NSImage?, in tile: NSRect, radius: CGFloat, ground: NSColor, alpha: CGFloat = 1) {
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSBezierPath(roundedRect: tile, xRadius: radius, yRadius: radius).addClip()
        guard let picture, picture.size.width > 0, picture.size.height > 0 else {
            ground.setFill()
            tile.fill()
            return
        }
        NSGraphicsContext.current?.imageInterpolation = .high
        let whole = PictureFlight.fill(
            aspect: picture.size.width / picture.size.height,
            frame: PictureFlight.Rect(x: tile.minX, y: tile.minY, width: tile.width, height: tile.height))
        picture.draw(
            in: NSRect(x: whole.x, y: whole.y, width: whole.width, height: whole.height), from: .zero,
            operation: .sourceOver, fraction: alpha, respectFlipped: true, hints: nil)
    }
}
