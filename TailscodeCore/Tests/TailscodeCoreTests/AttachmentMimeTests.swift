import Testing

@testable import TailscodeCore

@Suite struct AttachmentMimeTests {
    @Test func aClipIsAttachedAsAClipAndCodeAsWords() {
        #expect(AttachmentIntake.mime(forExtension: "MP4") == "video/mp4")
        #expect(AttachmentIntake.mime(forExtension: "mov") == "video/quicktime")
        #expect(AttachmentIntake.mime(forExtension: "swift") == "text/plain")
    }
}
