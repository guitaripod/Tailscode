import CoreGraphics
import Foundation
import TailscodeCore

/// Paints a peer's orb (``PeerOrb``): a glass ball with its stars inside, lit from the upper left,
/// in the ink of its state. Work and a question are glass, a failure is glass with a crack through
/// it, what is over is stone, and what has not begun or cannot be reached is a ring with nothing in
/// it but its stars.
enum PeerOrbArt {
    struct Ink {
        let tone: CGColor
        /// What stone is cut from.
        let stone: CGColor
    }

    /// Paints into `box`, in a context whose y grows downwards.
    static func paint(_ orb: PeerOrb, in box: CGRect, ink: Ink, on context: CGContext) {
        context.saveGState()
        defer { context.restoreGState() }
        let ball = box.insetBy(dx: box.width * 0.03, dy: box.width * 0.03)
        switch orb.standing {
        case .waiting:
            glass(ball, tone: ink.tone, on: context)
            stars(orb.star, in: ball, color: CGColor(srgbRed: 0.64, green: 0.10, blue: 0.05, alpha: 1), on: context)
            gloss(ball, on: context)
        case .working:
            glass(ball, tone: ink.tone, on: context)
            stars(orb.star, in: ball, color: mix(ink.tone, black, 0.74), on: context)
            gloss(ball, on: context)
        case .failed:
            glass(ball, tone: ink.tone, on: context)
            stars(orb.star, in: ball, color: mix(ink.tone, black, 0.74), on: context)
            gloss(ball, on: context)
            crack(ball, on: context)
        case .done:
            stone(ball, tone: ink.stone, on: context)
            stars(orb.star, in: ball, color: mix(ink.stone, black, 0.5), on: context)
        case .pending, .offline:
            ring(ball, tone: ink.stone, dashed: orb.standing == .offline, on: context)
            stars(orb.star, in: ball, color: ink.stone, on: context)
        }
    }

    /// The light round a ball that is alive: a flame that rises off it, dying away at its edge. Drawn
    /// apart from the ball, because the light moves and the ball does not.
    static func paintFlame(round ball: CGRect, tone: CGColor, on context: CGContext) {
        let hot = mix(tone, white, 0.45)
        guard
            let gradient = CGGradient(
                colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
                colors: [
                    hot.copy(alpha: 0.9) ?? hot, tone.copy(alpha: 0.42) ?? tone, tone.copy(alpha: 0.04) ?? tone,
                ] as CFArray, locations: [0.5, 0.66, 1])
        else { return }
        let width = ball.width
        func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: ball.midX + x * width, y: ball.midY + y * width) }
        context.saveGState()
        context.move(to: at(0, 0.66))
        context.addCurve(to: at(-0.6, -0.12), control1: at(-0.42, 0.66), control2: at(-0.72, 0.28))
        context.addQuadCurve(to: at(-0.5, -0.6), control: at(-0.48, -0.34))
        context.addQuadCurve(to: at(-0.22, -0.53), control: at(-0.38, -0.48))
        context.addQuadCurve(to: at(0.04, -0.8), control: at(-0.05, -0.62))
        context.addQuadCurve(to: at(0.28, -0.52), control: at(0.12, -0.58))
        context.addQuadCurve(to: at(0.53, -0.63), control: at(0.42, -0.5))
        context.addQuadCurve(to: at(0.6, -0.12), control: at(0.48, -0.36))
        context.addCurve(to: at(0, 0.66), control1: at(0.72, 0.28), control2: at(0.42, 0.66))
        context.clip()
        context.drawRadialGradient(
            gradient, startCenter: at(0, 0), startRadius: 0, endCenter: at(0, -0.1), endRadius: width * 0.9,
            options: [])
        context.restoreGState()
    }

    private static let white = CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)
    private static let black = CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 1)

    private static func glass(_ ball: CGRect, tone: CGColor, on context: CGContext) {
        shade(ball, [mix(tone, white, 0.72), mix(tone, white, 0.12), mix(tone, black, 0.34)], [0, 0.52, 1], on: context)
    }

    private static func stone(_ ball: CGRect, tone: CGColor, on context: CGContext) {
        shade(ball, [mix(tone, white, 0.32), tone, mix(tone, black, 0.3)], [0, 0.6, 1], on: context)
    }

    /// The ball's own shading, its light at the upper left.
    private static func shade(_ ball: CGRect, _ colors: [CGColor], _ stops: [CGFloat], on context: CGContext) {
        guard
            let gradient = CGGradient(
                colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors as CFArray, locations: stops)
        else { return }
        context.saveGState()
        context.addEllipse(in: ball)
        context.clip()
        let light = CGPoint(x: ball.minX + ball.width * 0.36, y: ball.minY + ball.height * 0.28)
        context.drawRadialGradient(
            gradient, startCenter: light, startRadius: 0, endCenter: CGPoint(x: ball.midX, y: ball.midY),
            endRadius: ball.width * 0.56, options: .drawsAfterEndLocation)
        context.restoreGState()
    }

    private static func gloss(_ ball: CGRect, on context: CGContext) {
        context.setFillColor(white.copy(alpha: 0.78) ?? white)
        context.saveGState()
        context.translateBy(x: ball.minX + ball.width * 0.29, y: ball.minY + ball.height * 0.2)
        context.rotate(by: -.pi / 5)
        context.fillEllipse(
            in: CGRect(
                x: -ball.width * 0.13, y: -ball.height * 0.055, width: ball.width * 0.26, height: ball.height * 0.11))
        context.restoreGState()
    }

    private static func ring(_ ball: CGRect, tone: CGColor, dashed: Bool, on context: CGContext) {
        let line = max(1, ball.width * 0.075)
        context.setStrokeColor(tone)
        context.setLineWidth(line)
        if dashed { context.setLineDash(phase: 0, lengths: [ball.width * 0.16, ball.width * 0.12]) }
        context.strokeEllipse(in: ball.insetBy(dx: line / 2, dy: line / 2))
    }

    /// A crack right through, so what the ball stands on shows in it.
    private static func crack(_ ball: CGRect, on context: CGContext) {
        let turns: [(CGFloat, CGFloat)] = [
            (0.62, -0.05), (0.5, 0.24), (0.66, 0.42), (0.42, 0.62), (0.54, 0.8), (0.42, 1.05),
        ]
        context.saveGState()
        context.setBlendMode(.clear)
        context.setLineWidth(max(1, ball.width * 0.085))
        context.setLineJoin(.miter)
        context.addLines(
            between: turns.map { CGPoint(x: ball.minX + ball.width * $0.0, y: ball.minY + ball.height * $0.1) })
        context.strokePath()
        context.restoreGState()
    }

    private static func stars(_ count: Int, in ball: CGRect, color: CGColor, on context: CGContext) {
        context.setFillColor(color)
        let size = reach(of: count) * ball.width
        for place in places(count) {
            let center = CGPoint(x: ball.midX + place.x * ball.width, y: ball.midY + place.y * ball.height)
            context.addPath(star(at: center, reach: size))
        }
        context.fillPath()
    }

    private static func reach(of count: Int) -> CGFloat {
        switch count {
        case 1: return 0.27
        case 2: return 0.185
        case 3: return 0.165
        case 4: return 0.15
        case 5: return 0.135
        default: return 0.12
        }
    }

    /// Where each star's middle stands, off the ball's own middle.
    private static func places(_ count: Int) -> [CGPoint] {
        func around(_ number: Int, _ radius: CGFloat, from turn: CGFloat = -.pi / 2) -> [CGPoint] {
            (0..<number).map {
                let angle = turn + 2 * .pi * CGFloat($0) / CGFloat(number)
                return CGPoint(x: cos(angle) * radius, y: sin(angle) * radius)
            }
        }
        switch count {
        case 1: return [CGPoint(x: 0, y: 0.02)]
        case 2: return around(2, 0.2, from: .pi * 0.8)
        case 3: return around(3, 0.21)
        case 4: return around(4, 0.24, from: -.pi * 0.7)
        case 5: return around(5, 0.26)
        case 6: return [.zero] + around(5, 0.29)
        default: return [.zero] + around(6, 0.3)
        }
    }

    private static func star(at center: CGPoint, reach: CGFloat) -> CGPath {
        let path = CGMutablePath()
        for corner in 0..<10 {
            let angle = -CGFloat.pi / 2 + .pi * CGFloat(corner) / 5
            let length = corner.isMultiple(of: 2) ? reach : reach * 0.46
            let point = CGPoint(x: center.x + cos(angle) * length, y: center.y + sin(angle) * length)
            corner == 0 ? path.move(to: point) : path.addLine(to: point)
        }
        path.closeSubpath()
        return path
    }

    static func mix(_ color: CGColor, _ other: CGColor, _ share: CGFloat) -> CGColor {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
            let from = color.converted(to: space, intent: .defaultIntent, options: nil)?.components, from.count >= 3,
            let to = other.converted(to: space, intent: .defaultIntent, options: nil)?.components, to.count >= 3
        else { return color }
        return CGColor(
            srgbRed: from[0] + (to[0] - from[0]) * share, green: from[1] + (to[1] - from[1]) * share,
            blue: from[2] + (to[2] - from[2]) * share, alpha: 1)
    }
}
