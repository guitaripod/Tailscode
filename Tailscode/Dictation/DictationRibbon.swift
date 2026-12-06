import TailscodeCore
import UIKit

/// The voice drawn across the box while a take's words wait for its end: bars flowing from the
/// trailing end toward the leading one, where they fade out. Bars the engine has caught dry into
/// the box's ink; the head still being heard stays lit in the accent and glows, so the take reads
/// as heard and understood without a word on screen.
@MainActor
final class DictationRibbon: UIView {
    static let barWidth: CGFloat = 3
    static let gap: CGFloat = 3
    static let maxBarHeight: CGFloat = 30

    private let caught = CAShapeLayer()
    private let lit = CAShapeLayer()
    private let fade = CAGradientLayer()
    private let ink = UIView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        isAccessibilityElement = false
        translatesAutoresizingMaskIntoConstraints = false
        alpha = 0
        isHidden = true
        ink.layer.addSublayer(caught)
        ink.layer.addSublayer(lit)
        ink.layer.mask = fade
        addSubview(ink)
        lit.shadowOffset = .zero
        lit.shadowRadius = 5
        lit.shadowOpacity = 0.7
        fade.startPoint = CGPoint(x: 0, y: 0.5)
        fade.endPoint = CGPoint(x: 1, y: 0.5)
        fade.colors = [UIColor.clear.cgColor, UIColor.black.cgColor, UIColor.black.cgColor]
        fade.locations = [0, 0.18, 1]
        paintInks(danger: false)
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (ribbon: Self, _: UITraitCollection) in
            ribbon.paintInks(danger: ribbon.danger)
        }
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    static var pitch: CGFloat { barWidth + gap }

    /// How many bars the ribbon holds at its width.
    var barCount: Int { DictationWave.count(width: Double(bounds.width), pitch: Double(Self.pitch)) }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        ink.frame = bounds
        caught.frame = bounds
        lit.frame = bounds
        fade.frame = bounds
        CATransaction.commit()
    }

    private var danger = false

    /// Draws one frame: `bars` oldest first, slid `glide` of a pitch toward the leading end.
    func draw(_ bars: [DictationWave.Bar], glide: Double, danger: Bool) {
        if danger != self.danger { paintInks(danger: danger) }
        let width = bounds.width
        let tallest = min(bounds.height, Self.maxBarHeight)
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

    /// Fades the ribbon in or out; the box's words do the opposite.
    func setShown(_ shown: Bool, animated: Bool) {
        if shown { isHidden = false }
        let changes = { self.alpha = shown ? 1 : 0 }
        guard animated else {
            changes()
            isHidden = !shown
            return
        }
        UIView.animate(
            withDuration: shown ? 0.2 : 0.26, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction, .curveEaseOut],
            animations: changes
        ) { [weak self] done in
            guard let self, done, !shown, self.alpha == 0 else { return }
            self.isHidden = true
        }
    }

    private func paintInks(danger: Bool) {
        self.danger = danger
        let lit = danger ? Theme.Color.danger : Theme.Color.accent
        caught.fillColor = Theme.Color.label.withAlphaComponent(0.78).resolvedColor(with: traitCollection).cgColor
        self.lit.fillColor = lit.resolvedColor(with: traitCollection).cgColor
        self.lit.shadowColor = lit.resolvedColor(with: traitCollection).cgColor
    }
}
