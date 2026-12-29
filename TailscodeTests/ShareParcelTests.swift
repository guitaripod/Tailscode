import Foundation
import Testing
import UIKit
import UniformTypeIdentifiers

@testable import Tailscode

/// What a share brings is taken in the format it was made in, all of it, in the order it was picked.
struct ShareParcelTests {
    private func folder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    private func emptyDrop() throws -> URL {
        let drop = try folder()
        try FileManager.default.createDirectory(
            at: drop.appendingPathComponent(HandoffDrop.filesFolder), withIntermediateDirectories: true)
        return drop
    }

    private func picture(_ type: UTType, after delay: TimeInterval = 0, bytes: Data = Data([1])) -> NSItemProvider {
        let provider = NSItemProvider()
        provider.suggestedName = "IMG"
        provider.registerDataRepresentation(for: type, visibility: .all) { done in
            DispatchQueue.global().asyncAfter(deadline: .now() + delay) { done(bytes, nil) }
            return nil
        }
        return provider
    }

    @Test func aCameraPhotoIsTakenAsItWasShot() {
        #expect(ShareReading.pictureType(among: [.heic, .jpeg]) == .heic)
        #expect(ShareReading.pictureType(among: [.heic]) == .heic)
        #expect(ShareReading.pictureType(among: [.png, .jpeg, .heic]) == .png)
        #expect(ShareReading.pictureType(among: [.tiff, .jpeg]) == .jpeg)
        #expect(ShareReading.pictureType(among: [.pdf]) == nil)
    }

    @Test func slowAndQuickFilesKeepTheOrderTheyWerePickedIn() async throws {
        let sizes = [5, 1, 4, 2, 3, 6]
        let providers = sizes.map {
            picture(.jpeg, after: Double($0) * 0.05, bytes: Data(repeating: 0, count: $0))
        }
        let drop = try emptyDrop()
        defer { try? FileManager.default.removeItem(at: drop) }
        let began = Date()
        #expect(await ShareParcel(providers: providers).fill(drop))
        #expect(Date().timeIntervalSince(began) < 0.05 * Double(sizes.reduce(0, +)))
        let contents = HandoffDrop.read(drop)
        #expect(try contents.files.map { try Data(contentsOf: $0).count } == sizes)
        #expect(contents.files.map(\.lastPathComponent).first == "IMG.jpeg")
        #expect(try FileManager.default.contentsOfDirectory(atPath: drop.path) == [HandoffDrop.filesFolder])
    }

    @Test func aShareOfNothingLeavesNoDropBehind() async throws {
        let drop = try emptyDrop()
        #expect(await !ShareParcel(providers: []).fill(drop))
        #expect(!FileManager.default.fileExists(atPath: drop.path))
    }

    @Test func wordsKeepTheirOrderAndStandBesideTheFiles() async throws {
        let drop = try emptyDrop()
        defer { try? FileManager.default.removeItem(at: drop) }
        let providers = [
            NSItemProvider(object: "one" as NSString), picture(.png, after: 0.05),
            NSItemProvider(object: "two" as NSString),
        ]
        #expect(await ShareParcel(providers: providers).fill(drop))
        let contents = HandoffDrop.read(drop)
        #expect(contents.words == "one\n\ntwo")
        #expect(contents.files.count == 1)
    }

    @Test func settlingKeepsEveryFileThatSharesAName() throws {
        let base = try folder()
        defer { try? FileManager.default.removeItem(at: base) }
        let arriving = base.appendingPathComponent("arriving")
        let files = base.appendingPathComponent(HandoffDrop.filesFolder)
        try FileManager.default.createDirectory(at: files, withIntermediateDirectories: true)
        for place in [0, 1, 3] {
            let own = arriving.appendingPathComponent("\(place)")
            try FileManager.default.createDirectory(at: own, withIntermediateDirectories: true)
            try Data("\(place)".utf8).write(to: own.appendingPathComponent("a.txt"))
        }
        #expect(ShareParcel.settle(arriving, count: 4, into: files) == 3)
        let read = try HandoffDrop.read(base).files.map { try String(contentsOf: $0, encoding: .utf8) }
        #expect(read == ["0", "1", "3"])
    }

    @Test @MainActor func theSheetClimbsOnlyOverAnAppAlreadyInFront() {
        #expect(HandoffSheetViewController.arrivesWithTheApp(.background))
        #expect(HandoffSheetViewController.arrivesWithTheApp(.inactive))
        #expect(!HandoffSheetViewController.arrivesWithTheApp(.active))
    }
}
