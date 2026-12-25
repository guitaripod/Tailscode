import TailscodeCore
import Testing
import UIKit

@testable import Tailscode

/// An empty stage and the box under it, with a keyboard up and without one.
@MainActor
struct StudioInvitationTests {
    private static let starters = ImageGenBrief.examples.map {
        StudioStarter(title: $0.title, detail: $0.detail, symbol: $0.symbol)
    }

    /// The system's keyboard guide gives way to whatever is stronger than itself, and the words then stayed
    /// at the foot of the screen behind the keyboard.
    @Test func theWordsRiseWithAKeyboardGuideThatIsNotRequired() {
        let host = UIView(frame: CGRect(x: 0, y: 0, width: 420, height: 912))
        let keyboard = UILayoutGuide()
        host.addLayoutGuide(keyboard)
        let dock = StudioDock()
        host.addSubview(dock)
        dock.ride(keyboard.topAnchor)
        let up = keyboard.topAnchor.constraint(equalTo: host.bottomAnchor, constant: -347)
        up.priority = UILayoutPriority(750)
        NSLayoutConstraint.activate([
            up, dock.leadingAnchor.constraint(equalTo: host.leadingAnchor),
            dock.trailingAnchor.constraint(equalTo: host.trailingAnchor),
            dock.bottomAnchor.constraint(equalTo: host.bottomAnchor),
        ])
        host.layoutIfNeeded()

        #expect(dock.box.convert(dock.box.bounds, to: host).maxY <= 912 - 347)
    }

    /// With nothing in the box and a picture out, the button is off and turns; words light it again.
    @Test func theButtonWaitsWithAnEmptyBox() {
        let go = StudioGoButton()
        go.say("Painting", symbol: ImageGenEntryPoint.symbol, isBusy: true)
        #expect(go.configuration?.showsActivityIndicator == true)
        #expect(go.accessibilityLabel == "Painting")
        go.say("Generate", symbol: ImageGenEntryPoint.symbol)
        #expect(go.configuration?.showsActivityIndicator == false)
    }

    /// A hint too long for its line ends in it, and never runs on under the control at the foot of the box.
    @Test func theHintKeepsClearOfTheControl() throws {
        let box = StudioPromptBox()
        box.widthAnchor.constraint(equalToConstant: 230).isActive = true
        box.hint = String(repeating: "words to paint from ", count: 4)
        box.enhance.apply(busy: false, undoing: false, enabled: false, helper: nil, recalling: true)
        box.layoutIfNeeded()
        let hint = try #require(box.subviews.compactMap { $0 as? UILabel }.first)
        #expect(!hint.isHidden && abs(hint.frame.width - 204) < 1)
        #expect(hint.frame.maxY <= box.enhance.frame.minY + 1)
    }

    /// A stage a keyboard has made short drops the starters whole, also when it learns of it in the middle of
    /// the keyboard's own animation.
    @Test func aShortStageShowsNoPartOfTheStarters() throws {
        let stage = StudioStageView(frame: CGRect(x: 0, y: 0, width: 396, height: 560))
        var state = StudioStageState()
        state.emptyTitle = ImageGenWords.stageEmptyKept
        state.starters = Self.starters
        stage.apply(state)
        stage.layoutIfNeeded()
        let grid = try #require(Self.grid(in: stage))
        #expect(!grid.isHidden)
        #expect(stage.bounds.contains(grid.convert(grid.bounds, to: stage)))

        UIView.animate(withDuration: 0.3) {
            for height in [300.0, 220, 230] {
                stage.frame.size.height = height
                stage.layoutIfNeeded()
            }
        }
        #expect(grid.isHidden)

        stage.frame.size.height = 560
        stage.layoutIfNeeded()
        #expect(!grid.isHidden)
    }

    @Test func theStartersAreCardsOfOneSizeThatFillTheHeightTheyAskFor() {
        let grid = StudioStarterGrid()
        grid.show(Self.starters)
        let plain = grid.height(within: 372, detailed: false)
        let height = grid.height(within: 372, detailed: true)
        grid.frame = CGRect(x: 0, y: 0, width: 372, height: height)
        grid.layoutIfNeeded()

        #expect(plain < height)
        #expect(grid.subviews.count == Self.starters.count)
        #expect(Set(grid.subviews.map(\.bounds.size.height)).count == 1)
        #expect(grid.subviews.map(\.frame.maxY).max() == height)
        #expect(grid.subviews.allSatisfy { grid.bounds.contains($0.frame) })
    }

    private static func grid(in view: UIView) -> StudioStarterGrid? {
        (view as? StudioStarterGrid) ?? view.subviews.lazy.compactMap(grid(in:)).first
    }
}
