import Foundation
import Testing

@testable import TailscodeCore

/// Everything a picture goes through between a person's hand and the machine: which files are pictures,
/// what is sent of one the machine cannot open, and where the result is kept.
@Suite(.serialized) struct ImageGenIntakeTests {
    private static let png = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0, 0, 0, 0])
    private static let jpeg = Data([0xFF, 0xD8, 0xFF, 0xE0, 0, 0, 0, 0, 0, 0, 0, 0])
    private static let heic =
        Data([0, 0, 0, 0x18]) + Data("ftypheic".utf8) + Data("a photo off this suite's iPhone".utf8)

    @Test func aPhotoOffAnIPhoneIsAPictureLikeAnyOther() {
        for name in ["a.PNG", "b.jpeg", "/tmp/IMG_0412.HEIC", "c.webp", "scan.tiff"] {
            #expect(ImageBytes.isPicture(named: name), "\(name)")
        }
        for name in ["notes.txt", "clip.mp4", "png", "archive.zip"] {
            #expect(!ImageBytes.isPicture(named: name), "\(name)")
        }
    }

    @Test func whatTheMachineCannotOpenIsDrawnAgainAndRenamed() {
        let before = ImageBytes.redraw
        defer { ImageBytes.redraw = before }
        ImageBytes.redraw = { $0 == Self.heic ? Self.jpeg : before($0) }

        let photo = ImageBytes.portable(Self.heic, named: "IMG_0412.HEIC")
        #expect(photo.name == "IMG_0412.jpg" && photo.data == Self.jpeg)
        let kept = ImageBytes.portable(Self.png, named: "a.png")
        #expect(kept.name == "a.png" && kept.data == Self.png)

        ImageBytes.redraw = { $0 == Self.heic ? nil : before($0) }
        let unread = ImageBytes.portable(Self.heic, named: "IMG_0412.HEIC")
        #expect(unread.name == "IMG_0412.HEIC" && unread.data == Self.heic, "the machine may know better")
    }

    @Test func aPictureHandedInIsCalledWhatItWasCalled() throws {
        let path = try #require(ImageGenFiles.stage(Self.png, named: "harbour at dusk.png"))
        defer { try? FileManager.default.removeItem(atPath: path) }
        let held = ImageGenReference(path: path)
        #expect(held.name != "harbour at dusk.png")
        #expect(held.called == "harbour at dusk.png")
        #expect(ImageGenWords.referenceHint(held).contains("harbour at dusk.png:"))
        #expect(ForgeFrame.file(path).label == "harbour at dusk.png")
        #expect(ImageGenFiles.called("/photos/IMG-2026.jpg") == "IMG-2026.jpg")
        #expect(ImageGenFiles.called("-0123456789.png") == "-0123456789.png")
    }

    @Test func picturesGoToTheFirstFolderThatTakesThem() throws {
        let files = FileManager.default
        let room = files.temporaryDirectory.appendingPathComponent("intake-\(UUID().uuidString)")
        defer { try? files.removeItem(at: room) }
        let file = room.appendingPathComponent("a file")
        try files.createDirectory(at: room, withIntermediateDirectories: true)
        try Data("x".utf8).write(to: file)
        let shut = file.appendingPathComponent("Tailscode")
        let open = room.appendingPathComponent("open/Tailscode")

        #expect(ImageGenFiles.firstOpen([shut, open]) == open)
        #expect(files.fileExists(atPath: open.path), "and it is there to be written in")
        #expect(ImageGenFiles.firstOpen([open, shut]) == open)
        #expect(ImageGenFiles.firstOpen([shut]) == shut, "the last one, where none will do")
    }

    @Test func keepingPicturesInBoundsMakesNoFolder() throws {
        let files = FileManager.default
        let room = files.temporaryDirectory.appendingPathComponent("intake-\(UUID().uuidString)")
        defer { try? files.removeItem(at: room) }
        ImageGenFiles.prune(in: room)
        #expect(!files.fileExists(atPath: room.path), "nobody has painted here")

        let handedIn = room.appendingPathComponent("references", isDirectory: true)
        try files.createDirectory(at: handedIn, withIntermediateDirectories: true)
        for name in ["old.png", "held.png", "new.png"] {
            try Self.png.write(to: handedIn.appendingPathComponent(name))
        }
        let long = Date().addingTimeInterval(-40 * 86_400)
        for name in ["old.png", "held.png"] {
            try files.setAttributes(
                [.modificationDate: long], ofItemAtPath: handedIn.appendingPathComponent(name).path)
        }
        ImageGenFiles.prune(in: room, holding: ["/somewhere/held.png"])
        #expect(try files.contentsOfDirectory(atPath: handedIn.path).sorted() == ["held.png", "new.png"])
        #expect(try files.contentsOfDirectory(atPath: room.path) == ["references"])
    }
}
