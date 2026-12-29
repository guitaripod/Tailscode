import MidgarCore
import TailscodeCore
import UIKit

/// The row of pills over Home's box, which leaves the box nothing but the words and their buttons, as
/// a chat's strip does for a chat's.
///
/// They read as a sentence about the next message: what it is, where it goes, who answers and how
/// hard. The lane leads and stays, because it decides what stands after it: a chat has the project and
/// the model, a question the machine, the model and its actions, and a picture or a video the machine
/// and the settings it is made with, more than a phone is wide, which scroll out from under the lane. What the
/// person put on the bar follows a chat's and a question's own pills and scrolls the same way.
@MainActor
final class HomePills: UIView {
    /// The model that will answer and how hard, while the lane has one to choose.
    let dial = ModelDialPill(on: .lane)
    let video = HomeVideoChips()
    let image = HomeImageChips()

    var onLane: (() -> Void)?
    var onDestination: (() -> Void)?
    var onActions: (() -> Void)?
    /// One of the person's own pills was pressed.
    var onItem: ((BarItem, ChatChip) -> Void)?
    var onEdit: (() -> Void)?

    /// Whether the machine aimed at has a model or a level to choose, which only a lane that starts a
    /// conversation shows.
    var offersDial = false {
        didSet {
            guard offersDial != oldValue else { return }
            UIView.performWithoutAnimation {
                seat()
                layoutIfNeeded()
            }
        }
    }

    var isEnabled = true {
        didSet {
            [lane, destination].forEach { $0.isEnabled = isEnabled }
            dial.isEnabled = isEnabled
            extras.forEach { $0.chip.isEnabled = isEnabled }
        }
    }

    private let lane = ChatChip(kind: .control)
    private let destination = ChatChip(kind: .control)
    private let actions = ChatChip.choice(symbol: "bolt.fill", title: String(localized: "Actions"))
    private let scroll = FactsScrollView()
    private let stack = UIStackView()
    /// The pills no message can do without, which are seen at once in a lane that has no more of its own.
    private let core = UIStackView()
    private var extras: [(item: BarItem, chip: ChatChip)] = []
    private lazy var edit = ChatChip.barEdit { [weak self] in self?.onEdit?() }
    /// Whether a pill can do anything where the message is going.
    private var canPress: (BarItem) -> Bool = { _ in true }
    private var shown = QuickAskLane.chat
    private static let arrival = "arrival"
    private static let spacing = CGFloat(ChatChrome.factChip(on: .touch).spacing)
    /// How far past the drawn pills a finger still reaches them: down to the box, and further up, where a
    /// thumb lands short of a row this low.
    private static let reach = UIEdgeInsets(top: -16, left: 0, bottom: -2 * Theme.Spacing.xs, right: 0)
    /// The least of where a message goes that is still worth reading.
    private static let leastDestination: CGFloat = 76
    /// Holds the row to the width there is by cutting the destination short, for a lane whose pills are few
    /// enough to be seen at once.
    private lazy var fits = core.widthAnchor.constraint(
        lessThanOrEqualTo: scroll.frameLayoutGuide.widthAnchor, constant: -(Self.spacing + Theme.Spacing.l))

    override init(frame: CGRect) {
        super.init(frame: frame)
        build()
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    private func build() {
        translatesAutoresizingMaskIntoConstraints = false
        lane.translatesAutoresizingMaskIntoConstraints = false
        lane.addAction(UIAction { [weak self] _ in self?.onLane?() }, for: .touchUpInside)
        destination.yields(downTo: Self.leastDestination)
        destination.addAction(UIAction { [weak self] _ in self?.onDestination?() }, for: .touchUpInside)
        actions.accessibilityLabel = String(localized: "Actions")
        actions.accessibilityHint = String(localized: "Your quick ask actions, from the desktop")
        actions.addAction(UIAction { [weak self] _ in self?.onActions?() }, for: .touchUpInside)
        arrivals.forEach { $0.isHidden = true }

        for row in [core, stack] {
            row.axis = .horizontal
            row.alignment = .center
            row.spacing = Self.spacing
            row.translatesAutoresizingMaskIntoConstraints = false
        }
        [destination, dial, actions].forEach(core.addArrangedSubview)
        [core, video, image].forEach(stack.addArrangedSubview)
        scroll.showsHorizontalScrollIndicator = false
        scroll.alwaysBounceHorizontal = false
        scroll.contentInsetAdjustmentBehavior = .never
        scroll.contentInset = UIEdgeInsets(top: 0, left: Self.spacing, bottom: 0, right: Theme.Spacing.l)
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(stack)
        addSubview(scroll)
        addSubview(lane)
        fits.priority = UILayoutPriority(700)
        NSLayoutConstraint.activate([
            lane.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Theme.Spacing.l),
            lane.centerYAnchor.constraint(equalTo: centerYAnchor),
            scroll.leadingAnchor.constraint(equalTo: lane.trailingAnchor),
            scroll.trailingAnchor.constraint(equalTo: trailingAnchor),
            scroll.topAnchor.constraint(equalTo: topAnchor),
            scroll.bottomAnchor.constraint(equalTo: bottomAnchor),
            stack.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor),
            stack.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor),
            scroll.frameLayoutGuide.heightAnchor.constraint(equalTo: scroll.contentLayoutGuide.heightAnchor),
            stack.heightAnchor.constraint(greaterThanOrEqualTo: lane.heightAnchor),
        ])
        accessibilityContainerType = .semanticGroup
        accessibilityElements = [lane, scroll]
        show(.chat)
    }

    /// Says `next` and stands what it needs after it. The accent is worn anywhere but in the everyday lane,
    /// because in the others a send goes somewhere a glance has to be able to confirm.
    ///
    /// The row is the new lane's at once, each pill in its place and pressed there, and `animated` only fades
    /// in what the last lane did not have. A stack view told to hide its views inside an animation keeps a
    /// count of its own, and a lane walked on before the last one had landed left pills of two lanes over
    /// each other, some of them drawn and deaf.
    func show(_ next: QuickAskLane, animated: Bool = false) {
        let stoodBefore = arrivals.filter { !$0.isHidden }
        shown = next
        UIView.performWithoutAnimation {
            say(next)
            seat()
            scroll.contentOffset.x = -scroll.contentInset.left
            layoutIfNeeded()
        }
        arrivals.forEach { $0.layer.removeAnimation(forKey: Self.arrival) }
        guard animated, window != nil else { return }
        arrivals.filter { !$0.isHidden && !stoodBefore.contains($0) }.forEach(fadeIn)
    }

    private func say(_ next: QuickAskLane) {
        let isElsewhere = next != .chat
        lane.text = next.word
        lane.setSymbol(next.symbol)
        lane.isAccented = isElsewhere
        lane.accessibilityLabel = next.word
        lane.accessibilityValue = next.spoken
        lane.accessibilityTraits = isElsewhere ? [.button, .selected] : [.button]
        fits.isActive = !next.needsRenderer
    }

    /// Stands the pills of the lane shown and no others.
    private func seat() {
        let wanted: [(view: UIView, stands: Bool)] = [
            (dial, offersDial && !shown.needsRenderer), (actions, shown == .ask), (video, shown == .video),
            (image, shown == .image),
        ]
        for (view, stands) in wanted where view.isHidden == stands { view.isHidden = !stands }
        for (item, chip) in extras {
            let isAway = shown.needsRenderer || (item.button == .actions && shown == .ask) || !canPress(item)
            if chip.isHidden != isAway { chip.isHidden = isAway }
        }
        edit.isHidden = shown.needsRenderer || extras.isEmpty
        scroll.delaysContentTouches = shown.needsRenderer || !extras.isEmpty
    }

    /// Stands the person's own pills after the lane's, in their order, and the way to change them last. With none
    /// of them the row is what the message needs and no more.
    func carry(_ items: [BarItem], menu: (BarItem) -> UIMenu?) {
        extras.forEach { $0.chip.removeFromSuperview() }
        extras = items.map { item in
            let chip = ChatChip.bar(item)
            chip.menu = menu(item)
            chip.isEnabled = isEnabled
            chip.addAction(
                UIAction { [weak self, weak chip] _ in chip.map { self?.onItem?(item, $0) } }, for: .touchUpInside)
            stack.addArrangedSubview(chip)
            return (item, chip)
        }
        stack.addArrangedSubview(edit)
        seat()
    }

    /// Hides the pills that could do nothing where the message is going.
    func offer(where canPress: @escaping (BarItem) -> Bool) {
        self.canPress = canPress
        seat()
    }

    /// Everything after the destination, which is what a lane brings and takes away.
    private var arrivals: [UIView] { [dial, actions, video, image] }

    /// Shows a pill coming up while it already stands, so a finger never waits for it.
    private func fadeIn(_ view: UIView) {
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.preferredFrameRateRange = MidgarFrameRate.motion.range()
        fade.fromValue = 0
        fade.duration = 0.2
        fade.timingFunction = CAMediaTimingFunction(name: .easeOut)
        view.layer.add(fade, forKey: Self.arrival)
    }

    /// - Parameter opensChooser: a tap asks where the message should go, and the menu waits behind a hold;
    ///   otherwise the menu is what a tap opens.
    func setDestination(icon: UIImage?, title: String, spoken: String, menu: UIMenu, opensChooser: Bool) {
        destination.setImage(icon)
        destination.text = title
        destination.menu = menu
        destination.showsMenuAsPrimaryAction = !opensChooser
        destination.accessibilityLabel = spoken
    }

    /// The pill under `point` or within a finger's reach of it, and the row itself where there is more of it
    /// than fits. The air between two pills is the nearer one's, so a thumb that lands there is not lost, and
    /// the air after the last is the board's, which goes on under it.
    private func pill(at point: CGPoint, with event: UIEvent?) -> UIView? {
        guard !isHidden, alpha > 0.01, isUserInteractionEnabled else { return nil }
        if lane.frame.inset(by: Self.reach).contains(point) { return lane }
        guard scroll.frame.inset(by: Self.reach).contains(point) else { return nil }
        let inner = scroll.frame.contains(point) ? point : TouchSlop.clamped(point, in: scroll.frame)
        guard let hit = scroll.hitTest(convert(inner, to: scroll), with: event) else { return nil }
        let isAir = hit === scroll || hit is UIStackView
        guard isAir else { return hit }
        if let beside = pill(beside: inner, with: event) { return beside }
        let room = scroll.bounds.width - scroll.contentInset.left - scroll.contentInset.right
        return scroll.contentSize.width > room + 0.5 ? scroll : nil
    }

    /// The pill whose edge is within half a gap of `point`, which lies in the air of the row.
    private func pill(beside point: CGPoint, with event: UIEvent?) -> UIView? {
        let gap = Self.spacing / 2 + 0.5
        if abs(point.x - lane.frame.maxX) <= gap { return lane }
        for pill in Self.standing(in: stack) {
            let frame = pill.convert(pill.bounds, to: self)
            guard abs(point.x - frame.midX) <= frame.width / 2 + gap else { continue }
            return pill.hitTest(convert(TouchSlop.clamped(point, in: frame), to: pill), with: event)
        }
        return nil
    }

    /// The pills that stand in `stack`, those of a lane's own furniture among them.
    private static func standing(in stack: UIStackView) -> [UIView] {
        stack.arrangedSubviews.filter { !$0.isHidden }.flatMap { view in
            (view as? UIStackView).map(standing) ?? [view]
        }
    }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool { pill(at: point, with: event) != nil }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? { pill(at: point, with: event) }
}

extension ChatChip {
    /// A chip that makes a choice, in the row over Home's box.
    static func choice(symbol: String, title: String, tone: ActivityTone = .quiet, most: CGFloat = 180) -> ChatChip {
        let chip = ChatChip(kind: .control)
        chip.setSymbol(symbol, tone: tone)
        chip.text = title
        chip.limitText(toPoints: most)
        return chip
    }
}
