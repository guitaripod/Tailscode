import Foundation

/// The measurements of a chat's chrome, written once so three clients cannot drift into three
/// dialects.
///
/// The screen around a conversation used to carry nine kinds of pill: heights from 16 to 34,
/// corner radii of 0, 2, 3, 6, 8, 14, 17, 18 and 23, three fonts and two kinds of fill, each chosen
/// where it was needed. The chips were not wrong one at a time; together they read as a screen
/// nobody designed. This is the scale they are all drawn from. A client turns a number into points
/// or pixels and adds nothing — the same rule the type ramp has.
public enum ChatChrome {
    /// Where the chip is worn: a finger and a pointer ask for different heights, and the Mac and
    /// Linux ask for the same one.
    public enum Surface: Sendable {
        case touch
        case pointer
    }

    /// One chip's box. `height` is what is drawn; `hit` is what answers a press, which on a
    /// touch screen is larger than the chip and is reached by outsetting the target rather than
    /// by drawing a taller chip.
    public struct ChipMetrics: Sendable, Equatable {
        public let height: Double
        public let hit: Double
        public let iconSize: Double
        public let padding: Double
        public let iconGap: Double
        public let spacing: Double
    }

    public static func chip(on surface: Surface) -> ChipMetrics {
        switch surface {
        case .touch:
            return ChipMetrics(
                height: 30, hit: 44, iconSize: 12, padding: 11, iconGap: 5, spacing: 6)
        case .pointer:
            return ChipMetrics(
                height: 24, hit: 24, iconSize: 12, padding: 9, iconGap: 5, spacing: 6)
        }
    }

    /// The row of facts over the prompt box: context, spend, branch, agents out. Each is read at a
    /// glance and pressed rarely, so on a phone, where that row costs the transcript a line, it is
    /// drawn smaller than the controls beside the words, and a finger still gets the same target.
    /// A desk has the room, so its facts are its ordinary chips.
    public static func factChip(on surface: Surface) -> ChipMetrics {
        switch surface {
        case .touch:
            return ChipMetrics(
                height: 24, hit: 44, iconSize: 10, padding: 9, iconGap: 4, spacing: 5)
        case .pointer:
            return chip(on: .pointer)
        }
    }

    /// The row of choices over Home's box: what the message is, where it goes, who answers. Each is
    /// pressed often and with a thumb, and nothing under the row is being read, so on a phone it is
    /// drawn larger than a fact and its target reaches the box beneath it.
    public static func choiceChip(on surface: Surface) -> ChipMetrics {
        switch surface {
        case .touch:
            return ChipMetrics(
                height: 36, hit: 52, iconSize: 12, padding: 12, iconGap: 5, spacing: 6)
        case .pointer:
            return chip(on: .pointer)
        }
    }

    /// The font of the row of facts on `surface`.
    public static func factRole(on surface: Surface) -> TypeRole {
        surface == .touch ? .factChip : chipRole
    }

    /// The only corner radii the chat uses. A chip and a pill are capsules, so they have no
    /// number: their radius is half their height.
    public enum Radius {
        public static let control = 10.0
        public static let card = 14.0
        public static let composer = 20.0
        public static let sheet = 24.0
    }

    /// The font every chip, pill and band segment is set in. One role, so the three sizes of
    /// type a row of chips used to wear are one.
    public static let chipRole = TypeRole.chip

    /// What a chip is for, because a pill that reads a fact and a pill that makes a choice must
    /// not look alike.
    public enum Kind: Sendable, CaseIterable {
        /// Read, and opens the account behind it: context, spend, branch.
        case fact
        /// Something is happening or is wanted: agents out, work in the background, a goal.
        case live
        /// Makes a choice: the model and its effort, the lane.
        case control
    }

    public struct Fill: Sendable, Equatable {
        public let opaque: Bool
        /// Share of the ink colour mixed into the canvas to make the fill, so the fill is a
        /// colour on its own and never the translucent grey that lets text show through a chip.
        public let inkShare: Double
        /// The share on a light canvas, where the same amount of ink weighs more than it does on a dark one.
        public let inkShareOnLight: Double
        public let outlined: Bool

        init(opaque: Bool, inkShare: Double, inkShareOnLight: Double? = nil, outlined: Bool) {
            self.opaque = opaque
            self.inkShare = inkShare
            self.inkShareOnLight = inkShareOnLight ?? inkShare
            self.outlined = outlined
        }
    }

    public static func fill(_ kind: Kind) -> Fill {
        switch kind {
        case .fact: return Fill(opaque: true, inkShare: 0.07, outlined: false)
        case .live: return Fill(opaque: true, inkShare: 0.07, outlined: false)
        case .control: return Fill(opaque: true, inkShare: 0.04, outlined: true)
        }
    }

    /// The fill of every chip in a row over a phone's message box, a chat's facts and Home's choices
    /// alike: bright enough to stand off what passes under it, and quieter on a light canvas, where a
    /// whole row in one grey would look switched off.
    public static let boxFill = Fill(opaque: true, inkShare: 0.17, inkShareOnLight: 0.09, outlined: false)

    /// Meaning rides the glyph and the dot, never the ink and never the fill: a tinted text on a
    /// tinted capsule fails the contrast the palette was corrected for, and a fact that exists
    /// only in a tint is lost to anyone who cannot see it.
    public static func glyphTone(_ kind: Kind, tone: ActivityTone) -> ActivityTone {
        switch kind {
        case .fact, .control: return tone
        case .live: return tone == .quiet ? .live : tone
        }
    }

    /// How many facts one row holds before the rest scroll, so a chat never grows a second row of
    /// chips above its composer.
    public static let factRowRows = 1

    /// Gap between the last line of the transcript and whatever sits above the composer.
    public static let transcriptToChrome = 12.0
}
