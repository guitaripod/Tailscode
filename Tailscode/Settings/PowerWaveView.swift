import MidgarCore
import TailscodeCore
import UIKit

/// The sound of a level drawn as it is heard: a bar for each slice of the clip, dim until the
/// playhead lights it in the level's own colour, with a mark where the blow lands. The playhead is
/// the compositor's, one animation from where the clip is to its end, so nothing ticks while it
/// sweeps.
@MainActor
final class PowerWaveView: UIView {
    private let dim = CAShapeLayer()
    private let lit = CAShapeLayer()
    private let reveal = CALayer()
    private let blow = CALayer()
    private var clip: PowerClip?
    private var color = UIColor.label

    override init(frame: CGRect) {
        super.init(frame: frame)
        isAccessibilityElement = false
        dim.fillColor = Theme.Color.tertiaryLabel.cgColor
        layer.addSublayer(dim)
        lit.mask = reveal
        reveal.backgroundColor = UIColor.black.cgColor
        reveal.anchorPoint = CGPoint(x: 0, y: 0.5)
        layer.addSublayer(lit)
        blow.cornerRadius = 1
        layer.addSublayer(blow)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var intrinsicContentSize: CGSize { CGSize(width: UIView.noIntrinsicMetric, height: 44) }

    /// Draws `clip` in `color`, the playhead home.
    func show(_ clip: PowerClip?, color: UIColor) {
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
        let start = CGFloat(at / clip.duration) * bounds.width
        let sweep = CABasicAnimation(keyPath: "bounds.size.width")
        sweep.preferredFrameRateRange = MidgarFrameRate.motion.range()
        sweep.fromValue = start
        sweep.toValue = bounds.width
        sweep.duration = clip.duration - at
        sweep.timingFunction = CAMediaTimingFunction(name: .linear)
        setLit(bounds.width)
        reveal.add(sweep, forKey: "sweep")
    }

    /// Puts the playhead home, the bars dim again.
    func rest() {
        reveal.removeAllAnimations()
        setLit(0)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        redraw()
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        dim.fillColor = Theme.Color.tertiaryLabel.resolvedColor(with: traitCollection).cgColor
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
        lit.fillColor = color.resolvedColor(with: traitCollection).cgColor
        guard let clip, bounds.width > 0 else {
            dim.path = nil
            lit.path = nil
            blow.isHidden = true
            return
        }
        let bar: CGFloat = 3, gap: CGFloat = 2
        let count = max(1, Int((bounds.width + gap) / (bar + gap)))
        let peaks = clip.peaks(count)
        let path = UIBezierPath()
        let middle = bounds.midY
        for (index, peak) in peaks.enumerated() {
            let height = max(bar, CGFloat(pow(peak, 0.7)) * bounds.height)
            let x = CGFloat(index) * (bar + gap)
            path.append(
                UIBezierPath(
                    roundedRect: CGRect(x: x, y: middle - height / 2, width: bar, height: height), cornerRadius: bar / 2))
        }
        dim.path = path.cgPath
        lit.path = path.cgPath
        blow.isHidden = false
        blow.backgroundColor = color.resolvedColor(with: traitCollection).withAlphaComponent(0.55).cgColor
        let x = CGFloat(clip.impact / clip.duration) * bounds.width
        blow.frame = CGRect(x: x - 1, y: -4, width: 2, height: bounds.height + 8)
    }
}
