import CodingAgentKit
import Foundation
import Testing

@testable import TailscodeCore

@Suite struct WebPictureTests {
    private static let answer = """
        Prices and photos (tap the image links to view):

        **Fit Monster KB20** — the only actual smart kettlebell (6/8/10 kg)
        NT$1,299 at the FitMonster AI TW store; no US retail, it's an OEM product.
        https://gamifits.fitmonster.club/webres/images/img-kb20-3.jpg
        https://cdn-general.cybassets.com/s/files/33979/pictures/content_2f30b4c1.webp

        **PoinT GO** — strap-on 9-axis IMU sensor, see https://poin-t-go.com/shop for the app
        US$178.62
        https://static.wixstatic.com/media/01f56e_046f3522~mv2.png

        ```
        curl https://a.shop.com/in-code.png
        ```

        **CORZ** — gamified gym pod
        - https://ourcorz.com/wp-content/uploads/PHOTO-2026-04-15.jpg
        """

    private static let listed = """
        Photos:
        - https://a.shop.com/webres/one.jpg
        - https://a.shop.com/webres/two.jpg
        - none of the third

        1. https://a.shop.com/webres/three.jpg
        2. **four** is at the desk
        ![Five, with words](https://a.shop.com/webres/five.jpg)

        how it ends
        """

    /// The segments in one line each: prose by its first word, a picture by its file name.
    private func shape(_ text: String, sealed: Bool = true) -> [String] {
        MessageSegment.blocks(text, sealed: sealed, pictures: true).map(name)
    }

    private func name(_ segment: MessageSegment) -> String {
        switch segment {
        case .prose(let text): return text
        case .code: return "code"
        case .table: return "table"
        case .picture(let file): return "<\(file.filename ?? "")>"
        }
    }

    @Test func aLineOfPicturesIsThosePicturesWhereTheyWereWritten() {
        let segments = MessageSegment.blocks(Self.answer, pictures: true)
        let kinds = segments.map { segment -> String in
            let name = name(segment)
            return name.hasPrefix("<") || name == "code" ? name : String(name.prefix(9))
        }
        #expect(
            kinds == [
                "Prices an", "<img-kb20-3.jpg>", "<content_2f30b4c1.webp>", "**PoinT G",
                "<01f56e_046f3522~mv2.png>", "code", "**CORZ** ", "<PHOTO-2026-04-15.jpg>",
            ])
        guard case .picture(let file) = segments[1] else { return }
        #expect(file.url == "https://gamifits.fitmonster.club/webres/images/img-kb20-3.jpg")
        #expect(file.mime == "image/jpeg")
        #expect(WebPicture.address(of: file) == file.url)
    }

    /// Every prefix of an answer, as it is written: a picture once offered stays, no segment
    /// before the last changes what it is, and no picture's address is ever typed out as words.
    @Test(arguments: [answer, listed]) func whatIsOfferedWhileWritingNeverMoves(_ answer: String) {
        var before: [MessageSegment] = []
        for end in answer.indices {
            let now = MessageSegment.blocks(String(answer[..<end]), sealed: false, pictures: true)
            #expect(now.count >= before.count)
            for (old, new) in zip(before.dropLast(), now) { #expect(old == new) }
            if let last = before.last, before.count <= now.count, case .picture = last {
                #expect(now[before.count - 1] == last)
            }
            for case .prose(let words) in now {
                #expect(!words.contains(".jpg") && !words.contains("webres") && !words.contains("wixstatic"))
            }
            before = now
        }
        #expect(MessageSegment.blocks(answer, sealed: true, pictures: true).count == 8)
    }

    @Test func anAddressInASentenceKeepsItsWordsAndIsDrawnAfterItsParagraph() {
        #expect(
            shape("The hero is https://a.shop.com/hero.png, on the\nfront page.\n\nNext.")
                == ["The hero is https://a.shop.com/hero.png, on the\nfront page.", "<hero.png>", "Next."])
        #expect(shape("- A: https://a.shop.com/a.png\n- B: https://a.shop.com/b.png").suffix(2) == ["<a.png>", "<b.png>"])
        #expect(shape("[The photo](https://a.shop.com/c.png)") == ["[The photo](https://a.shop.com/c.png)", "<c.png>"])
    }

    @Test func listsNumbersCodeAndBracketsAroundAnAddressAreNotWords() {
        for line in [
            "- https://a.shop.com/x.png", "1. https://a.shop.com/x.png", "`https://a.shop.com/x.png`",
            "<https://a.shop.com/x.png>", "  * **https://a.shop.com/x.png**", "![](https://a.shop.com/x.png)",
        ] {
            #expect(shape(line) == ["<x.png>"], "\(line)")
        }
        #expect(shape("2026: https://a.shop.com/x.png").count == 2)
    }

    @Test func aMarkdownPictureIsOnlyItsPicture() {
        #expect(shape("![A kettlebell](https://images.shop.com/photo-15?w=800)") == ["<A kettlebell>"])
        #expect(shape("Here ![it](https://a.shop.com/i.png) is.") == ["Here is.", "<i.png>"])
        #expect(shape("![x](https://a.shop.com/a_(b).png \"title\")") == ["<a_(b).png>"])
        let badge = "[![build](https://a.shop.com/b.png)](https://a.shop.com/ci)"
        #expect(shape(badge).first == badge)
        #expect(shape("Write `![alt](https://a.shop.com/photo)` for one") == ["Write `![alt](https://a.shop.com/photo)` for one"])
    }

    @Test func picturesInATableStandUnderIt() {
        #expect(
            shape("| Item | Photo |\n|---|---|\n| A | https://a.shop.com/a.png |\n| B | https://a.shop.com/b.png |\n\nDone.")
                == ["table", "<a.png>", "<b.png>", "Done."])
    }

    @Test func whatIsNotAPictureOnThePublicWebStaysALink() {
        for address in [
            "https://a.shop.com/page", "https://a.shop.com/logo.svg", "https://a.shop.com/clip.mp4",
            "http://192.168.1.4/shot.png", "http://desk.tail1234.ts.net/shot.png", "https://localhost/a.png",
            "https://shop.png",
        ] {
            #expect(shape(address) == [address])
            #expect(!WebPicture.isShown(address))
        }
        #expect(WebPicture.isShown("https://pbs.twimg.com/media/Gx1?format=jpg&name=large"))
        #expect(WebPicture.isShown("https://a.shop.com/HERO.PNG?v=20261004e#top"))
    }

    @Test func anAddressShowsOnceAndNothingShowsWhenPreviewsAreOff() {
        #expect(shape("https://a.shop.com/x.png\n\nAgain:\nhttps://a.shop.com/x.png") == ["<x.png>", "Again:"])
        #expect(MessageSegment.blocks("https://a.shop.com/x.png", pictures: false) == [.prose("https://a.shop.com/x.png")])
    }

    @Test func aRefusedPictureIsItsAddressInTheSamePlace() {
        let text = "One\nhttps://refused.shop.com/x.png\n\nTwo\nhttps://refused.shop.com/y.png"
        #expect(shape(text) == ["One", "<x.png>", "Two", "<y.png>"])
        #expect(LinkEmbedPolicy.candidates(in: text).isEmpty)
        WebPicture.refuse(WebPicture.reference("https://refused.shop.com/x.png"))
        #expect(shape(text) == ["One", "https://refused.shop.com/x.png", "Two", "<y.png>"])
        #expect(LinkEmbedPolicy.candidates(in: text) == ["https://refused.shop.com/x.png"])
        let revision = WebPicture.revision
        WebPicture.refuse(WebPicture.reference("https://refused.shop.com/z"), for: 0)
        #expect(WebPicture.revision > revision)
        #expect(!WebPicture.isRefused("https://refused.shop.com/z"))
        WebPicture.refuse(WebPicture.reference("https://refused.shop.com/w"))
        #expect(shape("![W](https://refused.shop.com/w)") == ["[W](https://refused.shop.com/w)"])
    }

    @Test func aPictureOnTheConversationsMachineHasNoWebAddress() {
        let file = ServerFile.reference(path: "/tmp/a.png", mime: "image/png", revision: "1")
        #expect(WebPicture.address(of: file) == nil)
        #expect(PictureVerbs.pointer(for: file) == [.open, .copy, .saveToDownloads, .copyPath, .editInStudio, .animateInStudio])
    }

    @Test func aFetchTakesPicturesAndTellsARefusalFromAWall() async {
        let png = Data([0x89, 0x50, 0x4E, 0x47] + [UInt8](repeating: 1, count: 9000))
        StubPages.serve("pics.test/a.png", .init(type: "image/png", body: png))
        StubPages.serve("pics.test/blob.png", .init(type: "application/octet-stream", body: png))
        StubPages.serve("pics.test/page.png", .init(body: Data("<html>not a picture</html>".utf8)))
        StubPages.serve("pics.test/fake.png", .init(type: "image/png", body: Data("<html>not a picture</html>".utf8)))
        StubPages.serve("pics.test/gone.png", .init(status: 404, type: "image/png", body: png))
        StubPages.serve("pics.test/busy.png", .init(status: 503, type: "image/png", body: png))
        StubPages.serve("pics.test/off.png", .init(failure: true))
        StubPages.serve(
            "pics.test/huge.png", .init(type: "image/png", body: png + Data(count: WebPictureFetcher.limit), chunk: 1 << 20))
        let fetcher = WebPictureFetcher(configuration: StubPages.configuration(), reach: { _ in true })
        #expect(try! await fetcher.data(at: "https://pics.test/a.png") == png)
        #expect(try! await fetcher.data(at: "https://pics.test/blob.png") == png)
        for name in ["page", "fake", "gone", "huge"] {
            await #expect(throws: WebPictureFetcher.Failure.refused) { try await fetcher.data(at: "https://pics.test/\(name).png") }
        }
        for name in ["busy", "off"] {
            await #expect(throws: WebPictureFetcher.Failure.unreachable) { try await fetcher.data(at: "https://pics.test/\(name).png") }
        }
    }
}
