import AgentTestSupport
import CodingAgentKit
import Foundation
import TailscodeCore
import Testing
import UIKit

@testable import Tailscode

/// A tile is drawn from a small copy, and what leaves the chat is the file the server has.
@MainActor
struct WholePictureTests {
    private let store = AttachmentImageStore.shared
    private let path = "/shots/\(UUID().uuidString).png"

    private var file: FileReference {
        ServerFile.reference(path: path, mime: "image/png", revision: nil)
    }

    private func png(_ side: CGFloat) throws -> Data {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let size = CGSize(width: side, height: side)
        return try #require(
            UIGraphicsImageRenderer(size: size, format: format).image { page in
                UIColor.systemTeal.setFill()
                page.fill(CGRect(origin: .zero, size: size))
            }.pngData())
    }

    private func server(_ bytes: Data?) -> MockBackend {
        MockBackend(serverFiles: bytes.map { [path: $0] } ?? [:])
    }

    /// What a long press on the tile starts from: its small picture and no file behind it.
    private func tile() async throws -> ImagePayload {
        let small = try #require(
            await store.thumbnail(
                for: file, box: .pinnedHeight(40, maxWidth: 40, scale: 1), using: server(try png(40))))
        #expect(store.cachedData(file) == nil)
        return ImagePayload(image: small, data: nil, filename: "home.png", file: file)
    }

    @Test func aTilesMenuHandsOverTheServersFile() async throws {
        let full = try png(900)
        let whole = try #require(await store.whole(try await tile(), using: server(full)))
        #expect(whole.exportData == full)
        #expect(whole.image.size.width * whole.image.scale == 900)
    }

    @Test func aFileThatCannotBeFetchedIsNotAnsweredWithTheSmallCopy() async throws {
        let unread = FileReference(
            path: nil, mime: "image/png", url: "/unread/\(UUID().uuidString)", filename: "home.png")
        let small = try #require(
            await store.thumbnail(
                for: unread, data: try png(40), box: .pinnedHeight(40, maxWidth: 40, scale: 1)))
        let payload = ImagePayload(image: small, data: nil, filename: "home.png", file: unread)
        #expect(await store.whole(payload, using: server(nil)) == nil)
        #expect(!store.isGone(unread))
    }

    @Test func aFileThatIsGoneGoesAsTheCopyThatIsLeft() async throws {
        let payload = try await tile()
        let whole = try #require(await store.whole(payload, using: server(nil)))
        #expect(whole.image.size == payload.image.size)
    }
}
