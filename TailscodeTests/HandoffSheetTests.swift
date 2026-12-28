import Foundation
import Testing
import UIKit

@testable import Tailscode

/// What another app shares is asked about over the screen the person is on, and the sheet that asks
/// says what arrived and never moves a place once a finger is on it.
@MainActor
struct HandoffSheetTests {
    private func handoff(files: [String] = [], words: String? = nil) -> Handoff {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        return Handoff(folder: folder, files: files.map(folder.appendingPathComponent), words: words, left: [])
    }

    private func place(_ name: String) -> HandoffSheetViewController.Place {
        HandoffSheetViewController.Place(
            destination: .newChat(profileID: "mac", directory: name), title: name, subtitle: nil, symbol: "folder.fill",
            tint: .systemBlue)
    }

    private func sheet(_ choices: HandoffSheetViewController.Choices, in window: UIWindow)
        -> (HandoffSheetViewController, UICollectionView)?
    {
        let sheet = HandoffSheetViewController(
            handoff: handoff(words: "hello"), choices: choices, onChoose: { _ in }, onCancel: {})
        window.rootViewController = sheet
        window.isHidden = false
        window.layoutIfNeeded()
        guard let list = sheet.view.subviews.compactMap({ $0 as? UICollectionView }).first else { return nil }
        return (sheet, list)
    }

    @Test func aSharedPageIsNamedByItsSite() {
        #expect(handoff(words: "https://www.swift.org/blog/").headline == "swift.org")
        #expect(handoff(words: "see https://swift.org").link == nil)
        #expect(handoff(words: "mailto:someone@example.com").link == nil)
    }

    @Test func foldersShownTogetherNeverShareAColour() {
        let same = HandoffTileCell.hues(ofFolders: ["app", "app", "app", "app", "app"])
        #expect(Set(same).count == 5)
        #expect(HandoffTileCell.hues(ofFolders: ["app"]).first == same.first)
    }

    @Test func theListingLandsUntilAFingerDoes() throws {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 402, height: 874))
        let (sheet, list) = try #require(self.sheet(.init(folders: [place("one")]), in: window))
        #expect(list.numberOfItems(inSection: 1) == 1)
        sheet.update(.init(folders: [place("one"), place("two")]))
        #expect(list.numberOfItems(inSection: 1) == 2)
        sheet.scrollViewWillBeginDragging(list)
        sheet.update(.init(folders: [place("three")]))
        #expect(list.numberOfItems(inSection: 1) == 2)
    }

    @Test func theQuestionStandsOverTheTopmostScreen() {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 402, height: 874))
        #expect(HomeViewController.stage(in: window) == nil)
        let root = UIViewController()
        window.rootViewController = root
        #expect(HomeViewController.stage(in: window) === root)
    }
}
