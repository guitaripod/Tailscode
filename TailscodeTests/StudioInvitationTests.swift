import MidgarMedia
import MidgarMediaUI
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
        let resting = dock.bottomAnchor.constraint(equalTo: host.bottomAnchor, constant: -StudioRoom.shore)
        resting.priority = StudioRoom.resting
        NSLayoutConstraint.activate([
            up, resting, dock.leadingAnchor.constraint(equalTo: host.leadingAnchor),
            dock.trailingAnchor.constraint(equalTo: host.trailingAnchor),
        ])
        host.layoutIfNeeded()

        #expect(dock.frame.maxY <= 912 - 347)
        #expect(dock.box.convert(dock.box.bounds, to: host).maxY < dock.frame.maxY)
        up.constant = 0
        host.setNeedsLayout()
        host.layoutIfNeeded()
        #expect(dock.frame.maxY == 912 - StudioRoom.shore)
    }

    /// With nothing in the box and a picture out, the button turns; words light it again.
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

    /// A button with nothing to send yet still takes a press, and does not look like one that sends.
    @Test func theButtonIsNeverDead() {
        let go = StudioGoButton()
        go.say("Generate", symbol: ImageGenEntryPoint.symbol, isReady: false)
        let waiting = go.configuration?.baseBackgroundColor
        #expect(go.isEnabled)
        go.say("Generate", symbol: ImageGenEntryPoint.symbol)
        #expect(go.isEnabled && go.configuration?.baseBackgroundColor != waiting)
    }

    /// A stage a keyboard has made short drops the starters whole, also when it learns of it in the middle of
    /// the keyboard's own animation.
    @Test func aShortStageShowsNoPartOfTheStarters() throws {
        let (stage, _) = Self.stage(width: 396, height: 560)
        var state = MediaStageState()
        state.emptyTitle = ImageGenWords.stageEmptyKept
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

    @Test func theStartersAreOfOneSizeAndFillTheHeightTheyAskFor() {
        let grid = StudioStarterGrid()
        grid.show(Self.starters)
        let height = grid.height(within: 372)
        grid.frame = CGRect(x: 0, y: 0, width: 372, height: height)
        grid.layoutIfNeeded()

        #expect(grid.subviews.count == Self.starters.count)
        #expect(Set(grid.subviews.map(\.bounds.size.height)).count == 1)
        #expect(grid.subviews.allSatisfy { $0.bounds.height >= 44 })
        #expect(grid.subviews.map(\.frame.maxY).max() == height)
        #expect(grid.subviews.allSatisfy { grid.bounds.contains($0.frame) })
    }

    /// What is said and offered on an empty stage stays inside what the bars leave of it, whatever that is.
    @Test func nothingOnAnEmptyStageLiesUnderTheBars() {
        let (stage, column) = Self.stage(width: 402, height: 874)
        var state = MediaStageState()
        state.emptyTitle = ImageGenWords.stageEmptyKept
        stage.apply(state)
        for height in stride(from: 120.0, through: 520, by: 40) {
            let clear = CGRect(x: 0, y: 116, width: 402, height: height)
            stage.opening = MediaOpening(
                clear: MediaRect(clear), reach: MediaRect(CGRect(x: 0, y: 0, width: 402, height: 700)))
            stage.layoutIfNeeded()
            for part in column.subviews where !part.isHidden {
                #expect(clear.insetBy(dx: 0, dy: -1).contains(part.frame), "\(height): \(part.frame)")
            }
        }
    }

    /// A picture fills the width and a sketch does not move it: what is on the stage is where the opening drew it.
    @Test func aFinishedPictureGoesFromEdgeToEdge() {
        let (stage, _) = Self.stage(width: 402, height: 874)
        stage.opening = MediaOpening(
            clear: MediaRect(CGRect(x: 0, y: 116, width: 402, height: 430)),
            reach: MediaRect(CGRect(x: 0, y: 0, width: 402, height: 720)), hidden: 0.22)
        var state = MediaStageState()
        state.face = .finished
        state.ratio = 1.5
        state.picture = UIImage(systemName: "photo")
        stage.apply(state)
        stage.layoutIfNeeded()
        #expect(!stage.pictureView.isHidden)
        #expect(stage.pictureView.frame.minX == 0 && stage.pictureView.frame.width == 402)
        #expect(stage.pictureCorner == 0)
    }

    /// What stopped without a picture is still said, and a stage with a picture says it under that.
    @Test func aStageThatStoppedSaysSo() {
        let (stage, column) = Self.stage(width: 402, height: 874)
        var state = MediaStageState(face: .stopped)
        state.sentence = "Stopped"
        stage.apply(state)
        #expect(!column.isHidden)
        #expect(column.subviews.contains { !$0.isHidden && ($0 as? UILabel)?.text == "Stopped" })
        state.picture = UIImage(systemName: "photo")
        stage.apply(state)
        #expect(column.isHidden)
    }

    private static func stage(width: CGFloat, height: CGFloat) -> (MediaStageView, StudioStageColumn) {
        let column = StudioStageColumn()
        column.starters = starters
        let stage = MediaStageView(look: .studio, furniture: column)
        stage.frame = CGRect(x: 0, y: 0, width: width, height: height)
        return (stage, column)
    }

    private static func grid(in view: UIView) -> StudioStarterGrid? {
        (view as? StudioStarterGrid) ?? view.subviews.lazy.compactMap(grid(in:)).first
    }
}
