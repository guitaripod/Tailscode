import Foundation
import ImageIO
import TailscodeCore

/// The pictures the machine keeps, as this device sees them.
///
/// One per machine: the listing, what the head of each file said, the small copies the shelf draws
/// and the originals the stage and a save need. Everything here is a copy of something the server
/// holds, so it lives in the caches directory through Core's `ImageGenLibraryCache` and is read from
/// disk before the network — the second opening costs nothing, and a machine that is asleep still
/// has a shelf, marked as of when it was last true. Decoding is always off the main actor and always
/// to the size a tile is drawn at, so a folder of hundreds of full renders is a bounded amount of
/// memory and never a scroll that waits on a megapixel decode.
@MainActor
final class ImageLibrary {
    enum State: Equatable {
        case idle
        case loading
        case loaded
        case failed(String)
    }

    let endpoint: ImageGenEndpoint
    private(set) var items: [ImageGenLibraryItem] = []
    private(set) var state: State = .idle
    private(set) var freshAt: Date?
    private(set) var rememberedAt: Date?
    var onChange: ((_ item: String?) -> Void)?

    private let client: ImageGenClient
    private let cache: ImageGenLibraryCache
    private var facts: [String: ImageGenLibraryFacts] = [:]
    /// Pictures with nothing filed beside them, so their files are not asked for again.
    private var noFacts: Set<String> = []
    private var originalURLs: [String: URL] = [:]
    private var thumbnailURLs: [String: URL] = [:]
    private var describing: [String: Task<ImageGenLibraryFacts?, Never>] = [:]
    private let thumbnails = NSCache<NSString, StudioImage>()
    private var thumbnailLoads: [String: ThumbnailLoad] = [:]
    private var originalLoads: [String: Task<Result<Data, ImageGenLibraryFailure>, Never>] = [:]
    private var refreshing: Task<Void, Never>?

    /// A tile's picture on its way, and how many are waiting for it.
    private struct ThumbnailLoad {
        let id = UUID()
        let task: Task<CGImage?, Never>
        var waiting = 1
    }

    private static let thumbnailFormat: ImageGenFileKind = .webp
    nonisolated static let tileSide = StudioPlatform.tileSide

    init(endpoint: ImageGenEndpoint) {
        self.endpoint = endpoint
        client = ImageGenClient(endpoint: endpoint)
        cache = ImageGenLibraryCache(endpoint: endpoint)
        thumbnails.countLimit = 240
        thumbnails.totalCostLimit = StudioPlatform.tileBytes
        if let remembered = cache.listing() {
            items = remembered.items
            rememberedAt = remembered.at
            state = .loaded
            readFacts()
        }
    }

    /// Reads what is filed beside every picture of the remembered listing, away from the main thread: a
    /// shelf asks after all of them the moment it is drawn, and each is a file of its own.
    private func readFacts() {
        let items = self.items
        let cache = self.cache
        Task { [weak self] in
            let read = await Task.detached(priority: .userInitiated) {
                items.reduce(into: [String: ImageGenLibraryFacts]()) { $0[$1.id] = cache.facts($1) }
            }.value
            guard let self else { return }
            self.facts.merge(read) { held, _ in held }
            self.noFacts.formUnion(items.lazy.map(\.id).filter { self.facts[$0] == nil })
            self.onChange?(nil)
        }
    }

    var machine: String { endpoint.shortName }

    var isEmpty: Bool { items.isEmpty }

    /// The count and, when the listing is a remembered one rather than the machine's answer just
    /// now, when it was last true — or the one sentence that says why there is no listing.
    var line: String {
        if case .failed(let reason) = state, items.isEmpty { return reason }
        return ImageGenLibraryWords.line(
            count: items.count, staleSince: freshAt == nil ? rememberedAt : nil)
    }

    /// Why the machine cannot list what it made, said once, while the shelf still shows the
    /// session's own pictures.
    var failure: String? {
        if case .failed(let reason) = state { return reason }
        return nil
    }

    func item(named id: String) -> ImageGenLibraryItem? {
        items.first { $0.id == id }
    }

    /// Asks the machine for its listing. One ask at a time; a second call while one is out joins it
    /// rather than racing it.
    func refresh() {
        guard refreshing == nil else { return }
        if items.isEmpty { state = .loading }
        onChange?(nil)
        let client = self.client
        refreshing = Task { [weak self] in
            let result = await client.listOutputs()
            guard let self else { return }
            self.refreshing = nil
            switch result {
            case .success(let listed):
                self.items = listed
                self.freshAt = Date()
                self.rememberedAt = nil
                self.state = .loaded
                self.noFacts.removeAll()
                self.cache.store(listing: listed)
            case .failure(let failure):
                self.state = .failed(failure.reason(machine: self.machine))
            }
            self.onChange?(nil)
        }
    }

    func cancel() {
        refreshing?.cancel()
        refreshing = nil
        for load in thumbnailLoads.values { load.task.cancel() }
        thumbnailLoads = [:]
    }

    /// What is known about one picture already, which is all a tile asks: a shelf wants every one of
    /// them on each reload, and is told when more has been read.
    func known(of item: ImageGenLibraryItem) -> ImageGenLibraryFacts? { facts[item.id] }

    /// What is known about one picture, from memory, then disk. Nil until `describe` has landed —
    /// and nil is remembered too, because a picture with nothing filed beside it has no fact file to
    /// read until the machine is asked.
    func facts(of item: ImageGenLibraryItem) -> ImageGenLibraryFacts? {
        if let held = facts[item.id] { return held }
        guard !noFacts.contains(item.id) else { return nil }
        guard let stored = cache.facts(item) else {
            noFacts.insert(item.id)
            return nil
        }
        facts[item.id] = stored
        return stored
    }

    /// Reads the head of the file once, and says so when it lands. A tile that was drawn before what is
    /// filed here was read hears of that too.
    func describe(_ item: ImageGenLibraryItem) {
        guard known(of: item) == nil else { return }
        guard facts(of: item) == nil else {
            onChange?(item.id)
            return
        }
        Task { [weak self] in _ = await self?.learn(item) }
    }

    /// The same for somebody who cannot go on without them: what the file says about itself, or nil
    /// when the machine did not answer.
    func learn(_ item: ImageGenLibraryItem) async -> ImageGenLibraryFacts? {
        if let held = facts(of: item) { return held }
        if let running = describing[item.id] { return await running.value }
        let client = self.client
        let load = Task<ImageGenLibraryFacts?, Never> { await client.describe(item) }
        describing[item.id] = load
        let learned = await load.value
        guard describing.removeValue(forKey: item.id) != nil, let learned else { return learned }
        facts[item.id] = learned
        noFacts.remove(item.id)
        cache.store(learned, for: item)
        onChange?(item.id)
        return learned
    }

    func cachedThumbnail(of item: ImageGenLibraryItem) -> StudioImage? {
        thumbnails.object(forKey: item.id as NSString)
    }

    /// Where a picture's kept bytes live. The cache makes the folder on every ask and a shelf asks
    /// for the same tile's files on every reload, so each picture's answer is kept once.
    private func originalURL(of item: ImageGenLibraryItem) -> URL {
        if let held = originalURLs[item.id] { return held }
        let url = cache.originalURL(item)
        originalURLs[item.id] = url
        return url
    }

    private func thumbnailURL(of item: ImageGenLibraryItem) -> URL {
        if let held = thumbnailURLs[item.id] { return held }
        let url = cache.thumbnailURL(item, format: Self.thumbnailFormat)
        thumbnailURLs[item.id] = url
        return url
    }

    /// A tile's picture: memory, then the disk copy, then the machine's re-encoded preview —
    /// decoded small, because a shelf of full renders is a shelf nothing can scroll.
    func thumbnail(of item: ImageGenLibraryItem) async -> StudioImage? {
        if let held = cachedThumbnail(of: item) { return held }
        if let running = thumbnailLoads[item.id] {
            thumbnailLoads[item.id]?.waiting += 1
            let drawn = await running.task.value
            return cachedThumbnail(of: item) ?? drawn.map(StudioImage.drawn)
        }
        let client = self.client
        let cache = self.cache
        let file = thumbnailURL(of: item)
        let format = Self.thumbnailFormat
        let load = Task.detached(priority: .userInitiated) { () -> CGImage? in
            guard !Task.isCancelled else { return nil }
            if let stored = cache.read(file) { return Self.downsample(stored, longestSide: Self.tileSide) }
            guard let fetched = await client.thumbnail(item, format: format) else { return nil }
            try? fetched.write(to: file, options: .atomic)
            return Self.downsample(fetched, longestSide: Self.tileSide)
        }
        let mine = ThumbnailLoad(task: load)
        thumbnailLoads[item.id] = mine
        let drawn = await load.value
        if thumbnailLoads[item.id]?.id == mine.id { thumbnailLoads[item.id] = nil }
        guard let drawn else { return nil }
        if let held = cachedThumbnail(of: item) { return held }
        let image = StudioImage.drawn(drawn)
        thumbnails.setObject(image, forKey: item.id as NSString, cost: drawn.width * drawn.height * 4)
        return image
    }

    /// One of those waiting for a tile's picture no longer wants it. The last to leave stops it, so a shelf
    /// that is flung past a hundred pictures asks the machine for the ones it comes to rest on.
    func abandon(_ item: ImageGenLibraryItem) {
        guard let load = thumbnailLoads[item.id] else { return }
        guard load.waiting <= 1 else {
            thumbnailLoads[item.id]?.waiting -= 1
            return
        }
        load.task.cancel()
        thumbnailLoads[item.id] = nil
    }

    /// The bytes as the machine wrote them, kept on disk once fetched so a save, a share, a drag
    /// and the stage all read one copy.
    func original(of item: ImageGenLibraryItem) async -> Data? {
        try? await bring(item).get()
    }

    /// The same, saying why when they could not be had: the machine was not answering, or it was and
    /// no longer has the file.
    func bring(_ item: ImageGenLibraryItem) async -> Result<Data, ImageGenLibraryFailure> {
        if let running = originalLoads[item.id] { return await running.value }
        let file = originalURL(of: item)
        let client = self.client
        let cache = self.cache
        let load = Task.detached(priority: .userInitiated) { () -> Result<Data, ImageGenLibraryFailure> in
            if let stored = cache.read(file) { return .success(stored) }
            do {
                let data = try await client.original(item)
                try? data.write(to: file, options: .atomic)
                return .success(data)
            } catch ImageGenFailure.refused(let reason) {
                return .failure(.refused(reason))
            } catch {
                return .failure(.unreachable)
            }
        }
        originalLoads[item.id] = load
        let result = await load.value
        originalLoads[item.id] = nil
        return result
    }

    /// Where the original lives on disk once fetched, which is the path a reference is named by.
    func originalPath(of item: ImageGenLibraryItem) -> String? {
        cache.path(originalURL(of: item))
    }

    func thumbnailPath(of item: ImageGenLibraryItem) -> String? {
        cache.path(thumbnailURL(of: item))
    }

    /// One decode to a bounded size, whatever the file's own. `kCGImageSourceShouldCacheImmediately`
    /// makes the work happen here rather than at the first draw on the main thread.
    nonisolated static func downsample(_ data: Data, longestSide: CGFloat) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: longestSide,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }
}
