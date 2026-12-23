import AppKit
import TailscodeCore

/// The badge beside a prompt box that says whose the letters are, drawn the same way in a chat and in
/// the quick ask: filled while they are commands, faint while they type, an outline while they are the
/// app's.
@MainActor
final class VimBadgeView: NSView {
    private static let padding: CGFloat = 6

    private let label = NSTextField(labelWithString: "")
    private lazy var leastWidth = widthAnchor.constraint(greaterThanOrEqualToConstant: 0)
    private var shown: VimBadge?

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerCurve = .continuous
        isHidden = true
        translatesAutoresizingMaskIntoConstraints = false
        label.alignment = .center
        label.translatesAutoresizingMaskIntoConstraints = false
        label.setContentCompressionResistancePriority(.required, for: .horizontal)
        addSubview(label)
        NSLayoutConstraint.activate([
            leastWidth,
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Self.padding),
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Self.padding),
            label.topAnchor.constraint(equalTo: topAnchor, constant: 2),
            label.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -2),
        ])
        setAccessibilityElement(true)
        setAccessibilityRole(.staticText)
        restyle()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        layer?.cornerRadius = bounds.height / 2
    }

    /// Nil takes it away, which is what the prompt box without vim looks like.
    func show(_ badge: VimBadge?) {
        guard badge != shown else { return }
        shown = badge
        isHidden = badge == nil
        guard let badge else { return }
        label.stringValue = badge.face
        toolTip = badge.help
        setAccessibilityLabel(badge.face)
        setAccessibilityHelp(badge.help)
        paint(badge.tone)
    }

    /// Asks for its font and its colours again. It is as wide as its widest mode, so what stands beside
    /// it stays put while a hand moves between them.
    func restyle() {
        let font = MacTheme.Ramp.font(.badge)
        label.font = font
        let widest = (VimMode.replace.label as NSString).size(withAttributes: [.font: font]).width
        leastWidth.constant = ceil(widest) + Self.padding * 2 + 2
        if let shown { paint(shown.tone) }
    }

    private func paint(_ tone: VimBadge.Tone) {
        let ground: NSColor
        let ink: NSColor
        switch tone {
        case .typing: (ground, ink) = (MacTheme.Color.accent.withAlphaComponent(0.25), MacTheme.Color.onGlass)
        case .commanding: (ground, ink) = (MacTheme.Color.accent, MacTheme.Color.onAccent)
        case .selecting: (ground, ink) = (MacTheme.Color.info, MacTheme.Color.onAccent)
        case .app: (ground, ink) = (.clear, MacTheme.Color.onGlassSecondary)
        }
        label.textColor = ink
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = ground.cgColor
            layer?.borderColor = MacTheme.Color.separator.cgColor
        }
        layer?.borderWidth = tone == .app ? 1 : 0
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        if let shown { paint(shown.tone) }
    }
}
