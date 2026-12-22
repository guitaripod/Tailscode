import Foundation

/// A conversation in miniature, for choosing a theme by looking at it: the bar with what stands
/// on the horizon, a prompt beside its blade, an answer, a card the agent delegated and the box
/// being typed in, over the theme's own sky.
///
/// It is geometry in a box of `width` by `height` that every client scales to its card and paints
/// with its own toolkit, so the preview is one design. Nothing in it is a word, because a preview
/// is looked at rather than read, and every mark wears the slot the real thing wears.
public enum ThemePreview {
    public static let width = 176.0
    public static let height = 132.0
    /// The bar's lower edge, where a horizon stands.
    public static let horizon = 26.0
    /// How large the sky's own points are drawn: a window's worth of sky seen in one card.
    public static let skyScale = 0.25
    /// How large what stands on the horizon is drawn.
    public static let horizonScale = 0.62
    /// How many stars of each layer are lit on top of the scaled sky, whose own are too fine to
    /// see at this size.
    public static let brightStars = [14, 12, 6, 3]
    /// How far in from the trailing edge the last body's light ends.
    public static let horizonInset = 6.0
    /// How far a lit blade's core is lifted toward white.
    static let bladeLift = 0.5

    public struct Mark: Sendable, Equatable {
        public let x: Double
        public let y: Double
        public let width: Double
        public let height: Double
        public let radius: Double
        public let color: String
        public let alpha: Double
        /// How far this mark's own light spills, in the box's points; zero for one that is ink.
        public let glow: Double
        /// The colour of that light, and of whatever lies over the mark: a blade is a core lifted
        /// toward white inside its own colour's light.
        public let light: String
        /// What lies over a card the agent delegated.
        public let wrap: Projection?

        init(
            _ x: Double, _ y: Double, _ width: Double, _ height: Double, radius: Double,
            color: String, alpha: Double = 1, glow: Double = 0, light: String? = nil,
            wrap: Projection? = nil
        ) {
            self.x = x
            self.y = y
            self.width = width
            self.height = height
            self.radius = radius
            self.color = color
            self.alpha = alpha
            self.glow = glow
            self.light = light ?? color
            self.wrap = wrap
        }
    }

    /// Everything the preview draws over the sky, back to front.
    public static func marks(for palette: Palette) -> [Mark] {
        let glow = (palette.scenery?.bladeGlow ?? 0) * 0.5
        let blade = { (color: String) in
            glow > 0 ? Contrast.blend(color, "#ffffff", bladeLift) ?? color : color
        }
        return [
            Mark(12, 12, 46, 4.5, radius: 2.25, color: palette.text, alpha: 0.85),
            Mark(0, horizon - 0.5, width, 0.75, radius: 0, color: palette.rule),
            Mark(12, 36, 2, 15, radius: 1, color: blade(palette.accent), glow: glow, light: palette.accent),
            Mark(20, 37, 92, 4.5, radius: 2.25, color: palette.text, alpha: 0.92),
            Mark(20, 45.5, 58, 4.5, radius: 2.25, color: palette.text, alpha: 0.92),
            Mark(12, 60, 128, 3.5, radius: 1.75, color: palette.textDim, alpha: 0.85),
            Mark(12, 67.5, 88, 3.5, radius: 1.75, color: palette.textDim, alpha: 0.85),
            Mark(
                12, 79, 152, 21, radius: 5, color: palette.subagentBg,
                light: palette.info, wrap: palette.scenery?.projection),
            Mark(12, 82, 2, 15, radius: 1, color: blade(palette.info), glow: glow, light: palette.info),
            Mark(21, 87.5, 52, 4, radius: 2, color: palette.info),
            Mark(79, 87.5, 40, 4, radius: 2, color: palette.textDim, alpha: 0.85),
            Mark(149, 86, 7, 7, radius: 3.5, color: palette.warn),
            Mark(12, 108, 152, 17, radius: 6, color: palette.canvasRaised),
            Mark(20, 114.75, 44, 3.5, radius: 1.75, color: palette.textDim, alpha: 0.6),
            Mark(
                18, 107.5, 140, 1.25, radius: 0.6, color: blade(palette.accent), glow: glow,
                light: palette.accent),
            Mark(149, 111.5, 10, 10, radius: 5, color: palette.accent, glow: glow * 0.6),
        ]
    }
}
