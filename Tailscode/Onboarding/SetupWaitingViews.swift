import MidgarCore
import TailscodeCore
import UIKit

/// The address of the setup page, large enough to read across a desk. A press copies it, which puts it on the clipboard
/// of a Mac signed in to the same Apple account too.
@MainActor
final class SetupPlaceView: UIControl {
    var onCopy: (() -> Void)?

    private let place: FirstRunPlan.Place
    private let address = UILabel()
    private let glyph = UIImageView()
    private var resetTask: Task<Void, Never>?

    init(place: FirstRunPlan.Place, copyTitle: String) {
        self.place = place
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        backgroundColor = Theme.Color.accent.withAlphaComponent(0.12)
        layer.cornerRadius = Theme.Radius.control
        layer.cornerCurve = .continuous

        address.text = place.address
        address.font = UIFontMetrics(forTextStyle: .title2).scaledFont(
            for: .monospacedSystemFont(ofSize: 20, weight: .semibold))
        address.adjustsFontForContentSizeCategory = true
        address.textColor = Theme.Color.label
        address.adjustsFontSizeToFitWidth = true
        address.minimumScaleFactor = 0.5
        address.numberOfLines = 1
        address.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        showGlyph("doc.on.doc")
        glyph.tintColor = Theme.Color.accent
        glyph.contentMode = .center
        glyph.setContentHuggingPriority(.required, for: .horizontal)
        glyph.setContentCompressionResistancePriority(.required, for: .horizontal)

        let row = UIStackView(arrangedSubviews: [address, glyph])
        row.alignment = .center
        row.spacing = Theme.Spacing.s
        row.isUserInteractionEnabled = false
        row.translatesAutoresizingMaskIntoConstraints = false
        addSubview(row)
        NSLayoutConstraint.activate([
            row.topAnchor.constraint(equalTo: topAnchor, constant: Theme.Spacing.l),
            row.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -Theme.Spacing.l),
            row.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Theme.Spacing.m),
            row.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Theme.Spacing.m),
        ])
        isAccessibilityElement = true
        accessibilityTraits = .button
        accessibilityLabel = place.address
        accessibilityHint = copyTitle
        addAction(UIAction { [weak self] _ in self?.copyAddress() }, for: .touchUpInside)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override var isHighlighted: Bool {
        didSet { alpha = isHighlighted ? 0.6 : 1 }
    }

    private func copyAddress() {
        UIPasteboard.general.string = place.url
        Theme.Haptics.success()
        onCopy?()
        showGlyph("checkmark")
        resetTask?.cancel()
        resetTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.6))
            guard !Task.isCancelled else { return }
            self?.showGlyph("doc.on.doc")
        }
    }

    private func showGlyph(_ symbol: String) {
        let image = UIImage(
            systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 16, weight: .semibold))
        guard let image, glyph.image != nil, !UIAccessibility.isReduceMotionEnabled else {
            glyph.image = image
            return
        }
        glyph.setSymbolImage(image, contentTransition: .replace)
    }
}

/// This device waiting to be called: rings going out from it, which say that it is doing something while the person is
/// at their computer.
@MainActor
final class SetupListeningView: UIView {
    private let rings = SetupRingsView(symbol: DeviceWord.heroSymbol)

    init(_ listening: FirstRunPlan.Listening) {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        backgroundColor = Theme.Color.groupedBackground
        layer.cornerRadius = Theme.Radius.control
        layer.cornerCurve = .continuous

        let words = UIStackView(arrangedSubviews: [
            SetupLink.label(listening.title, role: .panelLabel, color: Theme.Color.label),
            SetupLink.label(listening.detail, role: .panelFootnote),
        ])
        words.axis = .vertical
        words.spacing = 2
        let row = UIStackView(arrangedSubviews: [rings, words])
        row.alignment = .center
        row.spacing = Theme.Spacing.m
        row.translatesAutoresizingMaskIntoConstraints = false
        addSubview(row)
        NSLayoutConstraint.activate([
            row.topAnchor.constraint(equalTo: topAnchor, constant: Theme.Spacing.m),
            row.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -Theme.Spacing.m),
            row.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Theme.Spacing.m),
            row.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Theme.Spacing.m),
        ])
        isAccessibilityElement = true
        accessibilityLabel = "\(listening.title). \(listening.detail)"
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }
}

/// Two rings that leave a symbol and fade, drawn by the render server. Still with Reduce Motion, where one ring stays.
@MainActor
final class SetupRingsView: UIView {
    private static let side: CGFloat = 48
    private static let period: CFTimeInterval = 2.4

    private let glyph = UIImageView()
    private let rings = [CAShapeLayer(), CAShapeLayer()]

    init(symbol: String) {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        for ring in rings {
            ring.fillColor = nil
            ring.lineWidth = 1.5
            layer.addSublayer(ring)
        }
        glyph.image = UIImage(
            systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 18, weight: .medium))
        glyph.tintColor = Theme.Color.accent
        glyph.contentMode = .center
        glyph.translatesAutoresizingMaskIntoConstraints = false
        addSubview(glyph)
        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: Self.side),
            heightAnchor.constraint(equalToConstant: Self.side),
            glyph.centerXAnchor.constraint(equalTo: centerXAnchor),
            glyph.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
        registerForTraitChanges([UITraitUserInterfaceStyle.self, ThemeIdentityTrait.self]) {
            (view: SetupRingsView, _) in view.paint()
        }
        NotificationCenter.default.addObserver(
            self, selector: #selector(restart), name: UIApplication.didBecomeActiveNotification, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(restart), name: UIAccessibility.reduceMotionStatusDidChangeNotification,
            object: nil)
        paint()
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        for ring in rings {
            ring.frame = bounds
            ring.path = UIBezierPath(ovalIn: bounds.insetBy(dx: 1, dy: 1)).cgPath
        }
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        restart()
    }

    private func paint() {
        let color = Theme.Color.accent.resolvedColor(with: traitCollection).cgColor
        rings.forEach { $0.strokeColor = color }
    }

    @objc private func restart() {
        rings.forEach { $0.removeAllAnimations() }
        guard window != nil else { return }
        guard !UIAccessibility.isReduceMotionEnabled else {
            for (index, ring) in rings.enumerated() { ring.opacity = index == 0 ? 0.35 : 0 }
            return
        }
        for (index, ring) in rings.enumerated() {
            ring.opacity = 0
            ring.add(Self.wave(delay: Double(index) * Self.period / 2), forKey: "wave")
        }
    }

    private static func wave(delay: CFTimeInterval) -> CAAnimation {
        let grow = CABasicAnimation(keyPath: "transform.scale")
        grow.fromValue = 0.5
        grow.toValue = 1
        let fade = CAKeyframeAnimation(keyPath: "opacity")
        fade.values = [0, 0.7, 0]
        fade.keyTimes = [0, 0.3, 1]
        let wave = CAAnimationGroup()
        wave.animations = [grow, fade]
        wave.duration = period
        wave.timeOffset = delay
        wave.repeatCount = .infinity
        wave.timingFunction = CAMediaTimingFunction(name: .easeOut)
        wave.preferredFrameRateRange = MidgarFrameRate.drift.range()
        return wave
    }
}

/// The computer, arrived: its name large enough to know it by, springing in where the wait was.
@MainActor
final class SetupArrivalView: UIView {
    private let tile = UIView()
    private var hasLanded = false

    init(_ arrival: FirstRunPlan.Arrival) {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        tile.backgroundColor = Theme.Color.success.withAlphaComponent(0.14)
        tile.layer.cornerRadius = Theme.Radius.card
        tile.layer.cornerCurve = .continuous
        let glyph = UIImageView(
            image: UIImage(
                systemName: "desktopcomputer",
                withConfiguration: UIImage.SymbolConfiguration(pointSize: 26, weight: .medium)))
        glyph.tintColor = Theme.Color.success
        glyph.contentMode = .center
        glyph.setContentHuggingPriority(.required, for: .horizontal)
        glyph.setContentCompressionResistancePriority(.required, for: .horizontal)
        let name = SetupLink.label(arrival.name, role: .panelTitle, color: Theme.Color.label)
        let words = UIStackView(arrangedSubviews: [name, SetupLink.label(arrival.detail)])
        words.axis = .vertical
        words.spacing = 2
        let row = UIStackView(arrangedSubviews: [glyph, words])
        row.alignment = .center
        row.spacing = Theme.Spacing.m
        row.translatesAutoresizingMaskIntoConstraints = false
        tile.translatesAutoresizingMaskIntoConstraints = false
        addSubview(tile)
        tile.addSubview(row)
        NSLayoutConstraint.activate([
            tile.topAnchor.constraint(equalTo: topAnchor),
            tile.bottomAnchor.constraint(equalTo: bottomAnchor),
            tile.leadingAnchor.constraint(equalTo: leadingAnchor),
            tile.trailingAnchor.constraint(equalTo: trailingAnchor),
            row.topAnchor.constraint(equalTo: tile.topAnchor, constant: Theme.Spacing.l),
            row.bottomAnchor.constraint(equalTo: tile.bottomAnchor, constant: -Theme.Spacing.l),
            row.leadingAnchor.constraint(equalTo: tile.leadingAnchor, constant: Theme.Spacing.l),
            row.trailingAnchor.constraint(equalTo: tile.trailingAnchor, constant: -Theme.Spacing.l),
        ])
        isAccessibilityElement = true
        accessibilityLabel = "\(arrival.name). \(arrival.detail)"
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        guard window != nil, !hasLanded else { return }
        hasLanded = true
        UIAccessibility.post(notification: .layoutChanged, argument: self)
        guard !UIAccessibility.isReduceMotionEnabled else { return }
        tile.alpha = 0
        tile.transform = CGAffineTransform(scaleX: 0.86, y: 0.86)
        UIView.animate(
            withDuration: 0.55, delay: 0.05, usingSpringWithDamping: 0.68, initialSpringVelocity: 0.4,
            options: [.allowUserInteraction, .beginFromCurrentState]
        ) {
            self.tile.alpha = 1
            self.tile.transform = .identity
        }
    }
}

/// The ways in for somebody who will not wait, as small buttons under what they are waiting for. They share a line while
/// their words fit on one, and stack when a language or a text size makes them longer.
@MainActor
final class SetupShortcutsView: UIStackView {
    init(_ ways: [FirstRunPlan.Way], onPress: @escaping (FirstRunPlan.Way.Kind) -> Void) {
        super.init(frame: .zero)
        spacing = Theme.Spacing.s
        for way in ways {
            let button = UIButton(configuration: Self.configuration(way))
            button.accessibilityHint = way.detail
            button.addAction(
                UIAction { _ in
                    Theme.Haptics.tap()
                    onPress(way.kind)
                }, for: .touchUpInside)
            addArrangedSubview(button)
        }
        arrange()
    }

    @available(*, unavailable) required init(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        arrange()
        super.layoutSubviews()
    }

    private func arrange() {
        let asked = arrangedSubviews.reduce(0) { $0 + $1.intrinsicContentSize.width }
        let fits = bounds.width == 0 || asked + spacing * CGFloat(max(0, arrangedSubviews.count - 1)) <= bounds.width
        let wanted: NSLayoutConstraint.Axis = fits ? .horizontal : .vertical
        guard axis != wanted || distribution == .fill else { return }
        axis = wanted
        distribution = fits ? .fillProportionally : .fillEqually
    }

    private static func configuration(_ way: FirstRunPlan.Way) -> UIButton.Configuration {
        var config = UIButton.Configuration.gray()
        config.title = way.title
        config.cornerStyle = .capsule
        config.baseBackgroundColor = Theme.Color.groupedBackground
        config.baseForegroundColor = Theme.Color.label
        config.titleLineBreakMode = .byTruncatingTail
        config.contentInsets = NSDirectionalEdgeInsets(
            top: 11, leading: Theme.Spacing.m, bottom: 11, trailing: Theme.Spacing.m)
        config.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer {
            var out = $0
            out.font = Theme.Ramp.font(.panelDetail)
            return out
        }
        return config
    }
}

/// The offer to be told later, whose press opens the times, or the time that was chosen with the press that takes it
/// back.
@MainActor
enum SetupReminderButton {
    static func make(
        _ reminder: FirstRunPlan.Reminder, onChoose: @escaping (SetupReminder?) -> Void
    ) -> UIButton {
        let button = SetupLink.button(title: reminder.title, symbol: nil)
        button.configuration?.image = UIImage(
            systemName: reminder.cancelTitle == nil ? "bell" : "bell.fill",
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 12, weight: .semibold))
        button.configuration?.imagePadding = Theme.Spacing.xs + 2
        button.showsMenuAsPrimaryAction = true
        button.menu = menu(reminder, onChoose: onChoose)
        return button
    }

    private static func menu(
        _ reminder: FirstRunPlan.Reminder, onChoose: @escaping (SetupReminder?) -> Void
    ) -> UIMenu {
        if let cancelTitle = reminder.cancelTitle {
            return UIMenu(children: [
                UIAction(
                    title: cancelTitle, image: UIImage(systemName: "bell.slash"), attributes: .destructive
                ) { _ in onChoose(nil) }
            ])
        }
        return UIMenu(children: [
            UIDeferredMenuElement.uncached { done in
                done(
                    SetupReminder.offered(at: Date()).map { choice in
                        UIAction(title: choice.title) { _ in onChoose(choice) }
                    })
            }
        ])
    }
}
