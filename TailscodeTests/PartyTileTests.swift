import CodingAgentKit
import Foundation
import Testing
import TailscodeCore
import UIKit

@testable import Tailscode

/// A tile is one control, and a press anywhere on it has to arrive as the tile's own: a label or a
/// mark under the finger must never be the view a press begins on. While the party is being
/// arranged the model and the level are buttons of their own, and only the two real controls inside
/// a tile keep their touches.
@MainActor
struct PartyTileTests {
    private static let opus = ModelInfo(
        id: "claude-opus-5", name: "Claude Opus 5", providerID: "anthropic", variants: ["low", "high"])

    private static func cards(_ slots: [PartySlot?], isCurrent: Bool = true, reachable: Bool = true) -> [PartyCard] {
        let source = ModelSource(
            profileID: "arch", name: "Arch", backend: .claudeCode, models: [opus], isCurrent: isCurrent,
            allowsServerDefault: true, acceptsAnyModelID: true, isReachable: reachable)
        return PartyReading.cards(slots: slots, sources: [source], model: nil, effort: nil, agentOptions: [])
    }

    private static func slot(_ name: String? = "Daily", _ effort: PresetEffort = .level("high")) -> PartySlot {
        PartySlot(preset: ModelPreset(selection: opus.selection, effort: effort), name: name)
    }

    private func tile(arranging: Bool) -> PartyTileView {
        let view = PartyTileView(slot: 0)
        view.wear(Self.cards([Self.slot()])[0], pose: .init(isArranging: arranging))
        view.frame = CGRect(x: 0, y: 0, width: 118, height: view.height(at: 118))
        view.layoutIfNeeded()
        return view
    }

    private func points(in bounds: CGRect) -> [CGPoint] {
        stride(from: bounds.minX + 6, to: bounds.maxX - 6, by: 9).flatMap { x in
            stride(from: bounds.minY + 6, to: bounds.maxY - 6, by: 9).map { CGPoint(x: x, y: $0) }
        }
    }

    @Test func everyPointOnAStandingTileIsTheTileItself() {
        let view = tile(arranging: false)
        for point in points(in: view.bounds) {
            #expect(view.hitTest(point, with: nil) === view, "at \(point)")
        }
    }

    @Test func aStandingTileTakesAPressAnywhereOnIt() {
        let view = tile(arranging: false)
        var taken = 0
        view.onTake = { taken += 1 }
        view.onReplace = { Issue.record("replacing is for arranging") }
        view.press(at: CGPoint(x: view.bounds.midX, y: view.bounds.midY))
        view.press(at: nil)
        #expect(taken == 2)
    }

    @Test func arrangingTheTwoWellsAreButtonsAndNothingElseIs() {
        let view = tile(arranging: true)
        var said: [String] = []
        view.onTake = { Issue.record("a tile being arranged is not taken") }
        view.onReplace = { said.append("model") }
        view.onStep = { said.append("level") }
        view.press(at: view.modelWellCenter)
        view.press(at: view.levelWellCenter)
        view.press(at: CGPoint(x: view.bounds.maxX - 4, y: 4))
        view.press(at: nil)
        #expect(said == ["model", "level"])
    }

    @Test func arrangingTheNameAndTheBadgeKeepTheirOwnTouches() {
        let view = tile(arranging: true)
        let hits = points(in: view.bounds).compactMap { view.hitTest($0, with: nil) }
        #expect(hits.contains { $0 is UITextView })
        #expect(hits.contains { $0 is UIButton })
        #expect(hits.contains { $0 === view })
        #expect(!hits.contains { $0 is UILabel || $0 is UIImageView })
    }

    @Test func theWordUnderTheNameIsTheOneWorthSaying() {
        func word(_ card: PartyCard) -> String? { PartyTileView.detail(of: card)?.string }
        #expect(word(Self.cards([Self.slot()])[0]) == "Opus")
        #expect(word(Self.cards([Self.slot(nil)])[0]) == "high")
        #expect(word(Self.cards([Self.slot(nil)], isCurrent: false)[0])?.contains("Arch") == true)
        #expect(word(Self.cards([Self.slot()], reachable: false)[0]) == "not answering")
        #expect(word(Self.cards([])[0]) == nil)
    }

    @Test func theLaneIsAsTallAsItsTallestTileAndSlidesOnlyWhenItHasTo() {
        let lane = PartyLaneView()
        lane.say(
            .init(
                cards: Self.cards([Self.slot("Nightly reviewer of all"), Self.slot(nil)]), news: [], isBusy: false,
                follows: false))
        for width in [320, 402, 744, 1024] as [CGFloat] {
            lane.fit(width: width)
            let frames = lane.tiles.map(\.frame)
            #expect(Set(frames.map { ($0.height * 2).rounded() }).count == 1)
            #expect(zip(frames, frames.dropFirst()).allSatisfy { $0.maxX < $1.minX })
            let slides = (frames.last?.maxX ?? 0) > width
            #expect(slides == (width < 744))
            if slides {
                #expect(frames.contains { $0.minX < width - 8 && $0.maxX > width }, "the next tile shows at \(width)")
            }
        }
        lane.setMode(.arranging)
        lane.fit(width: 402)
        #expect(lane.tiles.allSatisfy { $0.frame.maxX <= 402 && $0.frame.minX >= 0 })
        #expect(lane.tiles[3].frame.minY >= lane.tiles[0].frame.maxY)
    }
    @Test func aLaneTurnedToEditInsideAnAnimationHasRoomForItsHint() {
        let lane = PartyLaneView()
        lane.say(.init(cards: Self.cards([Self.slot(), Self.slot(nil)]), news: [], isBusy: false, follows: false))
        lane.fit(width: 402)
        func height() -> CGFloat {
            lane.systemLayoutSizeFitting(
                CGSize(width: 402, height: 0), withHorizontalFittingPriority: .required,
                verticalFittingPriority: .fittingSizeLevel
            ).height
        }
        let standing = height()
        var turned: CGFloat = 0
        UIView.animate(withDuration: 0.3) {
            lane.setMode(.arranging)
            turned = height()
        }
        #expect(turned > standing + 60)
        #expect(abs(turned - height()) < 0.5)
        let hint = lane.subviews.flatMap(\.subviews).flatMap(\.subviews).compactMap { $0 as? UILabel }.max { ($0.text ?? "").count < ($1.text ?? "").count }
        lane.frame = CGRect(x: 0, y: 0, width: 402, height: turned)
        lane.layoutIfNeeded()
        #expect((hint?.frame.height ?? 0) > 24, "two lines of hint stand whole")
    }
}
