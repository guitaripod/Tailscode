import CodingAgentKit
import Foundation
import TailscodeCore

/// What the turns behind a viewer's pages know of their pictures: which version a page is, the
/// others of the same picture, and the feed it is part of. Read once for each turn, when a page of it
/// is first asked about.
@MainActor
final class PictureAlbum {
    private struct Place {
        let message: String
        let row: String
    }

    private let feed: PictureFeed?
    private let messages: [ChatMessage]
    private let turnOpen: Bool
    private let scans: TranscriptScans?
    private var read: [String: PictureFeed?] = [:]

    /// The pictures of one feed, whose pages each carry what is known of them.
    init(feed: PictureFeed) {
        self.feed = feed
        messages = []
        turnOpen = false
        scans = nil
    }

    /// The pictures of a conversation. A page is found by the address its picture is fetched by.
    init(messages: [ChatMessage], turnOpen: Bool, scans: TranscriptScans?) {
        feed = nil
        self.messages = messages
        self.turnOpen = turnOpen
        self.scans = scans
    }

    /// Where each picture of the transcript stands, by its address.
    private lazy var places: [String: Place] = {
        var places: [String: Place] = [:]
        for message in MediaMentions.expanded(messages, turnOpen: turnOpen, scans: scans)
        where message.role == .assistant {
            for part in message.parts {
                guard case .file(let file) = part.kind, file.isImage, let url = file.url else { continue }
                places[url] = Place(
                    message: message.id, row: PictureShowing.key(message: message.id, part: part.id))
            }
        }
        return places
    }()

    private func place(of image: GalleryImage) -> Place? { image.file.url.flatMap { places[$0] } }

    private func feed(of image: GalleryImage) -> PictureFeed? {
        if let feed { return feed }
        guard let message = place(of: image)?.message else { return nil }
        if let known = read[message] { return known }
        let found = TurnPictures.feed(around: message, in: messages, turnOpen: turnOpen)
        read[message] = found
        return found
    }

    func picture(_ image: GalleryImage) -> SeenPicture? {
        image.seen ?? place(of: image).flatMap { feed(of: image)?.picture(row: $0.row) }
    }

    /// Every version of a page's picture, oldest first, the page itself among them as it is, so the
    /// tile it came out of is still its home. Empty when there is one.
    func versions(of image: GalleryImage) -> [GalleryImage] {
        guard let seen = picture(image), let feed = feed(of: image), seen.versions > 1 else { return [] }
        return feed.versions(of: seen.id).map { version in
            version.id == seen.id
                ? GalleryImage(id: image.id, file: image.file, localData: image.localData, seen: version)
                : GalleryImage(version)
        }
    }

    /// The turn a page's picture is part of, where there is more of it to see than the picture. A page
    /// opened out of the feed itself has no use for the way to it.
    func turn(of image: GalleryImage) -> String? {
        guard feed == nil, let whole = feed(of: image), whole.count > 1, picture(image) != nil else { return nil }
        return whole.turn
    }
}

extension GalleryImage {
    init(_ picture: SeenPicture) {
        self.init(id: "seen:" + picture.id, file: picture.file, localData: nil, seen: picture)
    }
}
