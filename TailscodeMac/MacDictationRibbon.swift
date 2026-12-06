import AppKit
import TailscodeCore

/// The voice drawn across the field while a take's words wait for its end: bars flowing from the
/// trailing end toward the leading one, where they fade out. Bars the engine has caught dry into
/// the text's ink; the head still being heard stays lit in the accent and glows.
@MainActor
final class MacDictationRibbon: NSView {
    static let barWidth: CGFloat = 3
    static let gap: CGFloat = 3
    static let maxBarHeight: CGFloat = 26

    private let ink = CALayer()
    private let caught = CAShapeLayer()
    private let lit = CAShapeLayer()
    private let fade = CAGradientLayer()
    private var danger = false

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        translatesAutoresizingMaskIntoConstraints = false
        wantsLayer = true
        layer?.masksToBounds = false
        ink.addSublayer(caught)
        ink.addSublayer(lit)
        ink.mask = fade
        layer?.addSublayer(ink)
        lit.shadowOffset = .zero
        lit.shadowRadius = 4
        lit.shadowOpacity = 0.7
        fade.startPoint = CGPoint(x: 0, y: 0.5)
        fade.endPoint = CGPoint(x: 1, y: 0.5)
        fade.colors = [NSColor.clear.cgColor, NSColor.black.cgColor, NSColor.black.cgColor]
        fade.locations = [0, 0.16, 1]
        alphaValue = 0
        isHidden = true
        setAccessibilityElement(false)
        paintInks()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    static var pitch: CGFloat { barWidth + gap }

    var barCount: Int { DictationWave.count(width: Double(bounds.width), pitch: Double(Self.pitch)) }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for sublayer in [ink, caught, lit, fade] { sublayer.frame = bounds }
        CATransaction.commit()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        paintInks()
    }

    /// Draws one frame: `bars` oldest first, slid `glide` of a pitch toward the leading end.
    func draw(_ bars: [DictationWave.Bar], glide: Double, danger: Bool) {
        if danger != self.danger {
            self.danger = danger
            paintInks()
        }
        let width = bounds.width
        let tallest = min(bounds.height - 4, Self.maxBarHeight)
        guard width > 0, tallest > 0, !bars.isEmpty else { return }
        let caughtPath = CGMutablePath()
        let litPath = CGMutablePath()
        let pitch = Self.pitch
        let offset = CGFloat(glide) * pitch
        let midY = bounds.midY
        for (index, bar) in bars.enumerated() {
            let fromEnd = CGFloat(bars.count - 1 - index)
            let x = width - Self.barWidth - fromEnd * pitch - offset
            guard x + Self.barWidth > 0 else { continue }
            let height = max(Self.barWidth, CGFloat(bar.height) * tallest)
            let rect = CGRect(x: x, y: midY - height / 2, width: Self.barWidth, height: height)
            let path = bar.caught && !danger ? caughtPath : litPath
            path.addRoundedRect(in: rect, cornerWidth: Self.barWidth / 2, cornerHeight: Self.barWidth / 2)
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        caught.path = caughtPath
        lit.path = litPath
        CATransaction.commit()
    }

    private func paintInks() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            let lit = self.danger ? MacTheme.Color.danger : MacTheme.Color.accent
            self.caught.fillColor = NSColor.textColor.withAlphaComponent(0.78).cgColor
            self.lit.fillColor = lit.cgColor
            self.lit.shadowColor = lit.cgColor
        }
    }
}
