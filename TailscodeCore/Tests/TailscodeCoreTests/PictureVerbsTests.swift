import CodingAgentKit
import Testing

@testable import TailscodeCore

@Suite struct PictureVerbsTests {
    private let sent = FileReference(mime: "image/png", url: "/attachments/1", filename: "a.png")
    private let named = ServerFile.reference(path: "/tmp/a.png", mime: "image/png", revision: nil)
    private let web = WebPicture.reference("https://a.shop.com/a.png")

    @Test func aDeskOffersWhereAPictureCameFromWhenItIsKnown() {
        #expect(PictureVerbs.pointer(for: sent) == [.open, .copy, .saveToDownloads, .editInStudio, .animateInStudio])
        #expect(PictureVerbs.pointer(for: named) == [.open, .copy, .saveToDownloads, .copyPath, .editInStudio, .animateInStudio])
        #expect(PictureVerbs.pointer(for: web) == [.open, .copy, .saveToDownloads, .copyLink, .openInBrowser, .editInStudio, .animateInStudio])
    }

    @Test func aPhoneOffersTheLinkOfAPictureFromTheWeb() {
        #expect(PictureVerbs.touch(for: sent) == [.saveToPhotos, .copy, .saveToFiles, .share, .editInStudio, .animateInStudio])
        #expect(PictureVerbs.touch(for: web) == [.saveToPhotos, .copy, .copyLink, .openInBrowser, .saveToFiles, .share, .editInStudio, .animateInStudio])
    }

    @Test func noTwoVerbsReadAlike() {
        #expect(Set(PictureVerb.allCases.map(\.title)).count == PictureVerb.allCases.count)
        #expect(Set(PictureVerb.allCases.map(\.symbol)).count == PictureVerb.allCases.count)
    }
}
