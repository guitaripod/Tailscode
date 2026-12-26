import AppKit
import MidgarCore
import TailscodeCore

/// The sound of a level drawn as it is heard, as on the phone: a bar for each slice of the clip,
/// dim until the playhead lights it in the level's own colour, with a mark where the blow lands. The playhead is the render server's, one animation from where the clip is to its end.
@MainActor
final class PowerWaveView: NSView {
    private let dim = CAShapeLayer()
    private let lit = CAShapeLayer()
    private let reveal = CALayer()
    private let blow = CALayer()
    private var clip: PowerClip?
    private var color = NSColor.labelColor

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.addSublayer(dim)
        lit.mask = reveal
        reveal.backgroundColor = NSColor.black.cgColor
        reveal.anchorPoint = CGPoint(x: 0, y: 0.5)
        layer?.addSublayer(lit)
        blow.cornerRadius = 1
        layer?.addSublayer(blow)
        setAccessibilityElement(false)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: 40) }

    func show(_ clip: PowerClip?, color: NSColor) {
        self.clip = clip
        self.color = color
        reveal.removeAllAnimations()
        redraw()
        setLit(0)
    }

    /// Sweeps the playhead from `at` seconds to the clip's end at the speed it is heard.
    func sweep(from at: Double) {
        guard let clip, clip.duration > at else { return }
        reveal.removeAllAnimations()
        let sweep = CABasicAnimation(keyPath: "bounds.size.width")
        sweep.preferredFrameRateRange = MidgarFrameRate.motion.range()
        sweep.fromValue = CGFloat(at / clip.duration) * bounds.width
        sweep.toValue = bounds.width
        sweep.duration = clip.duration - at
        sweep.timingFunction = CAMediaTimingFunction(name: .linear)
        setLit(bounds.width)
        reveal.add(sweep, forKey: "sweep")
    }

    func rest() {
        reveal.removeAllAnimations()
        setLit(0)
    }

    override func layout() {
        super.layout()
        redraw()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        redraw()
    }

    private func setLit(_ width: CGFloat) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        reveal.bounds = CGRect(x: 0, y: 0, width: width, height: bounds.height)
        reveal.position = CGPoint(x: 0, y: bounds.midY)
        CATransaction.commit()
    }

    private func redraw() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        dim.frame = bounds
        lit.frame = bounds
        var resolved = color.cgColor, quiet = NSColor.tertiaryLabelColor.cgColor
        effectiveAppearance.performAsCurrentDrawingAppearance {
            resolved = self.color.cgColor
            quiet = NSColor.tertiaryLabelColor.cgColor
        }
        dim.fillColor = quiet
        lit.fillColor = resolved
        guard let clip, bounds.width > 0 else {
            dim.path = nil
            lit.path = nil
            blow.isHidden = true
            return
        }
        let bar: CGFloat = 3, gap: CGFloat = 2
        let count = max(1, Int((bounds.width + gap) / (bar + gap)))
        let path = CGMutablePath()
        for (index, peak) in clip.peaks(count).enumerated() {
            let height = max(bar, CGFloat(pow(peak, 0.7)) * bounds.height)
            path.addRoundedRect(
                in: CGRect(x: CGFloat(index) * (bar + gap), y: bounds.midY - height / 2, width: bar, height: height),
                cornerWidth: bar / 2, cornerHeight: bar / 2)
        }
        dim.path = path
        lit.path = path
        blow.isHidden = false
        blow.backgroundColor = resolved.copy(alpha: 0.55)
        let x = CGFloat(clip.impact / clip.duration) * bounds.width
        blow.frame = CGRect(x: x - 1, y: -4, width: 2, height: bounds.height + 8)
    }
}
