import TailscodeCore
import UIKit

/// The keys a shell needs that a phone's keyboard does not have, in a row over it: Escape, Tab,
/// Control and Alt held for the next key, Control-C in one press, paste and the punctuation a path
/// and a pipe are made of in one pane of glass that scrolls, and the arrows (which repeat while
/// held) with the way out of typing in another that never does, so both are always under the thumb.
/// Each press clicks like a key of the keyboard under it.
final class TerminalKeyBar: UIInputView, UIInputViewAudioFeedback {
    enum Key: Equatable {
        case press(TerminalKey)
        case text(String)
        case interrupt
        case hold(TerminalKeyHold.Key)
        case paste
        case dismiss
    }

    var onKey: ((Key) -> Void)?
    /// What is held for the next key typed.
    private(set) var held = TerminalKeyHold()

    private var holders: [TerminalKeyHold.Key: TerminalKeyButton] = [:]
    private var repeating: Timer?
    private lazy var tall = heightAnchor.constraint(equalToConstant: Self.height + 2 * Self.margin)

    private static let height: CGFloat = 44
    private static let margin: CGFloat = 6
    private static let repeats: [TerminalKey] = [.arrowLeft, .arrowRight, .arrowUp, .arrowDown]

    var enableInputClicksWhenVisible: Bool { true }

    init() {
        super.init(frame: CGRect(x: 0, y: 0, width: 0, height: Self.height + 2 * Self.margin), inputViewStyle: .keyboard)
        allowsSelfSizing = true
        translatesAutoresizingMaskIntoConstraints = false
        let keys = keyPane()
        let hand = pane(holding: row(Self.hand.map { button($0, narrowest: 35) }))
        for pane in [keys, hand] { addSubview(pane) }
        NSLayoutConstraint.activate([
            tall,
            keys.topAnchor.constraint(equalTo: topAnchor, constant: Self.margin),
            keys.heightAnchor.constraint(equalToConstant: Self.height),
            keys.leadingAnchor.constraint(equalTo: safeAreaLayoutGuide.leadingAnchor, constant: Theme.Spacing.s),
            hand.topAnchor.constraint(equalTo: keys.topAnchor),
            hand.heightAnchor.constraint(equalTo: keys.heightAnchor),
            hand.leadingAnchor.constraint(greaterThanOrEqualTo: keys.trailingAnchor, constant: Theme.Spacing.s),
            hand.trailingAnchor.constraint(equalTo: safeAreaLayoutGuide.trailingAnchor, constant: -Theme.Spacing.s),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// With a keyboard of its own on the desk the row stands at the foot of the screen, over the home bar.
    override func safeAreaInsetsDidChange() {
        super.safeAreaInsetsDidChange()
        tall.constant = Self.height + 2 * Self.margin + max(0, safeAreaInsets.bottom - 2 * Self.margin)
    }

    /// A key was typed, which takes what was held for it with it.
    func spend() -> TerminalModifiers {
        defer { paintHolders() }
        return held.spend()
    }

    func toggle(_ key: TerminalKeyHold.Key) {
        held.press(key, at: ProcessInfo.processInfo.systemUptime)
        paintHolders()
    }

    private struct Face {
        var title: String?
        var symbol: String?
        let key: Key
        let spoken: String
    }

    private static let typed: [Face] = [
        Face(title: "esc", key: .press(.escape), spoken: String(localized: "Escape")),
        Face(title: "tab", key: .press(.tab), spoken: String(localized: "Tab")),
        Face(title: "ctrl", key: .hold(.control), spoken: String(localized: "Control")),
        Face(title: "alt", key: .hold(.alt), spoken: String(localized: "Alt")),
        Face(title: "^C", key: .interrupt, spoken: String(localized: "Control-C")),
        Face(symbol: "doc.on.clipboard", key: .paste, spoken: String(localized: "Paste")),
    ] + ["/", "-", "|", "~", "*", "&", "$"].map { Face(title: $0, key: .text($0), spoken: $0) }

    private static let hand: [Face] = [
        Face(symbol: "arrow.left", key: .press(.arrowLeft), spoken: String(localized: "Left")),
        Face(symbol: "arrow.down", key: .press(.arrowDown), spoken: String(localized: "Down")),
        Face(symbol: "arrow.up", key: .press(.arrowUp), spoken: String(localized: "Up")),
        Face(symbol: "arrow.right", key: .press(.arrowRight), spoken: String(localized: "Right")),
        Face(
            symbol: "keyboard.chevron.compact.down", key: .dismiss, spoken: String(localized: "Hide keyboard")),
    ]

    /// The pane that scrolls, as wide as its keys where there is room for them all.
    private func keyPane() -> UIView {
        let scroll = UIScrollView()
        scroll.showsHorizontalScrollIndicator = false
        scroll.contentInsetAdjustmentBehavior = .never
        scroll.translatesAutoresizingMaskIntoConstraints = false
        let keys = row(Self.typed.map { button($0, narrowest: 40) })
        scroll.addSubview(keys)
        let whole = scroll.widthAnchor.constraint(equalTo: keys.widthAnchor)
        whole.priority = .defaultHigh
        NSLayoutConstraint.activate([
            keys.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor),
            keys.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor),
            keys.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor),
            keys.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor),
            keys.heightAnchor.constraint(equalTo: scroll.frameLayoutGuide.heightAnchor),
            whole,
        ])
        return pane(holding: scroll)
    }

    private func pane(holding content: UIView) -> UIView {
        let glass = Theme.Glass.view()
        glass.translatesAutoresizingMaskIntoConstraints = false
        glass.layer.cornerRadius = Self.height / 2
        glass.layer.cornerCurve = .continuous
        glass.clipsToBounds = true
        glass.contentView.addSubview(content)
        NSLayoutConstraint.activate([
            content.leadingAnchor.constraint(equalTo: glass.contentView.leadingAnchor),
            content.trailingAnchor.constraint(equalTo: glass.contentView.trailingAnchor),
            content.topAnchor.constraint(equalTo: glass.contentView.topAnchor),
            content.bottomAnchor.constraint(equalTo: glass.contentView.bottomAnchor),
        ])
        return glass
    }

    private func row(_ keys: [UIView]) -> UIStackView {
        let row = UIStackView(arrangedSubviews: keys)
        row.translatesAutoresizingMaskIntoConstraints = false
        row.isLayoutMarginsRelativeArrangement = true
        row.insetsLayoutMarginsFromSafeArea = false
        row.directionalLayoutMargins = NSDirectionalEdgeInsets(
            top: 0, leading: Theme.Spacing.xs, bottom: 0, trailing: Theme.Spacing.xs)
        return row
    }

    private func button(_ face: Face, narrowest: CGFloat) -> UIView {
        let button = TerminalKeyButton(title: face.title, symbol: face.symbol, narrowest: narrowest)
        button.accessibilityLabel = face.spoken
        if case .hold(let key) = face.key {
            holders[key] = button
            button.accessibilityValue = String(localized: "Off")
        }
        guard case .press(let pressed) = face.key, Self.repeats.contains(pressed) else {
            button.addAction(UIAction { [weak self] _ in self?.send(face.key) }, for: .touchUpInside)
            return button
        }
        button.addAction(UIAction { [weak self] _ in self?.startRepeating(face.key) }, for: .touchDown)
        for ending in [UIControl.Event.touchUpInside, .touchUpOutside, .touchCancel, .touchDragExit] {
            button.addAction(UIAction { [weak self] _ in self?.stopRepeating() }, for: ending)
        }
        return button
    }

    private func paintHolders() {
        for (key, button) in holders {
            button.hold = held.hold(of: key)
            button.accessibilityValue = button.hold == .off ? String(localized: "Off") : String(localized: "On")
        }
    }

    private func send(_ key: Key) {
        UIDevice.current.playInputClick()
        onKey?(key)
    }

    /// An arrow held is an arrow pressed again and again, after the pause a keyboard leaves.
    private func startRepeating(_ key: Key) {
        stopRepeating()
        send(key)
        let delay = Timer(timeInterval: 0.42, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                let repeatTimer = Timer(timeInterval: 0.07, repeats: true) { [weak self] _ in
                    MainActor.assumeIsolated { self?.onKey?(key) }
                }
                RunLoop.main.add(repeatTimer, forMode: .common)
                self.repeating = repeatTimer
            }
        }
        RunLoop.main.add(delay, forMode: .common)
        repeating = delay
    }

    private func stopRepeating() {
        repeating?.invalidate()
        repeating = nil
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil { stopRepeating() }
    }
}

/// One key of the row: bare on the glass it stands on, lit while a finger is on it, and filled with the
/// accent while it is held for the next key, with a line under its name while it stays held.
private final class TerminalKeyButton: UIButton {
    var hold = TerminalKeyHold.Hold.off {
        didSet { if hold != oldValue { setNeedsUpdateConfiguration() } }
    }

    private static let font = UIFont.monospacedSystemFont(ofSize: 15, weight: .medium)

    init(title: String?, symbol: String?, narrowest: CGFloat) {
        super.init(frame: .zero)
        var configuration = UIButton.Configuration.plain()
        configuration.title = title
        configuration.image = symbol.flatMap { UIImage(systemName: $0) }
        configuration.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(pointSize: 15, weight: .medium)
        configuration.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0)
        configuration.background.cornerRadius = 15
        configuration.background.backgroundInsets = NSDirectionalEdgeInsets(top: 6, leading: 1, bottom: 6, trailing: 1)
        self.configuration = configuration
        configurationUpdateHandler = { button in (button as? TerminalKeyButton)?.paint() }
        let words = (title ?? "").size(withAttributes: [.font: Self.font]).width
        widthAnchor.constraint(equalToConstant: max(narrowest, words.rounded(.up) + 10)).isActive = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    private func paint() {
        let isHeld = hold != .off, stays = hold == .locked
        configuration?.baseForegroundColor = isHeld ? Theme.Color.onAccent : Theme.Color.label
        configuration?.background.backgroundColor =
            isHeld ? Theme.Color.accent : isHighlighted ? Theme.Color.label.withAlphaComponent(0.14) : .clear
        configuration?.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
            var outgoing = incoming
            outgoing.font = Self.font
            outgoing.underlineStyle = stays ? .single : nil
            return outgoing
        }
    }
}
