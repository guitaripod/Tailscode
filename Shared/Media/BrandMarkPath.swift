import CoreGraphics
import TailscodeCore

extension BrandOutline {
    /// The outline as a path `side` points square, y running down as the marks are drawn, to be
    /// filled by the even-odd rule.
    func path(side: CGFloat) -> CGPath {
        let path = CGMutablePath()
        let scale = side / CGFloat(Self.box)
        func point(_ x: Double, _ y: Double) -> CGPoint {
            CGPoint(x: CGFloat(x) * scale, y: CGFloat(y) * scale)
        }
        for step in steps {
            switch step {
            case .move(let x, let y): path.move(to: point(x, y))
            case .line(let x, let y): path.addLine(to: point(x, y))
            case .curve(let x1, let y1, let x2, let y2, let x, let y):
                path.addCurve(to: point(x, y), control1: point(x1, y1), control2: point(x2, y2))
            case .close: path.closeSubpath()
            }
        }
        return path
    }
}
