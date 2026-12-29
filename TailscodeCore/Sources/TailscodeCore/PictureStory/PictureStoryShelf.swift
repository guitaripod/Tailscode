import Foundation

/// What was told of the pictures of turns, kept in Caches so a page opened again is there at once and
/// no model is asked for the same words twice. One small file a turn, holding the scenes' words and
/// which pictures they stand for, and nothing of the transcript. A stretch is given back only while
/// the pictures it was told of are still the ones it names. `ImageGenUpkeep` keeps the folder inside
/// its bounds for as long as the app runs.
struct PictureStoryShelf: Sendable {
    static let standard = PictureStoryShelf(
        folder: (FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory)
            .appendingPathComponent("Tailscode", isDirectory: true)
            .appendingPathComponent("picture-stories", isDirectory: true))

    static let keep: TimeInterval = 14 * 86_400
    static let cap = 1 << 20

    /// One stretch as it was told: where it stands, the last picture it was told of, whether the turn
    /// was at work, and who wrote it.
    struct Page: Codable, Equatable, Sendable {
        let from: Int
        let to: Int
        let lastPicture: String
        let wasOpen: Bool
        let told: PictureStoryAsk.Told
        let writer: String
        let place: String

        /// Whether the pictures it was told of still stand where they did.
        func stands(in reel: PictureReel) -> Bool {
            reel.frames.indices.contains(to) && reel.frames[to].picture.id == lastPicture
        }
    }

    private struct Kept: Codable {
        let key: String
        let pages: [Page]
    }

    private let folder: URL

    init(folder: URL) { self.folder = folder }

    private func file(_ key: String) -> URL {
        folder.appendingPathComponent(CleanDigest.hex(of: key) + ".json")
    }

    func pages(for key: String) -> [Page] {
        let file = file(key)
        guard let data = try? Data(contentsOf: file), let kept = try? JSONDecoder().decode(Kept.self, from: data),
            kept.key == key
        else { return [] }
        CacheDiet.used(file)
        return kept.pages
    }

    func keep(_ pages: [Page], for key: String) {
        guard let data = try? JSONEncoder().encode(Kept(key: key, pages: pages)) else { return }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? data.write(to: file(key), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    /// Lets go of every story: the model that wrote them is no longer the person's.
    func clear() { try? FileManager.default.removeItem(at: folder) }

    func prune(now: Date) { CacheDiet.prune(folder, keep: Self.keep, cap: Self.cap, now: now) }
}
