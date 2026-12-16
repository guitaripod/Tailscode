import TailscodeCore
import UIKit

/// The hero's ring: the tightest window's fullness drawn round the clock from the top, painted
/// with ``UsageSpectrum`` along the arc so the ring has walked as far round the hue wheel as the
/// window has been spent, with the head's colour glowing under it the way a pace bar's head does.
final class RingGaugeView: UIView {
    private let trackLayer = CAShapeLayer()
    private let haloLayer = CAShapeLayer()
    private let progressLayer = CAShapeLayer()
    private let walkLayer = CAGradientLayer()
    private let percentLabel = UILabel()
    private let lineWidth: CGFloat = 10
    private var fraction: Double = 0

    var calm = false {
        didSet {
            guard oldValue != calm else { return }
            refreshColors()
        }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        setup()
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    private func setup() {
        trackLayer.fillColor = UIColor.clear.cgColor
        trackLayer.lineWidth = lineWidth
        layer.addSublayer(trackLayer)

        for stroke in [haloLayer, progressLayer] {
            stroke.fillColor = UIColor.clear.cgColor
            stroke.lineWidth = lineWidth
            stroke.lineCap = .round
            stroke.strokeEnd = 0
        }
        progressLayer.strokeColor = UIColor.black.cgColor
        haloLayer.shadowOffset = .zero
        haloLayer.shadowRadius = 7
        layer.addSublayer(haloLayer)

        walkLayer.type = .conic
        walkLayer.mask = progressLayer
        layer.addSublayer(walkLayer)

        percentLabel.font = Theme.Ramp.font(.metricLarge)
        percentLabel.textColor = Theme.Color.label
        percentLabel.textAlignment = .center
        percentLabel.adjustsFontSizeToFitWidth = true
        percentLabel.minimumScaleFactor = 0.3
        percentLabel.numberOfLines = 1
        percentLabel.text = "—"
        percentLabel.translatesAutoresizingMaskIntoConstraints = false
        addSubview(percentLabel)
        NSLayoutConstraint.activate([
            percentLabel.centerXAnchor.constraint(equalTo: centerXAnchor),
            percentLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
            percentLabel.widthAnchor.constraint(lessThanOrEqualTo: widthAnchor, multiplier: 0.72),
        ])

        refreshColors()
        registerForTraitChanges([UITraitUserInterfaceStyle.self, ThemeIdentityTrait.self]) {
            (view: RingGaugeView, _: UITraitCollection) in
            view.refreshColors()
        }
        NotificationCenter.default.addObserver(
            self, selector: #selector(meterThemeChanged), name: QuotaBoardStore.didChange, object: nil)
    }

    @objc private func meterThemeChanged() {
        refreshColors()
    }

    override var intrinsicContentSize: CGSize { CGSize(width: 104, height: 104) }

    override func layoutSubviews() {
        super.layoutSubviews()
        let radius = max((min(bounds.width, bounds.height) - lineWidth) / 2, 0)
        let center = CGPoint(x: bounds.midX, y: bounds.midY)
        let path = UIBezierPath(
            arcCenter: center,
            radius: radius,
            startAngle: -.pi / 2,
            endAngle: -.pi / 2 + 2 * .pi,
            clockwise: true)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        trackLayer.path = path.cgPath
        haloLayer.path = path.cgPath
        progressLayer.frame = bounds
        progressLayer.path = path.cgPath
        walkLayer.frame = bounds
        walkLayer.startPoint = CGPoint(x: 0.5, y: 0.5)
        walkLayer.endPoint = Self.walkStart(radius: radius, lineWidth: lineWidth)
        CATransaction.commit()
    }

    /// Where the conic walk begins: just behind twelve o'clock by the width of the round cap, so
    /// the cap that pokes back past the top wears the walk's first colour rather than its last.
    private static func walkStart(radius: CGFloat, lineWidth: CGFloat) -> CGPoint {
        guard radius > 0 else { return CGPoint(x: 0.5, y: 0) }
        let back = Double(lineWidth / 2 / radius)
        return CGPoint(x: 0.5 - 0.5 * sin(back), y: 0.5 - 0.5 * cos(back))
    }

    func configure(fraction: Double, percentText: String) {
        percentLabel.text = percentText
        self.fraction = min(max(fraction, 0), 1)
        refreshColors()
        let target = CGFloat(self.fraction)
        for stroke in [progressLayer, haloLayer] {
            let from = stroke.presentation()?.strokeEnd ?? stroke.strokeEnd
            stroke.strokeEnd = target
            let animation = CABasicAnimation(keyPath: "strokeEnd")
            animation.fromValue = from
            animation.toValue = target
            animation.duration = 0.4
            animation.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            stroke.add(animation, forKey: "strokeEnd")
        }
    }

    private func refreshColors() {
        let canvas = Theme.Color.groupedSurface.resolvedColor(with: traitCollection).hexString
        let spectrum = UsageSpectrum(
            canvas: canvas, calm: calm, theme: QuotaBoardStore.current.meterTheme)
        let style = UsageBarStyle(fill: fraction, tone: .quiet)
        let head = UIColor(spectrum.color(at: fraction))
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        trackLayer.strokeColor = head.withAlphaComponent(style.trackTint + 0.06).cgColor
        let stops =
            fraction >= QuotaSurface.exhaustedFloor ? spectrum.loop() : spectrum.stops
        walkLayer.colors = stops.map { UIColor($0.rgb).cgColor }
        walkLayer.locations = stops.map { NSNumber(value: $0.position) }
        haloLayer.strokeColor = head.cgColor
        haloLayer.shadowColor = head.cgColor
        haloLayer.shadowOpacity = Float(
            style.glow(isDark: spectrum.isDark) * 0.8 * spectrum.haloScale)
        CATransaction.commit()
    }
}
