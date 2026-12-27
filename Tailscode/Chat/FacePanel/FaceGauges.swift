import MidgarCore
import TailscodeCore
import UIKit

/// The panel's instruments, side by side on one inset: what the chat has filled, what it has left uncommitted, and
/// what its plan has spent. Each opens what it measures.
@MainActor
final class FaceGauges: UIView {
    var onOpen: ((FacePanelReading.Gauge.Kind) -> Void)?
    static let corner: CGFloat = 20
    private var keys: [FacePanelReading.Gauge.Kind: FaceGaugeKey] = [:]
    private let row = UIStackView()

    init() {
        super.init(frame: .zero)
        backgroundColor = UIColor.label.withAlphaComponent(0.07)
        layer.cornerRadius = Self.corner
        layer.cornerCurve = .continuous
        row.distribution = .fillEqually
        row.translatesAutoresizingMaskIntoConstraints = false
        addSubview(row)
        NSLayoutConstraint.activate([
            row.topAnchor.constraint(equalTo: topAnchor), row.bottomAnchor.constraint(equalTo: bottomAnchor),
            row.leadingAnchor.constraint(equalTo: leadingAnchor), row.trailingAnchor.constraint(equalTo: trailingAnchor),
        ])
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    func show(_ gauges: [FacePanelReading.Gauge]) {
        isHidden = gauges.isEmpty
        if row.arrangedSubviews.compactMap({ ($0 as? FaceGaugeKey)?.kind }) != gauges.map(\.kind) {
            row.arrangedSubviews.forEach { $0.removeFromSuperview() }
            for gauge in gauges { row.addArrangedSubview(key(gauge.kind)) }
        }
        for gauge in gauges { keys[gauge.kind]?.show(gauge) }
    }

    private func key(_ kind: FacePanelReading.Gauge.Kind) -> FaceGaugeKey {
        if let made = keys[kind] { return made }
        let key = FaceGaugeKey(kind: kind)
        key.addAction(UIAction { [weak self] _ in self?.onOpen?(kind) }, for: .touchUpInside)
        keys[kind] = key
        return key
    }

    /// Every ring fills from nothing to what it reads.
    func rise() { keys.values.forEach { $0.ring.rise() } }
}

/// One instrument: a ring, the figure it stands for and what that is.
@MainActor
final class FaceGaugeKey: FaceKey {
    let kind: FacePanelReading.Gauge.Kind
    let ring = FaceRing()
    private let value = FaceKey.label(.subheadline, size: 15, weight: .bold, ink: Theme.Color.onGlass)
    private let name = FaceKey.label(.caption2, size: 11, weight: .medium, ink: FaceGlass.quiet)

    init(kind: FacePanelReading.Gauge.Kind) {
        self.kind = kind
        super.init(corner: FaceGauges.corner)
        value.adjustsFontSizeToFitWidth = true
        value.minimumScaleFactor = 0.6
        name.lineBreakMode = .byTruncatingMiddle
        let words = UIStackView(arrangedSubviews: [value, name])
        words.axis = .vertical
        let row = UIStackView(arrangedSubviews: [ring, words])
        row.spacing = 8
        row.alignment = .center
        wear(row, inset: UIEdgeInsets(top: 0, left: 11, bottom: 0, right: 6))
        NSLayoutConstraint.activate([
            ring.widthAnchor.constraint(equalToConstant: FaceRing.side), ring.heightAnchor.constraint(equalToConstant: FaceRing.side),
            heightAnchor.constraint(greaterThanOrEqualToConstant: 54),
            heightAnchor.constraint(greaterThanOrEqualTo: words.heightAnchor, constant: 18),
        ])
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    func show(_ gauge: FacePanelReading.Gauge) {
        value.attributedText = Self.figure(gauge)
        name.text = gauge.name
        ring.show(gauge.arcs)
        accessibilityLabel = gauge.name
        accessibilityValue = gauge.spoken
    }

    /// The figure in its parts' own colours where it has some: lines written in green, lines taken out in red.
    private static func figure(_ gauge: FacePanelReading.Gauge) -> NSAttributedString {
        let text = NSMutableAttributedString()
        for part in gauge.figure {
            if text.length > 0 { text.append(NSAttributedString(string: " ")) }
            text.append(NSAttributedString(string: part.text, attributes: [.foregroundColor: part.tone.map(\.color) ?? Theme.Color.onGlass]))
        }
        return text
    }
}

/// A ring of shares, each arc after the last.
@MainActor
final class FaceRing: UIView {
    static let side: CGFloat = 28
    private static let stroke: CGFloat = 4
    private let track = CAShapeLayer()
    private var arcs: [CAShapeLayer] = []
    private var shown: [FacePanelReading.Gauge.Arc] = []

    init() {
        super.init(frame: CGRect(x: 0, y: 0, width: Self.side, height: Self.side))
        isUserInteractionEnabled = false
        dress(track)
        registerForTraitChanges([UITraitUserInterfaceStyle.self, ThemeIdentityTrait.self]) { (ring: FaceRing, _) in ring.paint() }
        paint()
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    private func dress(_ arc: CAShapeLayer) {
        let radius = (Self.side - Self.stroke) / 2
        arc.path = UIBezierPath(
            arcCenter: CGPoint(x: Self.side / 2, y: Self.side / 2), radius: radius, startAngle: -.pi / 2, endAngle: 1.5 * .pi,
            clockwise: true
        ).cgPath
        arc.fillColor = nil
        arc.lineWidth = Self.stroke
        layer.addSublayer(arc)
    }

    func show(_ next: [FacePanelReading.Gauge.Arc]) {
        guard next != shown else { return }
        shown = next
        while arcs.count > next.count { arcs.removeLast().removeFromSuperlayer() }
        while arcs.count < next.count {
            let arc = CAShapeLayer()
            dress(arc)
            arcs.append(arc)
        }
        var from: CGFloat = 0
        for (arc, reading) in zip(arcs, next) {
            arc.strokeStart = from
            from = min(1, from + CGFloat(max(0, reading.share)))
            arc.strokeEnd = from
            arc.lineCap = next.count == 1 && reading.share > 0 ? .round : .butt
        }
        paint()
    }

    private func paint() {
        track.strokeColor = UIColor.label.withAlphaComponent(0.13).resolvedColor(with: traitCollection).cgColor
        for (arc, reading) in zip(arcs, shown) { arc.strokeColor = reading.tone.color.resolvedColor(with: traitCollection).cgColor }
    }

    func rise() {
        guard !UIAccessibility.isReduceMotionEnabled else { return }
        for arc in arcs {
            for (key, value) in [("strokeStart", arc.strokeStart), ("strokeEnd", arc.strokeEnd)] {
                let fill = CABasicAnimation(keyPath: key)
                fill.fromValue = 0
                fill.toValue = value
                fill.beginTime = arc.convertTime(CACurrentMediaTime(), from: nil) + 0.02
                fill.duration = 0.34
                fill.fillMode = .backwards
                fill.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.8, 0.2, 1)
                fill.preferredFrameRateRange = MidgarFrameRate.motion.range()
                arc.add(fill, forKey: key)
            }
        }
    }
}
