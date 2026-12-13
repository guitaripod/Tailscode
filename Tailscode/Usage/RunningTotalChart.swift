import UIKit

final class RunningTotalChart: UIView {
    private let area = CAShapeLayer()
    private let line = CAShapeLayer()
    private var shares: [Double] = []

    init() {
        super.init(frame: .zero)
        layer.addSublayer(area)
        layer.addSublayer(line)
        line.fillColor = nil
        line.lineWidth = 2
        line.lineJoin = .round
        line.lineCap = .round
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func setShares(_ shares: [Double]) {
        self.shares = shares
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        area.frame = bounds
        line.frame = bounds
        area.fillColor = Theme.Color.info.resolvedColor(with: traitCollection)
            .withAlphaComponent(0.18).cgColor
        line.strokeColor = Theme.Color.info.resolvedColor(with: traitCollection).cgColor
        guard shares.count > 1, bounds.width > 0, bounds.height > 0 else {
            area.path = nil
            line.path = nil
            return
        }
        let step = bounds.width / CGFloat(shares.count - 1)
        let points = shares.enumerated().map { index, share in
            CGPoint(
                x: CGFloat(index) * step,
                y: bounds.height * (1 - CGFloat(min(1, max(0, share)))))
        }
        let curve = UIBezierPath()
        curve.move(to: points[0])
        for point in points.dropFirst() { curve.addLine(to: point) }
        let fill = UIBezierPath(cgPath: curve.cgPath)
        fill.addLine(to: CGPoint(x: bounds.width, y: bounds.height))
        fill.addLine(to: CGPoint(x: 0, y: bounds.height))
        fill.close()
        line.path = curve.cgPath
        area.path = fill.cgPath
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        setNeedsLayout()
    }
}
