import TailscodeCore
import UIKit

/// Home's window into the Colosseum: the phone's own top right corner, from the Dynamic Island to the edge and down to
/// the foot of the bar, with the status icons in its sky. The picture lies in Home's view, so it goes wherever Home
/// goes; what is pressed is `button`, a clear one the bar keeps room for over it.
@MainActor
final class ColosseumCorner: UIView {
    let glimpse = ColosseumGlimpseView()
    let button = ColosseumCornerButton()
    private let edge = CAShapeLayer()
    private let haze = CAGradientLayer()
    private var status: CGFloat = 0
    private var needsYou = false

    /// How round its one free corner is.
    private static let round: CGFloat = 30
    /// How far under the bar it reaches.
    private static let below: CGFloat = 6

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        accessibilityElementsHidden = true
        layer.cornerRadius = Self.round
        layer.cornerCurve = .continuous
        layer.maskedCorners = [.layerMinXMaxYCorner]
        clipsToBounds = true
        glimpse.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        addSubview(glimpse)
        layer.addSublayer(haze)
        edge.fillColor = nil
        layer.addSublayer(edge)
        glimpse.onNeeds = { [weak self] in self?.mark($0) }
        button.onHighlight = { [weak self] in self?.press($0) }
        registerForTraitChanges([UITraitUserInterfaceStyle.self, ThemeIdentityTrait.self, UITraitDisplayScale.self]) { (it: ColosseumCorner, _) in
            it.trim()
            it.mist()
        }
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// A corner put away takes its window along, which cannot see for itself that what it lies in is hidden.
    override var isHidden: Bool { didSet { glimpse.setHeld(isHidden, by: .away) } }

    /// Takes its place in a screen as large as `size` that keeps `safe` clear, with the status bar down to `status`.
    func stand(in size: CGSize, safe: UIEdgeInsets, status: CGFloat) {
        let wide = Self.width(in: size.width) + safe.right, tall = safe.top + Self.below
        let place = CGRect(x: size.width - wide, y: 0, width: wide, height: max(44, tall))
        self.status = status
        if frame != place { frame = place }
        glimpse.insets = .init(top: Double(max(0, status - 14)), left: 0, bottom: 0, right: Double(safe.right))
        button.wide = wide - safe.right - Self.margin
    }

    /// What is right of the island on a phone with one, and as much on any other.
    private static func width(in screen: CGFloat) -> CGFloat { min(150, max(116, (screen / 2 - 71).rounded())) }

    /// What the bar itself keeps between its last button and the edge.
    private static let margin: CGFloat = 16

    override func layoutSubviews() {
        super.layoutSubviews()
        trim()
        mist()
    }

    /// The top of the sky goes over into the page, whose own colour the status icons are made to be read on.
    private func mist() {
        let page = Theme.Color.groupedBackground.resolvedColor(with: traitCollection), isDark = traitCollection.userInterfaceStyle == .dark
        let icons = max(0, status - 14), foot = max(1, status + 12)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        haze.isHidden = status < 1
        haze.frame = CGRect(x: 0, y: 0, width: bounds.width, height: foot)
        haze.colors = [isDark ? 0.62 : 0.94, isDark ? 0.46 : 0.80, 0].map { page.withAlphaComponent($0).cgColor }
        haze.locations = [0, NSNumber(value: Double(icons / foot)), 1]
        CATransaction.commit()
    }

    /// The line round its free edges: hardly there, and in the colour of what waits while somebody waits.
    private func trim() {
        let line = needsYou ? 2 : 1 / max(1, traitCollection.displayScale), box = bounds.insetBy(dx: line / 2, dy: line / 2)
        let path = UIBezierPath()
        path.move(to: CGPoint(x: box.minX, y: -4))
        path.addLine(to: CGPoint(x: box.minX, y: box.maxY - Self.round))
        path.addArc(withCenter: CGPoint(x: box.minX + Self.round, y: box.maxY - Self.round), radius: Self.round, startAngle: .pi, endAngle: .pi / 2, clockwise: false)
        path.addLine(to: CGPoint(x: bounds.maxX + 4, y: box.maxY))
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        edge.frame = bounds
        edge.path = path.cgPath
        edge.lineWidth = line
        edge.strokeColor = (needsYou ? ActivityTone.attention.color : UIColor.white.withAlphaComponent(0.22)).resolvedColor(with: traitCollection).cgColor
        CATransaction.commit()
    }

    private func mark(_ needs: Bool) {
        needsYou = needs
        trim()
    }

    private func press(_ isDown: Bool) {
        UIView.animate(withDuration: isDown ? 0.12 : 0.3, delay: 0, options: [.allowUserInteraction, .beginFromCurrentState]) {
            self.glimpse.transform = isDown ? CGAffineTransform(scaleX: 1.06, y: 1.06) : .identity
        }
    }
}

/// What is pressed of Home's window into the Colosseum: a clear button as large as the part of the window the bar
/// covers, which says what a person who cannot see the window would be told.
@MainActor
final class ColosseumCornerButton: UIButton {
    var onPress: (() -> Void)?
    var onHighlight: ((Bool) -> Void)?
    var wide: CGFloat = 116 {
        didSet {
            guard wide != oldValue else { return }
            width.constant = wide
            invalidateIntrinsicContentSize()
        }
    }
    private lazy var width = widthAnchor.constraint(equalToConstant: wide)

    init() {
        super.init(frame: CGRect(x: 0, y: 0, width: 116, height: 44))
        translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([width, heightAnchor.constraint(equalToConstant: 44)])
        addAction(UIAction { [weak self] _ in self?.onPress?() }, for: .primaryActionTriggered)
        showsMenuAsPrimaryAction = false
        showsLargeContentViewer = true
        largeContentTitle = "Colosseum"
        largeContentImage = UIImage(systemName: AgentsPresenter.symbol)
        addInteraction(UILargeContentViewerInteraction())
        isAccessibilityElement = true
        accessibilityTraits = .button
        accessibilityLabel = "Colosseum"
        accessibilityHint = String(localized: "Shows what every agent is doing")
        accessibilityIdentifier = "home.agents"
        if CarModePresenter.isAvailable {
            accessibilityCustomActions = [
                UIAccessibilityCustomAction(name: String(localized: "Car mode")) { _ in
                    CarModePresenter.presentInKeyWindow()
                    return true
                }
            ]
        }
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override var intrinsicContentSize: CGSize { CGSize(width: wide, height: 44) }

    override var isHighlighted: Bool { didSet { if isHighlighted != oldValue { onHighlight?(isHighlighted) } } }

    func update(signal: PresenceSignal) { accessibilityValue = signal.spoken }
}
