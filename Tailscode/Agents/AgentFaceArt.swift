import TailscodeCore
import UIKit

/// An agent's face as a picture, for a place that shows pictures rather than views: the iPhone
/// sidebar's shelf. It is the living face held still at rest, its aura burning at its chat's effort
/// and kept inside the picture, since the place clips and rounds its own corners; the program,
/// where it is another house's, stands on a disc at the lower corner, which the shelf leaves clear
/// (its own live mark takes the upper one).
@MainActor
enum AgentFaceArt {
    /// The side the picture is drawn at; the shelf shrinks it to its place.
    static let side: CGFloat = 120

    /// What a picture of `crest` looks like under `traits`, so a theme, an appearance, an effort or
    /// a change of how power is worn that moves it asks for a new one.
    static func look(_ crest: AgentCrest, traits: UITraitCollection) -> String {
        let hue = Theme.Color.crest(crest).resolvedColor(with: traits)
        let corner = crest.corner.map { Theme.Color.brandMark($0).resolvedColor(with: traits) }
        let ink = Theme.Color.label.resolvedColor(with: traits)
        return [hue, corner ?? .clear, ink].map(\.description).joined(separator: "|")
            + (traits.userInterfaceStyle == .dark ? "·d" : "·l") + "·\(crest.tier.rawValue)"
            + "·\(Power.current.wear(.lists).stamp)"
    }

    static func image(_ crest: AgentCrest, traits: UITraitCollection) -> UIImage {
        let side = side
        let dark = traits.userInterfaceStyle == .dark
        let format = UIGraphicsImageRendererFormat.preferred()
        format.scale = 3
        format.opaque = false
        let bounds = CGRect(x: 0, y: 0, width: side, height: side)
        var inks: [FaceInk: CGColor] = [:]
        for ink in FaceInk.allCases { inks[ink] = ink.color(crest: crest, traits: traits).cgColor }
        let hasCorner = crest.corner != nil
        let d = (side * 0.38).rounded()
        let inset = (side * 0.05).rounded()
        var painter = FacePainter(
            box: bounds, disc: hasCorner ? CGRect(x: side - d - inset, y: side - d - inset, width: d, height: d) : nil,
            ink: { inks[$0] ?? UIColor.label.cgColor }, dark: dark)
        painter.heroShare = FacePainter.filledHeroShare
        let frame = FaceMotion.still(.idle, crest: crest, dark: dark)
        return UIGraphicsImageRenderer(size: bounds.size, format: format).image { context in
            painter.paint(frame, in: context.cgContext)
            guard crest.hero == nil else { return }
            drawInitial(
                crest.initial, in: bounds, size: side * 0.42,
                ink: Theme.Color.crest(crest).resolvedColor(with: traits))
        }
    }

    private static func drawInitial(_ letter: String, in bounds: CGRect, size: CGFloat, ink: UIColor) {
        let words = NSAttributedString(
            string: letter, attributes: [.font: UIFont.systemFont(ofSize: size, weight: .bold), .foregroundColor: ink])
        let measured = words.size()
        words.draw(at: CGPoint(x: bounds.midX - measured.width / 2, y: bounds.midY - measured.height / 2))
    }
}
