import TailscodeCore
import UIKit

/// How a studio's four parts share a screen, the same on the pictures' and on the clips': the stage, what
/// can be done about what is on it, the shelf and the brief.
///
/// The stage has whatever the others leave it. The brief is the floor, with the shelf a row over it or,
/// on a screen wide enough, a column beside everything. A screen that is wide and low has no floor to
/// give: there the brief stands beside the picture, both with all the height there is, and the shelf is a
/// column under the other thumb. Which of them it is, is Core's rule at this screen's sizes.
@MainActor
final class StudioRoom {
    /// There is nothing on the shelf, and nothing to say about it but that.
    var isBare = false
    /// A bar the system draws down a side edge carries the verbs.
    var verbsStandElsewhere = false
    /// Everything the brief does not cover, for whatever has to be read over the rest of the screen.
    let clearing = UILayoutGuide()

    private struct Posture: Equatable {
        var shelf = StudioShelfPlacement.strip
        var brief = StudioBriefPlacement.floor
        var form = StudioDock.Form.floor
        var isSlim = false
    }

    private unowned let screen: UIViewController
    private let stage: UIView
    private let verbs: StudioVerbsBar
    private let rack: StudioRack
    private let dock: StudioDock
    /// The width the stage has, and the brief with it while that is the floor.
    private let column = UILayoutGuide()
    private let verbsHeight: NSLayoutConstraint
    private let stripHeight: NSLayoutConstraint
    private let dockWidth: NSLayoutConstraint
    private var posture = Posture()
    private var standing: [NSLayoutConstraint] = []

    /// How strongly the brief is held to the foot of the screen. The system's keyboard guide gives way to
    /// anything stronger than itself and then says there is no keyboard at all, so nothing it has to lift may
    /// be near to required.
    static let resting = UILayoutPriority(500)

    private static let railWidthOfScreen: CGFloat = 960
    private static let floorMaximumWidth: CGFloat = 860
    /// What the stage takes for itself around a picture: its margins and the lines over it.
    private static let stageTrim: CGFloat = 66
    private static let pictureLeast: CGFloat = 120
    /// Under this height a card has no room for more than its words.
    private static let lowHeight: CGFloat = 240

    init(
        _ screen: UIViewController, stage: UIView, verbs: StudioVerbsBar, rack: StudioRack, dock: StudioDock
    ) {
        self.screen = screen
        self.stage = stage
        self.verbs = verbs
        self.rack = rack
        self.dock = dock
        verbsHeight = verbs.heightAnchor.constraint(equalToConstant: StudioVerbsBar.height)
        stripHeight = rack.heightAnchor.constraint(equalToConstant: rack.stripHeight)
        dockWidth = dock.widthAnchor.constraint(equalToConstant: 0)
        furnish()
    }

    private func furnish() {
        guard let view = screen.view else { return }
        for part in [stage, verbs, rack, dock] {
            part.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(part)
        }
        view.addLayoutGuide(column)
        view.addLayoutGuide(clearing)
        dock.ride(view.keyboardTopAnchor)
        let margin = Theme.Spacing.m
        let least = stage.heightAnchor.constraint(greaterThanOrEqualToConstant: 96)
        least.priority = UILayoutPriority(750)
        let across = verbs.widthAnchor.constraint(equalTo: stage.widthAnchor)
        across.priority = UILayoutPriority(750)
        verbsHeight.priority = UILayoutPriority(760)
        stripHeight.priority = UILayoutPriority(770)
        verbs.onStanding = { [weak self] in self?.settle() }
        rack.onOpenness = { [weak self] in self?.recede($0) }
        dockWidth.priority = UILayoutPriority(990)
        NSLayoutConstraint.activate([
            column.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            stage.topAnchor.constraint(equalTo: column.topAnchor, constant: 2),
            stage.leadingAnchor.constraint(equalTo: column.leadingAnchor, constant: margin),
            stage.trailingAnchor.constraint(equalTo: column.trailingAnchor, constant: -margin),
            least,
            verbs.topAnchor.constraint(equalTo: stage.bottomAnchor),
            verbs.centerXAnchor.constraint(equalTo: stage.centerXAnchor),
            verbs.leadingAnchor.constraint(greaterThanOrEqualTo: stage.leadingAnchor),
            verbs.trailingAnchor.constraint(lessThanOrEqualTo: stage.trailingAnchor),
            verbs.widthAnchor.constraint(lessThanOrEqualToConstant: 520),
            across, verbsHeight,
            clearing.topAnchor.constraint(equalTo: view.topAnchor),
            clearing.leadingAnchor.constraint(equalTo: view.leadingAnchor),
        ])
        stand()
    }

    /// Takes in the room there is now. Called before every layout, and changes nothing unless something
    /// did.
    func arrange() {
        guard let view = screen.view else { return }
        let safe = view.safeAreaInsets
        let height = screen.heightOverKeyboard
        let width = view.bounds.width - safe.left - safe.right
        guard height > 0, width > 0 else { return }
        let isTyping = screen.keyboardCover > 0
        if isTyping { rack.setOpen(false) }
        let isWide = width >= Self.railWidthOfScreen
        let free = width - (isWide ? StudioRack.railWidth : 0)
        let trim = dock.overhead(within: min(free, Self.floorMaximumWidth)) + (isTyping ? 0 : safe.bottom)
        let isTight = isTyping
            && height - trim - StudioPromptBox.leastHeight - StudioVerbsBar.height
                < Self.pictureLeast + Self.stageTrim
        let spare = height - trim - Self.pictureLeast - Self.stageTrim - (isTight ? 0 : StudioVerbsBar.height)
        dock.box.lines = StudioPromptBox.lines(
            in: min(spare, height * 0.4),
            isWide: view.traitCollection.horizontalSizeClass == .regular)
        let taken = Double(trim + dock.box.height)
        let arrangement = StudioArrangement.resolve(
            width: Double(width), height: Double(height),
            dock: StudioDockRoom(laidOut: taken, folded: taken), isBare: isBare,
            metrics: metrics(verbs: isTight ? 0 : StudioVerbsBar.height))
        let isBeside = arrangement.brief == .beside
        showVerbs(!verbsStandElsewhere && !isTight && !(isBeside && isTyping))
        if stripHeight.constant != rack.stripHeight { stripHeight.constant = rack.stripHeight }
        let isLow = isBeside && height < Self.lowHeight
        let beside = isLow ? free - (height * 1.5 + 48) : min(max(free * 0.44, 264), 460)
        if isBeside, dockWidth.constant != beside { dockWidth.constant = beside }
        dock.go.fit(isLow ? 0 : view.bounds.width)
        let next = Posture(
            shelf: arrangement.shelf, brief: arrangement.brief,
            form: isBeside ? (isLow ? .low : .card) : .floor, isSlim: !isWide)
        guard next != posture else { return }
        posture = next
        stand()
    }

    /// Core's rule at a phone's and a tablet's sizes: a column beside the stage from 960 points of width,
    /// else a row over the brief, and no row where it would leave the picture less than it is worth being
    /// shown at. The chips are always laid out.
    private func metrics(verbs: CGFloat) -> StudioMetrics {
        StudioMetrics(
            railMinimumWidth: Double(Self.railWidthOfScreen), settingsFoldHeight: 0, settingsFoldWidth: 0,
            railWidth: Double(StudioRack.railWidth), tileSide: Double(rack.stripHeight - 2), gutter: 6,
            stageMargin: Double(Self.stageTrim / 2), verbsBand: Double(verbs), dockMinimumHeight: 110,
            pictureMinimumHeight: Double(Self.pictureLeast), besideHeight: 400, besideMinimumWidth: 560,
            besideShelfHeight: Double(Self.lowHeight))
    }

    /// The verbs give the stage their room while there is nothing to ask, and all of it while something
    /// else carries them or a keyboard needs it more.
    private func showVerbs(_ shows: Bool) {
        verbs.isHidden = !shows
        let band = shows && !verbs.isEmpty ? StudioVerbsBar.height : Theme.Spacing.s
        if verbsHeight.constant != band { verbsHeight.constant = band }
    }

    /// The stage goes back a step as the gallery comes over it, and what is covered is not read out.
    private func recede(_ share: CGFloat) {
        let scale = UIAccessibility.isReduceMotionEnabled ? 1 : 1 - 0.06 * share
        stage.transform = share > 0 ? CGAffineTransform(scaleX: scale, y: scale) : .identity
        stage.alpha = 1 - 0.55 * share
        for part in [stage, verbs] { part.accessibilityElementsHidden = share == 1 }
    }

    /// The verbs came or went, and the stage gives them their room or takes it back.
    private func settle() {
        guard let view = screen.view else { return }
        view.setNeedsLayout()
        guard view.window != nil, !UIAccessibility.isReduceMotionEnabled else { return }
        UIView.animate(withDuration: 0.25, delay: 0, options: [.curveEaseOut, .beginFromCurrentState]) {
            view.layoutIfNeeded()
        }
    }

    private func stand() {
        NSLayoutConstraint.deactivate(standing)
        dock.take(posture.form)
        rack.place(posture.shelf, isSlim: posture.isSlim && posture.brief == .beside)
        standing = shelfConstraints() + (posture.brief == .floor ? floorConstraints() : besideConstraints())
        NSLayoutConstraint.activate(standing)
    }

    private func shelfConstraints() -> [NSLayoutConstraint] {
        guard let view = screen.view else { return [] }
        let safe = view.safeAreaLayoutGuide
        switch posture.shelf {
        case .strip:
            return [
                rack.topAnchor.constraint(equalTo: verbs.bottomAnchor, constant: 2),
                rack.leadingAnchor.constraint(equalTo: dock.leadingAnchor),
                rack.trailingAnchor.constraint(equalTo: dock.trailingAnchor),
                stripHeight,
            ]
        case .rail:
            return [
                rack.topAnchor.constraint(equalTo: column.topAnchor, constant: 2),
                rack.bottomAnchor.constraint(equalTo: view.bottomAnchor),
                rack.widthAnchor.constraint(
                    equalToConstant: rack.isSlim ? StudioRack.slimWidth : StudioRack.railWidth),
                rack.isSlim
                    ? rack.leadingAnchor.constraint(equalTo: safe.leadingAnchor)
                    : rack.trailingAnchor.constraint(equalTo: safe.trailingAnchor),
            ]
        case .away:
            return [
                rack.topAnchor.constraint(equalTo: verbs.bottomAnchor),
                rack.leadingAnchor.constraint(equalTo: view.leadingAnchor),
                rack.trailingAnchor.constraint(equalTo: view.trailingAnchor),
                rack.heightAnchor.constraint(equalToConstant: 0),
            ]
        }
    }

    /// Where the stage begins and where everything that is not a column of tiles ends.
    private var sides: (leading: NSLayoutXAxisAnchor, trailing: NSLayoutXAxisAnchor) {
        let safe = screen.view.safeAreaLayoutGuide
        guard posture.shelf == .rail else { return (safe.leadingAnchor, safe.trailingAnchor) }
        return rack.isSlim
            ? (rack.trailingAnchor, safe.trailingAnchor) : (safe.leadingAnchor, rack.leadingAnchor)
    }

    private func floorConstraints() -> [NSLayoutConstraint] {
        guard let view = screen.view else { return [] }
        let across = dock.widthAnchor.constraint(equalTo: column.widthAnchor)
        across.priority = UILayoutPriority(990)
        let ceiling = posture.shelf == .strip ? rack.bottomAnchor : verbs.bottomAnchor
        return [
            column.leadingAnchor.constraint(equalTo: sides.leading),
            column.trailingAnchor.constraint(equalTo: sides.trailing),
            column.bottomAnchor.constraint(equalTo: dock.topAnchor),
            dock.topAnchor.constraint(
                equalTo: ceiling, constant: posture.shelf == .strip ? Theme.Spacing.s : Theme.Spacing.xs),
            dock.centerXAnchor.constraint(equalTo: column.centerXAnchor),
            dock.widthAnchor.constraint(lessThanOrEqualToConstant: Self.floorMaximumWidth),
            dock.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            across,
            clearing.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            clearing.bottomAnchor.constraint(equalTo: dock.topAnchor),
        ]
    }

    private func besideConstraints() -> [NSLayoutConstraint] {
        guard let view = screen.view else { return [] }
        let resting = column.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor)
        resting.priority = Self.resting
        let facesRail = posture.shelf == .rail && !rack.isSlim
        let closing = dock.trailingAnchor.constraint(
            equalTo: sides.trailing, constant: facesRail ? -Theme.Spacing.s : 0)
        closing.priority = UILayoutPriority(999)
        return [
            column.leadingAnchor.constraint(equalTo: sides.leading),
            column.trailingAnchor.constraint(equalTo: dock.leadingAnchor),
            resting,
            column.bottomAnchor.constraint(
                lessThanOrEqualTo: view.keyboardTopAnchor, constant: -Theme.Spacing.xs),
            column.bottomAnchor.constraint(
                lessThanOrEqualTo: view.bottomAnchor, constant: -Theme.Spacing.s),
            verbs.bottomAnchor.constraint(equalTo: column.bottomAnchor),
            dock.topAnchor.constraint(equalTo: stage.topAnchor),
            dock.bottomAnchor.constraint(equalTo: column.bottomAnchor),
            closing,
            dock.trailingAnchor.constraint(
                lessThanOrEqualTo: view.trailingAnchor, constant: -Theme.Spacing.s),
            dockWidth,
            clearing.trailingAnchor.constraint(equalTo: dock.leadingAnchor),
            clearing.bottomAnchor.constraint(equalTo: column.bottomAnchor),
        ]
    }
}

extension StudioSideBar {
    /// Hands a screen's actions to the bar the system draws now: at the foot of one down a side edge its
    /// machine and the verbs of what is on the stage, under the thumb, and nothing at all while the bar
    /// runs across the screen, where the bar under the stage already holds them. An action is never in
    /// two places.
    func stand(on screen: UIViewController, in room: StudioRoom) {
        read(screen.traitCollection)
        if room.verbsStandElsewhere != isVertical {
            room.verbsStandElsewhere = isVertical
            screen.view.setNeedsLayout()
        }
        guard let host = screen.navigationController, host.topViewController === screen else { return }
        let wanted = toolbarItems()
        let toolbar = wanted.isEmpty ? nil : wanted
        if screen.toolbarItems != toolbar { screen.toolbarItems = toolbar }
        if host.isToolbarHidden == isVertical { host.setToolbarHidden(!isVertical, animated: false) }
    }
}
