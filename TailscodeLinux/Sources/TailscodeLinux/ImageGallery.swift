import CAdw
import CodingAgentKit
import Foundation
import TailscodeCore

/// The conversation's pictures as the viewer's pages: every image of the transcript, in reading
/// order, each painted from the transcript's own cache and fetched when it is not there yet. The
/// window this used to be is gone; the pages are shown by ``MediaViewer``, as a sheet over the
/// conversation.
enum ImageGallery {
    struct Item: Sendable {
        let key: String
        let name: String
        let reference: FileReference
        /// What the turn knows of the picture, when it is asked for out of a feed.
        var seen: SeenPicture?
    }

    /// Opens the viewer over `items`, landed on `startKey`. The window every viewer belongs to is
    /// the one main window, so `parent` only says which conversation the pictures came from.
    static func present(
        items: [Item], startKey: String, parent: UnsafeMutablePointer<GtkWidget>?,
        context: TranscriptContext, album: PictureAlbum?,
        fetch: @escaping @Sendable (FileReference, String) -> Void,
        notice: @escaping @Sendable (String) -> Void
    ) {
        MediaViewer.present(
            items: items.map { page($0, album: album, fetch: fetch) }, startKey: startKey,
            landing: landing, tiles: context.pictureTiles, notice: notice)
    }

    /// Any picture landing in the device's store, or the original behind one coming back.
    static let landing: MediaViewer.Landing = { handler in
        let token = PictureStore.shared.addObserver { key, _ in handler(key) }
        return { PictureStore.shared.removeObserver(token) }
    }

    /// One picture as a page. `album` is the conversation's, for the versions behind a picture and
    /// the feed it is part of; a page opened out of the feed itself offers no way back to it.
    static func page(
        _ item: Item, album: PictureAlbum?, isInFeed: Bool = false,
        fetch: @escaping @Sendable (FileReference, String) -> Void
    ) -> MediaViewer.Item {
        let store = PictureStore.shared
        let seen: @Sendable () -> SeenPicture? = { item.seen ?? album?.picture(row: item.key) }
        let small = PictureSmall.copy(of: item.reference)
        let smallKey = PictureSmall.key(item.reference)
        var page = MediaViewer.Item(
            key: item.key, name: item.name, facts: { seen()?.story },
            tooltip: { item.reference.path ?? ServerFile.path(of: item.reference) },
            texture: { store.texture(forKey: item.key) },
            dimensions: { store.dimensions(forKey: item.key) },
            original: { original(of: item, fetch: fetch) },
            fetch: { fetch(item.reference, item.key) },
            release: {}, actions: { studio(for: item, fetch: fetch) })
        page.small = { store.texture(forKey: smallKey) }
        page.askSmall = { if !store.has(smallKey), !store.has(item.key) { fetch(small, smallKey) } }
        page.isGone = { store.isGone(item.key) }
        page.versions = {
            (album?.versions(of: item) ?? []).map { Self.page($0, album: album, isInFeed: isInFeed, fetch: fetch) }
        }
        if !isInFeed, let album, let turn = album.turn(ofRow: item.key) {
            page.openFeed = { album.open(turn) }
        }
        return page
    }

    /// What a page's menu adds to copy and save: the picture taken to the Studio, whose sheet stands in
    /// for the viewer. A refusal is said by the line under the picture's name.
    private static func studio(
        for item: Item, fetch: @escaping @Sendable (FileReference, String) -> Void
    ) -> [MediaViewer.Action] {
        StudioErrand.picture.map { errand in
            MediaViewer.Action(title: errand.title) {
                guard let data = original(of: item, fetch: fetch) else {
                    MediaViewer.current?.say(PictureDesk.stillLoading)
                    return
                }
                StudioCourier.carry(data, named: item.name, for: errand) { refusal in
                    refusal.map { MediaViewer.current?.say($0) }
                }
            }
        }
    }

    /// The server's own bytes for a page, from the disk cache. A preview the store still holds
    /// can outlive its original there — the cache keeps the newest few hundred files — so a miss
    /// asks for the original to be fetched again and says nothing is there yet.
    private static func original(
        of item: Item, fetch: @Sendable (FileReference, String) -> Void
    ) -> Data? {
        if let data = ImageCache.load(item.reference) { return data }
        guard !PictureStore.shared.isGone(item.key) else { return ImageCache.loadOlder(item.reference) }
        fetch(item.reference, item.key)
        return nil
    }
}

/// What a conversation's turns know of their pictures, read once for each turn while a viewer or a
/// feed is open. Main thread only.
final class PictureAlbum: @unchecked Sendable {
    private let messages: [ChatMessage]
    private let turnOpen: Bool
    private let opener: @Sendable (String) -> Void
    private var feeds: [String: PictureFeed?] = [:]

    init(messages: [ChatMessage], turnOpen: Bool, open: @escaping @Sendable (String) -> Void) {
        self.messages = messages
        self.turnOpen = turnOpen
        opener = open
    }

    func open(_ turn: String) { opener(turn) }

    func feed(ofRow key: String) -> PictureFeed? {
        guard let message = messages.first(where: { key.hasPrefix($0.id + ":") })?.id else { return nil }
        if let known = feeds[message] { return known }
        let read = TurnPictures.feed(around: message, in: messages, turnOpen: turnOpen)
        feeds[message] = read
        return read
    }

    func picture(row key: String) -> SeenPicture? { feed(ofRow: key)?.picture(row: key) }

    /// The turn a picture is part of, when there is more to see of it than the picture itself.
    func turn(ofRow key: String) -> String? {
        guard let feed = feed(ofRow: key), feed.count > 1, feed.picture(row: key) != nil else { return nil }
        return feed.turn
    }

    func versions(of item: ImageGallery.Item) -> [ImageGallery.Item] {
        guard let feed = item.seen.flatMap({ $0.rows.first }).flatMap(feed(ofRow:)) ?? feed(ofRow: item.key)
        else { return [] }
        let id = item.seen?.id ?? feed.picture(row: item.key)?.id
        return id.map { feed.versions(of: $0).map(Self.item) } ?? []
    }

    static func item(_ picture: SeenPicture) -> ImageGallery.Item {
        ImageGallery.Item(key: key(of: picture), name: picture.name, reference: picture.file, seen: picture)
    }

    /// A picture the chat draws is known by the row that draws it, so its pixels are shared; one it
    /// does not is known by its address.
    static func key(of picture: SeenPicture) -> String { picture.rows.first ?? picture.id }
}
