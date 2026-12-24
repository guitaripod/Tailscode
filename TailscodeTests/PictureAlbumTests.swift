import AgentTestSupport
import CodingAgentKit
import Foundation
import Testing
import TailscodeCore
import UIKit

@testable import Tailscode

/// A turn that made one picture over and over: the chat keeps the newest, the viewer reaches every
/// version from it, and a turn that goes on never takes a picture off the screen it is read on.
@MainActor
struct PictureAlbumTests {
    private let names = (1...4).map { "home@\($0).png" } + ["icon@5.png", "icon@6.png", "ref-old.png"]

    private func messages(isOpen: Bool = false) -> [ChatMessage] {
        PictureWorkDemo.conversation(names: names, in: "/nowhere", isOpen: isOpen).messages
    }

    private func rows(_ messages: [ChatMessage], isOpen: Bool = false) -> [ChatRow] {
        ChatRowBuilder.makeRows(from: messages, agents: ChatViewController.SubagentPlacement(), turnOpen: isOpen)
    }

    private func pictures(_ rows: [ChatRow]) -> [FileReference] {
        rows.flatMap { row -> [FileReference] in
            switch row.content {
            case .pictures(let files): return files
            case .image(let file): return [file]
            default: return []
            }
        }
    }

    @Test func theChatKeepsTheNewestAndOneLineForTheRest() throws {
        let rows = rows(messages())
        let shown = pictures(rows)
        #expect(Set(shown.map { MediaTileReading.name(of: $0) }) == ["home.png", "icon.png"])
        #expect(shown.count == 2)
        let lines = rows.compactMap { row -> PictureFeedLine? in
            guard case .pictureFeed(let line) = row.content else { return nil }
            return line
        }
        #expect(lines.map(\.count) == [7])
        #expect(Set(rows.map(\.id)).count == rows.count)
    }

    @Test func aPictureReachesItsVersionsAndItsTurn() throws {
        let messages = messages()
        let album = PictureAlbum(messages: messages, turnOpen: false, scans: nil)
        let tile = try #require(pictures(rows(messages)).first { MediaTileReading.name(of: $0) == "home.png" })
        let page = GalleryImage(id: "tile", file: tile, localData: nil)
        #expect(album.picture(page)?.version == 4)
        let versions = album.versions(of: page)
        #expect(versions.count == 4)
        #expect(versions.last?.id == "tile")
        #expect(album.turn(of: page) == PictureWorkDemo.prompt)
    }

    @Test func aPageOfTheFeedKnowsItsVersionsAndHasNoWayToWhereItIs() throws {
        let feed = try #require(TurnPictures.feed(turn: PictureWorkDemo.prompt, in: messages(), turnOpen: false))
        let newest = try #require(feed.sections.flatMap(\.pictures).last { $0.name == "home.png" })
        let inside = PictureAlbum(feed: feed)
        #expect(inside.turn(of: GalleryImage(newest)) == nil)
        #expect(inside.versions(of: GalleryImage(newest)).count == 4)
    }

    @Test func aDecoratedIconKeepsItsSizeOnEveryScreen() {
        for side in [16.0, 30, 64] {
            for look in [MarkLook(.gemini), MarkLook(.gemini, badge: .openAI)] {
                let image = BrandMarkImage.image(look, side: side)
                #expect(image.size == CGSize(width: side, height: side))
            }
        }
    }
}
