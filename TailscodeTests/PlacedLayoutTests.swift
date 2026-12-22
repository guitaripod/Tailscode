import SwiftUI
import Testing

@testable import Tailscode

/// A surface may offer a card a size without an end. A view placed by such a size ends the process
/// it is drawn in, so each of these either draws or takes the whole test run down.
@MainActor
@Suite("Cards in endless room")
struct PlacedLayoutTests {
    private static let proposals = [
        ProposedViewSize(width: .infinity, height: 160), ProposedViewSize(width: 360, height: .infinity),
        ProposedViewSize(width: .infinity, height: .infinity), .unspecified, ProposedViewSize(width: 372, height: 160),
    ]

    @Test("Every board draws whatever room it is offered", arguments: [1, 2, 3, 4, 6])
    func boards(count: Int) {
        let model = BoardModel(state: CardSamples.board(count: count), server: "studio", isStale: true)
        for proposal in Self.proposals {
            for view in [
                AnyView(BoardLockScreen(model: model, drawsGround: true)), AnyView(BoardIslandRows(model: model)),
                AnyView(BoardDots(model: model)), AnyView(SmallBoard(model: model)), AnyView(BoardIslandTitle(model: model)),
            ] {
                let renderer = ImageRenderer(content: view)
                renderer.proposedSize = proposal
                _ = renderer.cgImage
            }
        }
    }
}
