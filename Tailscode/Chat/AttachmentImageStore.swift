import CodingAgentKit
import ImageIO
import Synchronization
import TailscodeCore
import UIKit

/// Fetches and caches attachment images. A file's bytes live behind the server's
/// auth on a private tailnet, so they can only be pulled through the backend, while
/// a picture an answer names by its web address comes straight from its site —
/// and a chat scrolls, so the same thumbnail is asked for over and over.
@MainActor
final class AttachmentImageStore {
    static let shared = AttachmentImageStore()

    private let cache = NSCache<NSString, UIImage>()
    /// The bytes as they arrived, kept for saving and sharing: what the photo
    /// library should receive is the file the server has, not a re-encode of the
    /// downsampled bitmap a chat bubble displays.
    private let originals = NSCache<NSString, NSData>()
    private var inFlight: [String: Task<UIImage?, Never>] = [:]
    /// What a bubble or a strip actually draws: the picture cut down to the pixels its frame has,
    /// kept apart from `cache` because that one holds the full bitmap the viewer zooms into, and a
    /// viewer handed a thumbnail would zoom into a blur.
    private let thumbnails = NSCache<NSString, UIImage>()
    private var thumbnailsInFlight: [String: Task<UIImage?, Never>] = [:]
    private var originalsInFlight: [String: Task<Data?, Never>] = [:]
    private var previewsInFlight: [String: Task<Data?, Never>] = [:]
    /// The sizes a picture has been cut down to, by its key, so a picture can be handed to the
    /// name the server gives it with every size already made.
    private var madeBoxes: [String: Set<ThumbnailBox>] = [:]
    /// The pictures whose file the server no longer has, as far as this device has asked.
    private var gone: Set<String> = []

    private init() {
        thumbnails.countLimit = 160
        thumbnails.totalCostLimit = 48 * 1024 * 1024
        cache.countLimit = 60
        cache.totalCostLimit = 64 * 1024 * 1024
        originals.countLimit = 12
        originals.totalCostLimit = 48 * 1024 * 1024
    }

    func relieve() {
        cache.removeAllObjects()
        originals.removeAllObjects()
        thumbnails.removeAllObjects()
        madeBoxes.removeAll()
    }

    /// Gives a picture this device sent to the file the server named it as, bytes, bitmap and
    /// every thumbnail already made — so the server's row replacing the one drawn at the press
    /// shows the same picture in the same frame rather than a shimmer and a fetch of bytes this
    /// device already holds.
    func hand(_ data: Data, from sent: FileReference, to echoed: FileReference) {
        guard let from = Self.key(sent), let to = Self.key(echoed), from != to else { return }
        store(data, key: to)
        if let image = cache.object(forKey: from as NSString) { store(image, key: to) }
        for box in madeBoxes[from] ?? [] {
            guard
                let thumbnail = thumbnails.object(
                    forKey: Self.thumbnailKey(from, box) as NSString)
            else { continue }
            store(thumbnail: thumbnail, key: Self.thumbnailKey(to, box))
            madeBoxes[to, default: []].insert(box)
        }
    }

    func cached(_ file: FileReference) -> UIImage? {
        Self.key(file).flatMap { cache.object(forKey: $0 as NSString) }
    }

    func cachedData(_ file: FileReference) -> Data? {
        Self.key(file).flatMap { originals.object(forKey: $0 as NSString) } as Data?
    }

    /// The thumbnail already made for this picture at this size, so a scroll back is instant.
    func cachedThumbnail(_ file: FileReference, box: ThumbnailBox) -> UIImage? {
        Self.key(file).flatMap { thumbnails.object(forKey: Self.thumbnailKey($0, box) as NSString) }
    }

    /// The largest cut of a picture this device holds, whatever frame it was made for: what stands in
    /// for the whole one while that loads, and for good where its file is gone.
    func standIn(for file: FileReference) -> UIImage? {
        guard let key = Self.key(file) else { return nil }
        return (madeBoxes[key] ?? []).compactMap { thumbnails.object(forKey: Self.thumbnailKey(key, $0) as NSString) }
            .max { $0.size.width * $0.scale < $1.size.width * $1.scale }
    }

    /// Whether the server said the picture's file is not there any more.
    func isGone(_ file: FileReference) -> Bool { Self.key(file).map(gone.contains) ?? false }

    /// The picture cut down to its frame by ImageIO, off the main thread, from the bytes the caller
    /// already holds. The full bitmap is never made: a photo is read once at the size it is drawn.
    /// A caller that cannot get ImageIO to read the bytes still gets the full decode, so a format
    /// UIKit can show never turns into a failure card here.
    func thumbnail(for file: FileReference, data: Data, box: ThumbnailBox) async -> UIImage? {
        guard let key = Self.key(file) else { return nil }
        let thumbKey = Self.thumbnailKey(key, box)
        if let hit = thumbnails.object(forKey: thumbKey as NSString) { return hit }
        if let running = thumbnailsInFlight[thumbKey] { return await running.value }
        let task = Task<UIImage?, Never> { [weak self] in
            guard let made = await Self.thumbnail(from: data, box: box) else {
                WebPicture.refuse(file)
                return nil
            }
            self?.store(thumbnail: made, key: thumbKey)
            self?.madeBoxes[key, default: []].insert(box)
            MediaMisses.hold(file)
            return made
        }
        thumbnailsInFlight[thumbKey] = task
        let image = await task.value
        thumbnailsInFlight[thumbKey] = nil
        return image
    }

    /// The same, for bytes still on the server: fetched through the backend, kept as the
    /// originals the viewer and the export read, and never decoded at full size here.
    func thumbnail(
        for file: FileReference, box: ThumbnailBox, using backend: any CodingAgentBackend
    ) async -> UIImage? {
        guard let key = Self.key(file) else { return nil }
        if let hit = thumbnails.object(forKey: Self.thumbnailKey(key, box) as NSString) {
            return hit
        }
        let data: Data
        if let held = cachedData(file) {
            data = held
        } else if let preview = ServerFile.preview(of: file, fit: Self.fit(box)),
            let bytes = await previewBytes(preview, using: backend)
        {
            data = bytes
        } else {
            guard let fetched = await Self.fetch(file, using: backend) else { return nil }
            store(fetched, key: key)
            data = fetched
        }
        return await thumbnail(for: file, data: data, box: box)
    }

    /// The longest side a tile in `box` can need, with room for a picture cropped to fill it.
    private static func fit(_ box: ThumbnailBox) -> Int {
        Int((max(box.extent, box.limit) * box.scale * 1.25).rounded(.up))
    }

    /// A tile's copy of a picture, cut down by the server to the tile's size (`ServerFile.preview`):
    /// a fraction of the bytes on a phone's link, kept on disk so a chat opened again draws at once.
    /// The viewer and the export still read the whole file.
    private func previewBytes(_ preview: FileReference, using backend: any CodingAgentBackend) async
        -> Data?
    {
        guard let url = preview.url else { return nil }
        if let running = previewsInFlight[url] { return await running.value }
        let task = Task<Data?, Never> {
            if let kept = await PreviewDisk.read(url) { return kept }
            guard let fetched = await Self.fetch(preview, using: backend) else { return nil }
            await PreviewDisk.write(fetched, for: url)
            return fetched
        }
        previewsInFlight[url] = task
        let data = await task.value
        previewsInFlight[url] = nil
        return data
    }

    /// The picture as the file the server has, for whatever takes it out of the chat. A tile is drawn
    /// from a copy cut to its size, so the file is fetched here when this device does not hold it. A
    /// picture whose file is gone goes as the largest copy left of it; nil is one that could not be
    /// fetched now, which is never answered with the small copy.
    func whole(_ payload: ImagePayload, using backend: any CodingAgentBackend) async -> ImagePayload? {
        guard payload.data == nil, let file = payload.file else { return payload }
        if let data = await original(of: file, using: backend) {
            return ImagePayload(
                image: UIImage(data: data) ?? payload.image, data: data, filename: payload.filename, file: file)
        }
        if let full = cached(file) {
            return ImagePayload(image: full, data: nil, filename: payload.filename, file: file)
        }
        guard isGone(file) else { return nil }
        return ImagePayload(
            image: standIn(for: file) ?? payload.image, data: nil, filename: payload.filename, file: file)
    }

    private func original(of file: FileReference, using backend: any CodingAgentBackend) async -> Data? {
        if let held = cachedData(file) { return held }
        guard let key = Self.key(file) else { return nil }
        if let running = originalsInFlight[key] { return await running.value }
        let task = Task<Data?, Never> { await Self.fetch(file, using: backend) }
        originalsInFlight[key] = task
        let data = await task.value
        originalsInFlight[key] = nil
        if let data {
            store(data, key: key)
            gone.remove(key)
        }
        return data
    }

    /// Decoded off the main thread:
    /// a full-resolution photo costs tens of megabytes as a CGImage and stutters
    /// the first scroll past it.
    func image(for file: FileReference, using backend: any CodingAgentBackend) async -> UIImage? {
        guard let key = Self.key(file) else { return nil }
        if let hit = cache.object(forKey: key as NSString) { return hit }
        if let running = inFlight[key] { return await running.value }
        let task = Task<UIImage?, Never> { [weak self] in
            guard let data = await Self.fetch(file, using: backend) else { return nil }
            guard let image = await Self.decode(data) else {
                WebPicture.refuse(file)
                return nil
            }
            self?.store(image, key: key)
            self?.store(data, key: key)
            self?.gone.remove(key)
            MediaMisses.hold(file)
            return image
        }
        inFlight[key] = task
        let image = await task.value
        inFlight[key] = nil
        return image
    }

    func store(_ image: UIImage, for file: FileReference, data: Data? = nil) {
        guard let key = Self.key(file) else { return }
        store(image, key: key)
        if let data { store(data, key: key) }
    }

    private func store(_ image: UIImage, key: String) {
        let cost = Int(image.size.width * image.size.height * image.scale * image.scale * 4)
        cache.setObject(image, forKey: key as NSString, cost: cost)
    }

    /// Keeps the bytes a picture arrived as, for the viewer and the export, without a bitmap.
    func keep(_ data: Data, for file: FileReference) {
        guard let key = Self.key(file) else { return }
        store(data, key: key)
    }

    private func store(thumbnail: UIImage, key: String) {
        let cost = Int(thumbnail.size.width * thumbnail.size.height * thumbnail.scale * thumbnail.scale * 4)
        thumbnails.setObject(thumbnail, forKey: key as NSString, cost: cost)
    }

    private static func thumbnailKey(_ key: String, _ box: ThumbnailBox) -> String {
        "\(key)@\(box.pixelKey)"
    }

    private func store(_ data: Data, key: String) {
        originals.setObject(data as NSData, forKey: key as NSString, cost: data.count)
    }

    /// The bytes from the server or the web, or nil; a picture a reply named that is not there is
    /// noted, so it is drawn as one quiet line rather than an empty tile, unless this device already
    /// has it (`MediaMisses.hold`). One from the web is kept on disk whole, since no server cuts it
    /// down to a tile.
    private static func fetch(_ file: FileReference, using backend: any CodingAgentBackend) async -> Data? {
        let address = WebPicture.address(of: file)
        if let address, let kept = await PreviewDisk.read(address) { return kept }
        do {
            let data = try await PictureBytes.load(file, from: backend)
            if let address { await PreviewDisk.write(data, for: address) }
            return data
        } catch {
            if MediaMisses.isMissing(error) {
                if let key = key(file) { shared.gone.insert(key) }
                MediaMisses.note(file)
            }
            return nil
        }
    }

    private static func key(_ file: FileReference) -> String? {
        file.url ?? file.path
    }

    private nonisolated static func thumbnail(from data: Data, box: ThumbnailBox) async -> UIImage? {
        await Task.detached(priority: .userInitiated) {
            if let made = ImageThumbnail.make(from: data, box: box) { return made }
            guard let image = UIImage(data: data) else { return nil }
            return image.preparingForDisplay() ?? image
        }.value
    }

    private nonisolated static func decode(_ data: Data) async -> UIImage? {
        await Task.detached(priority: .userInitiated) {
            guard let image = UIImage(data: data) else { return nil }
            return image.preparingForDisplay() ?? image
        }.value
    }
}

extension FileReference {
    var isImage: Bool { (mime ?? "").hasPrefix("image/") }

    var displayName: String {
        filename ?? path.map { ($0 as NSString).lastPathComponent }
            ?? String(localized: "attachment")
    }
}

/// Tile-sized pictures, and whole ones from the web, kept in Caches by the address they were asked
/// for. A server's address carries the revision of the file it names, so a picture made again is a
/// new entry and never a stale one.
/// The system may empty Caches whenever it likes; a miss is only a fetch.
enum PreviewDisk {
    private static let folder = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("picture-previews", isDirectory: true)
    private static let keep: TimeInterval = 14 * 86_400

    static func read(_ address: String) async -> Data? {
        await Task.detached(priority: .userInitiated) {
            let kept = try? Data(contentsOf: file(address), options: .mappedIfSafe)
            if kept != nil { CacheDiet.touch(file(address)) }
            return kept
        }.value
    }

    static func write(_ data: Data, for address: String) async {
        await Task.detached(priority: .utility) {
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try? data.write(to: file(address), options: .atomic)
            if isPruneDue(after: data.count) { CacheDiet.prune(folder, keep: keep, cap: cap) }
        }.value
    }

    private static func file(_ address: String) -> URL {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in address.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x100_0000_01b3
        }
        return folder.appendingPathComponent(String(hash, radix: 16))
    }

    /// Whether pictures not drawn for two weeks, and then the least recently drawn past `cap`, are
    /// to go now: at a launch's first write and again after every `pace` bytes, so a launch that
    /// lasts for days holds to the cap too.
    private static func isPruneDue(after bytes: Int) -> Bool {
        written.withLock { count in
            count += bytes
            guard count >= pace else { return false }
            count = 0
            return true
        }
    }

    private static let pace = 16 << 20
    private static let written = Mutex(pace)

    /// The most the folder holds: a few hundred chats' pictures at tile size.
    private static let cap = 96 << 20
}
