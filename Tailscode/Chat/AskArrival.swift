import MidgarCore
import TailscodeCore
import UIKit

/// A card that waits on the person and knows how to arrive: its glass, the mark the card grows
/// out of, and its lines in the order they rise.
@MainActor
protocol AskArrivalCell: UICollectionViewCell {
    var arrivalCast: AskArrival.Cast? { get }
}

/// The bloom an ask arrives in, by Core's `AskCurtain.Bloom`. Nothing here may fade the card or
/// any view that holds its glass: a visual-effect view under a parent's alpha or mask renders
/// wrong for as long as either lasts. The glass forms by being handed its effect inside the
/// spring, which is how the system's own materials are meant to appear, and only the lines inside
/// it are faded.
///
/// A card is scaled and a row is moved only through a layer's sublayer transform, never a view's
/// transform: a cell sets its content view's frame on every layout pass and Auto Layout
/// sets every other view's, and a frame set under a transform cancels it, so a row posed that way
/// drew one frame at its new place before gliding from its old one, and a card scaled that way was
/// laid out as wide as it ends and the light round its edge ran past it.
@MainActor
enum AskArrival {
    struct Cast {
        let shell: UIVisualEffectView
        let effect: UIVisualEffect?
        let mark: UIView
        let rows: [UIView]
        let tint: UIColor
    }

    private static let layerName = "ask-arrival"

    /// Puts the card where its bloom starts: its glass not yet formed, its mark and lines not yet
    /// there, and the whole card small about its mark and `lift` below its place. Done in the
    /// frame the list takes the card, so no frame ever shows it finished before it arrives.
    /// Answers where the glass and the mark rest, read before the card is posed.
    @discardableResult
    static func pose(_ cell: AskArrivalCell, lift: CGFloat = 0) -> (shell: CGRect, mark: CGRect)? {
        guard let cast = cell.arrivalCast else { return nil }
        let content = cell.contentView
        settle(cell)
        content.layoutIfNeeded()
        let shell = cast.shell.frame
        let mark = restingFrame(of: cast.mark, in: content)
        draw(content.layer, at: seed(content, about: mark))
        if abs(lift) > 0.5 { hold(cell, by: lift) }
        cast.shell.effect = nil
        let pop = CGFloat(AskCurtain.Bloom.popScale)
        cast.mark.alpha = 0
        cast.mark.transform = CGAffineTransform(rotationAngle: CGFloat(AskCurtain.Bloom.popTurn))
            .scaledBy(x: pop, y: pop)
        for row in cast.rows {
            row.alpha = 0
            row.transform = CGAffineTransform(translationX: 0, y: CGFloat(AskCurtain.Bloom.rowRise))
        }
        return (shell, mark)
    }

    /// Runs the bloom from the pose, posing the card first in case nothing did.
    ///
    /// - Parameter lift: how far the page moved the card's place up in the frame it arrived, which
    ///   the card starts below by and rises out of on the rows' own spring, so it keeps its distance
    ///   from the row above while its bloom bounces.
    static func play(_ cell: AskArrivalCell, lift: CGFloat = 0) {
        guard let cast = cell.arrivalCast, let rest = pose(cell, lift: lift) else { return }
        guard rest.shell.width > 0, rest.shell.height > 0 else {
            settle(cell)
            return
        }
        home(cell.contentView.layer, bounce: AskCurtain.Bloom.bounce)
        release(cell)
        spring(AskCurtain.Bloom.response, bounce: AskCurtain.Bloom.bounce) {
            cast.shell.effect = cast.effect
        }
        pop(cast.mark)
        rise(cast.rows)
        ring(on: cell.contentView, around: rest.mark, tint: cast.tint)
        trace(on: cell.contentView, edge: rest.shell, tint: cast.tint)
    }

    /// Takes anything a bloom left behind off a card, and stops a bloom still running on it: the
    /// card stands finished, as a card being handed to another row must.
    static func settle(_ cell: AskArrivalCell) {
        cell.contentView.layer.sublayers?.filter { $0.name == layerName }
            .forEach { $0.removeFromSuperlayer() }
        for layer in [cell.layer, cell.contentView.layer] {
            layer.removeAnimation(forKey: layerName)
            draw(layer, at: .identity)
        }
        guard let cast = cell.arrivalCast else { return }
        cast.shell.effect = cast.effect
        for view in [cast.mark] + cast.rows {
            view.alpha = 1
            view.transform = .identity
        }
    }

    /// Draws a row `shift` points from where the list holds it, for the frame the list takes an
    /// ask in. Answers false for a row already being moved, which is left to finish.
    @discardableResult
    static func hold(_ cell: UICollectionViewCell, by shift: CGFloat) -> Bool {
        guard CATransform3DIsIdentity(cell.layer.sublayerTransform),
            cell.layer.animation(forKey: layerName) == nil
        else { return false }
        draw(cell.layer, at: CGAffineTransform(translationX: 0, y: shift))
        return true
    }

    /// Lets a held row glide to where the list holds it, on the card's spring without its bounce.
    static func release(_ cell: UICollectionViewCell) {
        home(cell.layer, bounce: 0)
    }

    /// Every spring here starts from the value the pose set rather than from what was last drawn,
    /// which for a card the list made this frame is a card that was never posed at all.
    private static func spring(
        _ response: Double, bounce: Double, delay: Double = 0, _ animations: @escaping () -> Void
    ) {
        UIView.animate(
            springDuration: response, bounce: bounce, initialSpringVelocity: 0, delay: delay,
            options: [.allowUserInteraction], animations: animations)
    }

    /// Sets how a layer draws everything in it, without the implicit fade a layer change otherwise
    /// gets: a cell's own layer moves the row, its content view's layer scales the card in it.
    private static func draw(_ layer: CALayer, at transform: CGAffineTransform) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.sublayerTransform = CATransform3DMakeAffineTransform(transform)
        CATransaction.commit()
    }

    /// Springs whatever a layer draws its contents at back to how the list holds them.
    private static func home(_ layer: CALayer, bounce: Double) {
        let from = layer.sublayerTransform
        guard !CATransform3DIsIdentity(from) else { return }
        draw(layer, at: .identity)
        let home = CASpringAnimation(perceptualDuration: AskCurtain.Bloom.response, bounce: bounce)
        home.preferredFrameRateRange = MidgarFrameRate.motion.range()
        home.keyPath = "sublayerTransform"
        home.fromValue = NSValue(caTransform3D: from)
        home.toValue = NSValue(caTransform3D: CATransform3DIdentity)
        home.duration = home.settlingDuration
        layer.add(home, forKey: layerName)
    }

    /// Where a view stands in the card with any transform of its own left out, which is where the
    /// mark rests while it is still popping.
    private static func restingFrame(of view: UIView, in content: UIView) -> CGRect {
        let size = view.bounds.size
        let rest = CGRect(
            x: view.center.x - size.width / 2, y: view.center.y - size.height / 2,
            width: size.width, height: size.height)
        return view.superview?.convert(rest, to: content) ?? rest
    }

    /// The card a touch small and low, scaled about its mark so the mark barely moves while the
    /// card opens away from it.
    private static func seed(_ content: UIView, about mark: CGRect) -> CGAffineTransform {
        let scale = CGFloat(AskCurtain.Bloom.seed)
        let pivot = CGPoint(x: mark.midX - content.bounds.midX, y: mark.midY - content.bounds.midY)
        return CGAffineTransform(translationX: 0, y: CGFloat(AskCurtain.Bloom.rise))
            .translatedBy(x: pivot.x, y: pivot.y)
            .scaledBy(x: scale, y: scale)
            .translatedBy(x: -pivot.x, y: -pivot.y)
    }

    /// The question mark comes from nothing, turned, and overshoots upright.
    private static func pop(_ mark: UIView) {
        UIView.animate(withDuration: 0.08, delay: 0, options: [.allowUserInteraction]) {
            mark.alpha = 1
        }
        spring(AskCurtain.Bloom.popResponse, bounce: AskCurtain.Bloom.popBounce) {
            mark.transform = .identity
        }
    }

    /// The lines inside rise into place one after another, close enough together to read as one
    /// motion rolling down the card.
    private static func rise(_ rows: [UIView]) {
        for (index, row) in rows.enumerated() {
            let delay = AskCurtain.Bloom.rowDelay(index)
            UIView.animate(
                withDuration: AskCurtain.Bloom.rowResponse * 0.55, delay: delay,
                options: [.curveEaseOut, .allowUserInteraction]
            ) {
                row.alpha = 1
            }
            spring(AskCurtain.Bloom.rowResponse, bounce: 0.12, delay: delay) {
                row.transform = .identity
            }
        }
    }

    /// One ring leaves the mark as it lands, spreading and fading: the card's "here".
    private static func ring(on content: UIView, around mark: CGRect, tint: UIColor) {
        let ring = CAShapeLayer()
        ring.name = layerName
        ring.frame = mark
        ring.path = UIBezierPath(ovalIn: CGRect(origin: .zero, size: mark.size)).cgPath
        ring.fillColor = nil
        ring.strokeColor = tint.resolvedColor(with: content.traitCollection).cgColor
        ring.lineWidth = 1.5
        ring.opacity = 0
        content.layer.addSublayer(ring)

        let scale = CABasicAnimation(keyPath: "transform.scale")
        scale.fromValue = 1
        scale.toValue = AskCurtain.Bloom.ringScale
        scale.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.8, 0.3, 1)
        let fade = CAKeyframeAnimation(keyPath: "opacity")
        fade.values = [0, 0.85, 0.3, 0]
        fade.keyTimes = [0, 0.1, 0.4, 1]
        let width = CABasicAnimation(keyPath: "lineWidth")
        width.fromValue = 2.5
        width.toValue = 0.5
        run([scale, fade, width], on: ring, delay: AskCurtain.Bloom.ringDelay, for: AskCurtain.Bloom.ring)
    }

    /// A light leaves the mark both ways round the card's edge and the two meet in the far corner,
    /// fading as they go: the whole card is outlined once, from where it was born. Each light is a
    /// thin bright line inside a wide faint one, which glows without a shadow's offscreen pass.
    private static func trace(on content: UIView, edge: CGRect, tint: UIColor) {
        let inset = edge.insetBy(dx: 0.75, dy: 0.75)
        let path = UIBezierPath(roundedRect: inset, cornerRadius: Theme.Radius.card - 0.75)
        let color = tint.resolvedColor(with: content.traitCollection)
        let strokes: [(width: CGFloat, color: UIColor)] = [
            (6, color.withAlphaComponent(0.28)), (1.75, color),
        ]
        for way in [path, path.reversing()] {
            for stroke in strokes {
                lightRun(way, width: stroke.width, color: stroke.color.cgColor, on: content)
            }
        }
    }

    private static func lightRun(_ way: UIBezierPath, width: CGFloat, color: CGColor, on content: UIView) {
        let light = CAShapeLayer()
        light.name = layerName
        light.frame = content.bounds
        light.path = way.cgPath
        light.fillColor = nil
        light.strokeColor = color
        light.lineWidth = width
        light.lineCap = .round
        light.strokeStart = 0
        light.strokeEnd = 0
        content.layer.addSublayer(light)

        let reach = 0.5
        let head = CABasicAnimation(keyPath: "strokeEnd")
        head.fromValue = 0
        head.toValue = reach
        head.timingFunction = CAMediaTimingFunction(controlPoints: 0.25, 0.6, 0.3, 1)
        let tail = CAKeyframeAnimation(keyPath: "strokeStart")
        tail.values = [0, 0, reach]
        tail.keyTimes = [0, NSNumber(value: AskCurtain.Bloom.traceLength), 1]
        tail.timingFunctions = [
            CAMediaTimingFunction(name: .linear),
            CAMediaTimingFunction(controlPoints: 0.4, 0.4, 0.3, 1),
        ]
        let fade = CAKeyframeAnimation(keyPath: "opacity")
        fade.values = [0, 1, 1, 0]
        fade.keyTimes = [0, 0.1, 0.6, 1]
        run([head, tail, fade], on: light, delay: AskCurtain.Bloom.traceDelay, for: AskCurtain.Bloom.trace)
    }

    private static func run(
        _ animations: [CAAnimation], on layer: CALayer, delay: Double, for duration: Double
    ) {
        let group = CAAnimationGroup()
        group.preferredFrameRateRange = MidgarFrameRate.motion.range()
        group.animations = animations
        group.duration = duration
        group.beginTime = layer.convertTime(CACurrentMediaTime(), from: nil) + delay
        group.fillMode = .backwards
        group.isRemovedOnCompletion = false
        CATransaction.begin()
        CATransaction.setCompletionBlock { [weak layer] in layer?.removeFromSuperlayer() }
        layer.add(group, forKey: layerName)
        CATransaction.commit()
    }
}
