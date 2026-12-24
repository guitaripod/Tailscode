import CodingAgentKit
import Foundation
import TailscodeCore
import Testing
import UIKit

@testable import Tailscode

/// What a finger and an eye meet in the model list: targets big enough to press beside a row that
/// closes the list, chips as wide as their words, and results under the field and not under a card.
@MainActor
struct ModelPickerPolishTests {
    private static func order(effort: String? = "high") -> ModelPickerOrder {
        ModelPickerOrder(
            sources: ModelChooserDemo.sources(), selected: ModelChooserDemo.selected, recents: [],
            dial: ModelPickerViewController.Dial(
                modelName: "Opus", options: ["low", "medium", "high"], agentOptions: ["low", "medium", "high"],
                effort: effort, contextTokens: nil, onEffort: { _ in })
        ) { _ in }
    }

    private static func shown(_ order: ModelPickerOrder) -> (picker: ModelPickerViewController, window: UIWindow) {
        let ask = order.ask()
        let picker = ModelPickerViewController(order: order, ask: ask)
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 402, height: 1400))
        window.rootViewController = UINavigationController(rootViewController: picker)
        window.isHidden = false
        picker.settle(on: order, ask: ask)
        window.layoutIfNeeded()
        picker.collectionView.layoutIfNeeded()
        return (picker, window)
    }

    private static func all<V: UIView>(_ type: V.Type, in view: UIView) -> [V] {
        view.subviews.flatMap { ((($0 as? V).map { [$0] }) ?? []) + all(type, in: $0) }
    }

    @Test func aPressNearTheStarIsTheStarAndNotThePick() throws {
        let (picker, window) = Self.shown(Self.order())
        let strips = picker.collectionView.visibleCells.flatMap { Self.all(RowMarksView.self, in: $0) }
        let stars = strips.flatMap { Self.all(SlopButton.self, in: $0) }
        try #require(stars.count > 3)
        for star in stars {
            for offset in [CGPoint(x: -16, y: 0), CGPoint(x: 16, y: 0), CGPoint(x: 0, y: -20), CGPoint(x: 0, y: 20)] {
                let point = star.convert(CGPoint(x: star.bounds.midX + offset.x, y: star.bounds.midY + offset.y), to: window)
                guard window.bounds.contains(point), point.y > picker.above.convert(picker.above.bounds, to: window).maxY
                else { continue }
                #expect(window.hitTest(point, with: nil) is SlopButton, "\(offset) from the star")
            }
        }
    }

    @Test func aRowStaysAsShortAsItsWords() {
        let (picker, _) = Self.shown(Self.order())
        let heights = picker.collectionView.visibleCells.map(\.bounds.height)
        #expect((heights.min() ?? 0) <= 56)
    }

    @Test func aChipIsAsWideAsItsWords() throws {
        let (picker, _) = Self.shown(Self.order())
        let chips = Self.all(UIButton.self, in: picker.doorStrip)
        try #require(chips.count > 2)
        for chip in chips { #expect(abs(chip.bounds.width - chip.intrinsicContentSize.width) < 1) }
        #expect(chips[0].bounds.width < chips[1].bounds.width)
    }

    @Test func theLevelStepsAsideForASearchAndComesBack() {
        let (picker, _) = Self.shown(Self.order())
        #expect(!picker.effortStrip.isHidden)
        picker.search.searchBar.text = "son"
        picker.updateSearchResults(for: picker.search)
        #expect(picker.effortStrip.isHidden)
        picker.search.searchBar.text = ""
        picker.updateSearchResults(for: picker.search)
        #expect(!picker.effortStrip.isHidden)
    }

    @Test func aRowSaysItsLevelOnlyWhereItIsNotTheChats() {
        let (picker, window) = Self.shown(Self.order())
        window.traitOverrides.horizontalSizeClass = .compact
        let rows = picker.chooser.rows
        let same = rows.first { $0.reading?.level == "high" && $0.reading?.moved == false && $0.sectionID != ModelChooser.pinnedID }
        let moved = rows.first { $0.reading?.moved == true }
        #expect(same.map(picker.saysLevel) == false)
        #expect(moved.map(picker.saysLevel) == true)
    }

    @Test func theSlotInUseIsOnScreenWhenTheLaneOpens() {
        let slots = (0..<6).map { index in
            PartySlot(
                preset: ModelPreset(
                    selection: ModelSelection(providerID: "anthropic", modelID: index == 4 ? "claude-opus-5" : "claude-haiku-4-5"),
                    effort: .level("high")), name: "Slot \(index)", home: "arch")
        }
        let cards = PartyReading.cards(
            slots: slots, sources: ModelChooserDemo.sources(), model: ModelChooserDemo.selected, effort: "high",
            agentOptions: ["low", "medium", "high"])
        let lane = PartyLaneView()
        lane.frame = CGRect(x: 0, y: 0, width: 402, height: 300)
        lane.say(.init(cards: cards, news: [], isBusy: false, follows: false))
        lane.fit(width: 402)
        lane.rest()
        lane.layoutIfNeeded()
        guard let used = cards.firstIndex(where: \.isInUse) else {
            Issue.record("no slot is in use")
            return
        }
        #expect(used == 4)
        let tile = lane.tiles[used]
        let frame = tile.convert(tile.bounds, to: lane)
        #expect(frame.minX >= 0 && frame.maxX <= 402)
    }
}
