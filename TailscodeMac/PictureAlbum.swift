import AppKit
import CodingAgentKit
import TailscodeCore

/// What a conversation's turns know of their pictures, read once for each turn while a viewer or a feed
/// is open: which version of its picture one is, what the others are, and the feed it is part of.
@MainActor
final class PictureAlbum {
    private let messages: [ChatMessage]
    private let turnOpen: Bool
    private var feeds: [String: PictureFeed?] = [:]
    /// Everything asked of one feed is answered by it, for a viewer that stands on that feed.
    private let only: PictureFeed?

    init(messages: [ChatMessage], turnOpen: Bool) {
        self.messages = messages
        self.turnOpen = turnOpen
        only = nil
    }

    init(feed: PictureFeed) {
        messages = []
        turnOpen = feed.isOpen
        only = feed
    }

    private func feed(ofRow key: String) -> PictureFeed? {
        if let only { return only }
        guard let message = messages.first(where: { key.hasPrefix($0.id + ":") })?.id else { return nil }
        if let known = feeds[message] { return known }
        let read = TurnPictures.feed(around: message, in: messages, turnOpen: turnOpen)
        feeds[message] = read
        return read
    }

    private func feed(of item: ImageViewer.Item) -> PictureFeed? {
        item.seen?.rows.first.flatMap(feed(ofRow:)) ?? feed(ofRow: item.key)
    }

    func seen(_ item: ImageViewer.Item) -> SeenPicture? {
        item.seen ?? feed(ofRow: item.key)?.picture(row: item.key)
    }

    /// The turn a picture is part of, when there is more to see of it than the picture itself.
    func turn(of item: ImageViewer.Item) -> String? {
        guard only == nil, let feed = feed(of: item), feed.count > 1, seen(item) != nil else { return nil }
        return feed.turn
    }

    /// Every version of the picture `item` is one of, oldest first.
    func versions(of item: ImageViewer.Item) -> [ImageViewer.Item] {
        guard let feed = feed(of: item), let id = seen(item)?.id else { return [] }
        return feed.versions(of: id).map(Self.item)
    }

    static func item(_ picture: SeenPicture) -> ImageViewer.Item {
        ImageViewer.Item(key: key(of: picture), name: picture.name, reference: picture.file, seen: picture)
    }

    /// A picture the chat draws is known by the row that draws it, so its pixels are shared; one it does
    /// not is known by its address.
    static func key(of picture: SeenPicture) -> String { picture.rows.first ?? picture.id }
}
