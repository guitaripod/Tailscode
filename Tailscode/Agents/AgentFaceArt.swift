import TailscodeCore
import UIKit

/// An agent's face as a picture, for a place that shows pictures rather than views: the iPhone
/// sidebar's shelf. The tile fills the whole picture, since the place rounds its own corners; the
/// main character, the house whose model it thinks with, sits in the middle in its own colour, and
/// the program, where it is another house's, on a disc at the lower corner, which the shelf leaves
/// clear (its own live mark takes the upper one).
@MainActor
enum AgentFaceArt {
    /// The side the picture is drawn at; the shelf shrinks it to its place.
    static let side: CGFloat = 120

    /// What a picture of `crest` looks like under `traits`, so a theme or an appearance that moves
    /// its colours asks for a new one.
    static func look(_ crest: AgentCrest, traits: UITraitCollection) -> String {
        let hue = Theme.Color.crest(crest).resolvedColor(with: traits)
        let corner = crest.corner.map { Theme.Color.brandMark($0).resolvedColor(with: traits) }
        let ink = Theme.Color.label.resolvedColor(with: traits)
        return [hue, corner ?? .clear, ink].map(\.description).joined(separator: "|")
            + (traits.userInterfaceStyle == .dark ? "·d" : "·l")
    }

    static func image(_ crest: AgentCrest, traits: UITraitCollection) -> UIImage {
        let side = side
        let hue = Theme.Color.crest(crest).resolvedColor(with: traits)
        let dark = traits.userInterfaceStyle == .dark
        let ink = crest.inksHero ? hue : Theme.Color.label.resolvedColor(with: traits)
        let format = UIGraphicsImageRendererFormat.preferred()
        format.scale = 3
        format.opaque = false
        let bounds = CGRect(x: 0, y: 0, width: side, height: side)
        return UIGraphicsImageRenderer(size: bounds.size, format: format).image { context in
            let cg = context.cgContext
            cg.setFillColor(hue.withAlphaComponent(dark ? 0.26 : 0.16).cgColor)
            cg.fill(bounds)
            let edge = UIBezierPath(roundedRect: bounds.insetBy(dx: 1.5, dy: 1.5), cornerRadius: side * 0.22)
            edge.lineWidth = 3
            hue.withAlphaComponent(dark ? 0.5 : 0.36).setStroke()
            edge.stroke()
            let markSide = (side * 0.5).rounded()
            let markRect = CGRect(x: (side - markSide) / 2, y: (side - markSide) / 2, width: markSide, height: markSide)
            if let mark = crest.hero {
                draw(mark, in: markRect, ink: ink, on: cg)
            } else {
                drawInitial(crest.initial, in: bounds, size: side * 0.42, ink: hue)
            }
            guard let corner = crest.corner else { return }
            let disc = (side * 0.36).rounded()
            let discRect = CGRect(x: side - disc - side * 0.06, y: side - disc - side * 0.06, width: disc, height: disc)
            cg.setFillColor((dark ? UIColor.black : UIColor.white).withAlphaComponent(dark ? 0.55 : 0.85).cgColor)
            cg.fillEllipse(in: discRect)
            let cornerSide = (disc * 0.62).rounded()
            draw(
                corner,
                in: CGRect(
                    x: discRect.midX - cornerSide / 2, y: discRect.midY - cornerSide / 2, width: cornerSide,
                    height: cornerSide),
                ink: Theme.Color.brandMark(corner).resolvedColor(with: traits), on: cg)
        }
    }

    private static func draw(_ mark: BrandMark, in rect: CGRect, ink: UIColor, on cg: CGContext) {
        cg.saveGState()
        cg.translateBy(x: rect.minX, y: rect.minY)
        cg.addPath(mark.outline.path(side: rect.width))
        cg.setFillColor(ink.cgColor)
        cg.fillPath(using: .evenOdd)
        cg.restoreGState()
    }

    private static func drawInitial(_ letter: String, in bounds: CGRect, size: CGFloat, ink: UIColor) {
        let words = NSAttributedString(
            string: letter, attributes: [.font: UIFont.systemFont(ofSize: size, weight: .bold), .foregroundColor: ink])
        let measured = words.size()
        words.draw(at: CGPoint(x: bounds.midX - measured.width / 2, y: bounds.midY - measured.height / 2))
    }
}
