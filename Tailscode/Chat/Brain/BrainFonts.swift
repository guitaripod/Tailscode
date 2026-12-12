import TailscodeCore
import UIKit

/// The faces the open brain sets its lists in. Rows are a fixed height from Core (28, 32 for a
/// finger, 40 and 48 for a note), so their type follows Dynamic Type up to the size a row can
/// hold and stops there; everything that wraps (the account's prose, the cards) takes the ramp's
/// own faces and grows without a ceiling.
@MainActor
enum BrainFonts {
    private static func capped(_ role: TypeRole, maximum: CGFloat) -> UIFont {
        let font = Theme.Ramp.font(role)
        return font.pointSize > maximum ? font.withSize(maximum) : font
    }

    static var rowTitle: UIFont { capped(.rowTitleStrong, maximum: 15) }
    static var rowArgument: UIFont { capped(.rowDetail, maximum: 14) }
    static var rowNumber: UIFont { capped(.rowStamp, maximum: 13) }
    static var rowStatus: UIFont { capped(.rowMeta, maximum: 13) }
    static var rowNote: UIFont { capped(.thought, maximum: 15) }
    static var rowSaid: UIFont { capped(.panelDetail, maximum: 15) }

    /// The row faces for a phone's compact list, whose rows grow with `scale` (Core's text scale),
    /// so the ceiling a row can hold grows with them.
    static func rowTitle(scale: CGFloat) -> UIFont { capped(.rowTitleStrong, maximum: 15 * scale) }
    static func rowArgument(scale: CGFloat) -> UIFont { capped(.rowDetail, maximum: 14 * scale) }
    static func rowNumber(scale: CGFloat) -> UIFont { capped(.rowStamp, maximum: 13 * scale) }
    static func rowStatus(scale: CGFloat) -> UIFont { capped(.rowMeta, maximum: 13 * scale) }
    static func rowNote(scale: CGFloat) -> UIFont { capped(.thought, maximum: 15 * scale) }
    static func rowSaid(scale: CGFloat) -> UIFont { capped(.panelDetail, maximum: 15 * scale) }

    /// The width of one character of the argument's face, for cutting a path to a width.
    static func argumentCharacterWidth(scale: CGFloat) -> CGFloat {
        ("0" as NSString).size(withAttributes: [.font: rowArgument(scale: scale)]).width
    }
}

extension UIColor {
    /// This colour mixed toward `other` and resolved against `traits`, for ink that must be a
    /// real colour at draw time.
    func resolvedMix(_ other: UIColor, _ amount: CGFloat, traits: UITraitCollection) -> UIColor {
        resolvedColor(with: traits).mixed(with: other.resolvedColor(with: traits), amount)
    }
}

extension BrainCanvas {
    /// The hairline of the open brain: the canvas walked a third of the way to the dim ink, which
    /// is stronger than the theme's own rule and is what edges and frames are drawn in.
    static let rule: UIColor = UIColor { traits in
        Theme.Color.background.resolvedColor(with: traits).mixed(
            with: Theme.Color.secondaryLabel.resolvedColor(with: traits), 0.34)
    }

    /// The raised ground of a card or a work line.
    static let raised = Theme.Color.secondaryBackground
}

/// How much smaller than the phone's ramp an open Megatron sets its type. A tablet's split is the
/// desk's layout, drawn for the desk's smaller faces, so it takes `NeuralStageMetrics.deskTypeScale`
/// and every other open stage keeps the ramp as it is. `BrainOpenView` sets it on itself, and
/// every view inside it reads it from its own traits.
struct BrainTypeScale: UITraitDefinition {
    static let defaultValue: CGFloat = 1
    static let affectsColorAppearance = false
    static let name = "BrainTypeScale"
    static let identifier = "com.guitaripod.tailscode.brainTypeScale"
}

/// The ramp's faces at the open Megatron's type scale (`BrainTypeScale`).
@MainActor
enum BrainType {
    private static var memo: [Key: UIFont] = [:]

    private struct Key: Hashable {
        let role: TypeRole
        let size: CGFloat
        let scale: CGFloat
    }

    static func scale(of traits: UITraitCollection) -> CGFloat { traits[BrainTypeScale.self] }

    static func font(_ traits: UITraitCollection, _ role: TypeRole) -> UIFont {
        scaled(Theme.Ramp.font(role), role: role, scale: scale(of: traits))
    }

    static func attributes(
        _ traits: UITraitCollection, _ role: TypeRole, color: UIColor = Theme.Color.label,
        alignment: NSTextAlignment = .natural
    ) -> [NSAttributedString.Key: Any] {
        var attributes = Theme.Ramp.attributes(role, color: color, alignment: alignment)
        let scale = scale(of: traits)
        guard scale != 1, let font = attributes[.font] as? UIFont else { return attributes }
        attributes[.font] = scaled(font, role: role, scale: scale)
        return attributes
    }

    static func lineSpacing(_ traits: UITraitCollection, _ role: TypeRole) -> CGFloat {
        Theme.Ramp.lineSpacing(role) * scale(of: traits)
    }

    private static func scaled(_ font: UIFont, role: TypeRole, scale: CGFloat) -> UIFont {
        guard scale != 1 else { return font }
        let key = Key(role: role, size: font.pointSize, scale: scale)
        if let kept = memo[key] { return kept }
        let made = font.withSize((font.pointSize * scale * 2).rounded() / 2)
        memo[key] = made
        return made
    }
}
