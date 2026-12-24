import TailscodeCore
import UIKit

/// Home's window into the Colosseum: one button across all of the phone's bar its other buttons leave free, with the
/// fight in it. It is the bar's title view, which a bar gives whatever room is left, so it makes way for a button that
/// comes and takes the room back when that one goes.
@MainActor
final class ColosseumBarWindow: UIButton {
    let glimpse = ColosseumGlimpseView()
    var onPress: (() -> Void)?
    /// A finger came down on it, or left it for nothing.
    var onTouch: ((Bool) -> Void)?
    /// What a long press on it offers, asked for as it opens.
    var onMenu: (() -> UIMenu)?
    private var needsYou = false

    /// As high as the buttons beside it, and before iOS 26 within the lower bar of a phone on its side.
    private var high: CGFloat {
        if #available(iOS 26.0, *) { return 44 }
        return traitCollection.verticalSizeClass == .compact ? 30 : 36
    }
    /// How much of its round ends nobody stands in.
    private static let round = 10.0

    init() {
        super.init(frame: CGRect(x: 0, y: 0, width: 200, height: 44))
        translatesAutoresizingMaskIntoConstraints = false
        glimpse.frame = bounds
        glimpse.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        glimpse.insets = .init(left: Self.round, right: Self.round)
        addSubview(glimpse)
        glimpse.onNeeds = { [weak self] in self?.mark($0) }
        trim()
        registerForTraitChanges([UITraitUserInterfaceStyle.self, ThemeIdentityTrait.self, UITraitDisplayScale.self]) { (it: ColosseumBarWindow, _) in
            it.trim()
        }
        registerForTraitChanges([UITraitVerticalSizeClass.self]) { (it: ColosseumBarWindow, _) in it.invalidateIntrinsicContentSize() }
        addAction(UIAction { [weak self] _ in self?.press() }, for: .primaryActionTriggered)
        addAction(UIAction { [weak self] _ in self?.touch(true) }, for: .touchDown)
        addAction(UIAction { [weak self] _ in self?.touch(false) }, for: [.touchUpOutside, .touchCancel, .touchDragExit])
        isContextMenuInteractionEnabled = true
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

    /// Wider than any bar, so it is given all there is.
    override var intrinsicContentSize: CGSize { CGSize(width: UIView.layoutFittingExpandedSize.width, height: high) }

    override func sizeThatFits(_ size: CGSize) -> CGSize { CGSize(width: size.width, height: min(size.height, high)) }

    override func layoutSubviews() {
        super.layoutSubviews()
        glimpse.corner = bounds.height / 2
    }

    /// The fight stands still under a finger, so what is pressed is what the world grows out of.
    private func touch(_ isDown: Bool) {
        glimpse.setHeld(isDown, by: .press)
        onTouch?(isDown)
    }

    /// It stands still until the world has taken its place, or goes on by itself where nothing opened.
    private func press() {
        onPress?()
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            self?.glimpse.setHeld(false, by: .press)
        }
    }

    /// The pill and nothing round it, so its menu never lifts a square plate out of the bar.
    private var pill: UITargetedPreview? {
        guard window != nil else { return nil }
        let parameters = UIPreviewParameters()
        parameters.backgroundColor = .clear
        parameters.visiblePath = UIBezierPath(roundedRect: bounds, cornerRadius: bounds.height / 2)
        return UITargetedPreview(view: self, parameters: parameters)
    }

    override func contextMenuInteraction(
        _ interaction: UIContextMenuInteraction, configurationForMenuAtLocation location: CGPoint
    ) -> UIContextMenuConfiguration? {
        guard let menu = onMenu?() else { return nil }
        return UIContextMenuConfiguration.offering(actionProvider: { _ in menu })
    }

    /// The menu hangs from under the middle of it, wherever the finger is.
    override func menuAttachmentPoint(for configuration: UIContextMenuConfiguration) -> CGPoint { CGPoint(x: bounds.midX, y: bounds.maxY) }

    override func contextMenuInteraction(
        _ interaction: UIContextMenuInteraction, configuration: UIContextMenuConfiguration, highlightPreviewForItemWithIdentifier identifier: any NSCopying
    ) -> UITargetedPreview? { pill }

    override func contextMenuInteraction(
        _ interaction: UIContextMenuInteraction, configuration: UIContextMenuConfiguration, dismissalPreviewForItemWithIdentifier identifier: any NSCopying
    ) -> UITargetedPreview? { pill }

    override var isHighlighted: Bool {
        didSet {
            guard isHighlighted != oldValue else { return }
            let isDown = isHighlighted
            UIView.animate(
                withDuration: isDown ? 0.12 : 0.36, delay: 0, usingSpringWithDamping: isDown ? 1 : 0.6, initialSpringVelocity: 0,
                options: [.allowUserInteraction, .beginFromCurrentState]
            ) { self.glimpse.transform = isDown ? CGAffineTransform(scaleX: 0.97, y: 0.94) : .identity }
        }
    }

    func update(signal: PresenceSignal) { accessibilityValue = signal.spoken }

    private func mark(_ needs: Bool) {
        needsYou = needs
        trim()
    }

    /// The line round it: hardly there, and in the colour of what waits while somebody waits.
    private func trim() {
        glimpse.layer.borderWidth = needsYou ? 2 : 1 / max(1, traitCollection.displayScale)
        glimpse.layer.borderColor = (needsYou ? ActivityTone.attention.color : UIColor.white.withAlphaComponent(0.28)).resolvedColor(with: traitCollection).cgColor
    }
}
