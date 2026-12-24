import Foundation

/// The Power page as every client lays it out: which controls stand where, what each says and where
/// it stands now, read from the person's setting. A client draws the rows in this order, writes what
/// is done to them through `PowerStore.update`, and once a control is let go plays its `trial` on the
/// page's stage, so a choice is seen, heard and felt the moment it is made.
public struct PowerBoard: Sendable, Equatable {
    /// One area's controls.
    public struct Row: Sendable, Equatable, Identifiable {
        public let area: PowerArea
        public let isOn: Bool
        /// How strongly it shows, or nil for an area that is there or is not.
        public let strength: Double?
        /// The style it wears of its own, or nil while it follows the rest.
        public let style: PowerStyle.ID?

        public var id: PowerArea { area }

        /// Its strength in words: a share of how its style was drawn.
        public var share: String { PowerBoard.share(strength ?? 1) }
    }

    public struct Section: Sendable, Equatable {
        public let title: String
        public let rows: [Row]
    }

    /// What the stage plays for a control let go: the level picked again, the message sent again, or
    /// the sound alone from a beat before its blow.
    public enum Trial: Sendable, Equatable {
        case pick, send, hear
    }

    public let isOn: Bool
    public let styles: [PowerStyle]
    /// The style worn everywhere, or nil while areas wear different ones.
    public let style: PowerStyle.ID?
    /// How strongly power shows all over, or nil when a person has set areas of their own.
    public let preset: PowerPreset?
    public let sections: [Section]
    /// Whether anything is set otherwise than it ships.
    public let isChanged: Bool

    /// The page for `setting` on a device that has a motor for the hand and a keyboard drawn on its
    /// screen or has neither, whose rows are then left out, offering `styles` to choose between.
    public static func read(
        _ setting: PowerSetting, hasHaptics: Bool, hasKeyboard: Bool, styles: [PowerStyle] = PowerStyle.all
    ) -> PowerBoard {
        let sections = PowerArea.Group.allCases.map { group in
            Section(
                title: group.title,
                rows: group.areas.filter { ($0 != .touch || hasHaptics) && ($0 != .keys || hasKeyboard) }.map { area in
                    let dial = setting[area]
                    return Row(area: area, isOn: dial.isOn, strength: area.isGraded ? dial.strength : nil, style: dial.style)
                })
        }
        return PowerBoard(
            isOn: setting.isOn, styles: styles,
            style: setting.isMixed(among: styles) ? nil : PowerStyle.named(setting.style, among: styles).id,
            preset: PowerPreset.worn(by: setting), sections: sections.filter { !$0.rows.isEmpty },
            isChanged: setting != .standard)
    }

    public var rows: [Row] { sections.flatMap(\.rows) }

    /// Whether a style can be chosen at all, which takes more than one.
    public var hasStyles: Bool { styles.count > 1 }

    /// `strength` as a share in the reader's own notation, `100%` being as its style was drawn.
    public static func share(_ strength: Double, locale: Locale = .current) -> String {
        let formatter = NumberFormatter()
        formatter.locale = locale
        formatter.numberStyle = .percent
        formatter.maximumFractionDigits = 0
        let whole = (strength * 100).rounded()
        return formatter.string(from: NSNumber(value: whole / 100)) ?? "\(Int(whole))%"
    }

    /// Where a slider let go near a strength worth finding again comes to rest: as its style was
    /// drawn, or wherever it was left.
    public static func settled(_ strength: Double, in area: PowerArea) -> Double {
        let drawn = PowerSetting.shipped(area).strength
        return abs(strength - drawn) < 0.04 ? drawn : strength
    }

    /// The agent on the page's stage at `tier` in the icon the person chose for it, and what it is doing
    /// there: hard at work, where its light burns at its fullest.
    public static func crest(_ tier: PowerTier) -> AgentCrest {
        AgentCrest.dressed(agent: .claudeCode, name: "Claude Code", maker: nil, tier: tier)
    }

    public static let working = ActivityIcon(symbol: "", glyph: "", tone: .live, motion: .working)

    /// The levels to pick between on the stage, each by the word its effort is asked for with.
    public static let levels: [(tier: PowerTier, effort: String)] =
        ["medium", "high", "xhigh", "max", Ultracode.effortLevel].map { (PowerTier.read(effort: $0), $0) }

    /// Power dressed all over in `style`, as its card shows it before anybody has chosen it.
    public static func dressed(in style: PowerStyle) -> Power { Power(PowerSetting(style: style.id), among: [style]) }

    /// What the page says apart from its areas.
    public enum Words {
        public static var title: String { Localized.text("Power levels") }
        public static var summary: String { Localized.text("How an agent shows its effort, where and how strongly") }
        public static var switchTitle: String { Localized.text("Show power levels") }
        public static var switchDetail: String {
            Localized.text("Light, sound and touch that climb with the effort")
        }
        public static var stage: String { Localized.text("Pick a level, then send to see it land.") }
        public static var send: String { Localized.text("Send") }
        public static var style: String { Localized.text("Style") }
        public static var strength: String { Localized.text("Strength") }
        public static var volume: String { Localized.text("Volume") }
        public static var custom: String { Localized.text("Custom") }
        /// The choice that leaves an area in the style worn everywhere.
        public static var everywhere: String { Localized.text("Same as the rest") }
        public static var hear: String { Localized.text("Hear it") }
        public static var playing: String { Localized.text("Playing") }
        public static var reset: String { Localized.text("Reset power levels") }
        public static var soundNote: String {
            Localized.text(
                "Each of these is made on this device as it plays, from the same timeline the animation runs on, so the blow lands on the frame you see.")
        }
        public static var ringSwitch: String {
            Localized.text("In a chat they follow the ring switch and play under your music.")
        }
        public static var stillNote: String {
            Localized.text("Motion is reduced on this device, so the light holds still and nothing races or shakes.")
        }
        public static var off: String { Localized.text("Off") }

        /// Where the setting stands, for the row that opens the page.
        public static func standing(_ setting: PowerSetting, styles: [PowerStyle] = PowerStyle.all) -> String {
            guard setting.isOn else { return off }
            let strength = PowerPreset.worn(by: setting)?.title ?? custom
            guard styles.count > 1 else { return strength }
            guard !setting.isMixed(among: styles) else { return custom }
            return Localized.text("%@, %@", PowerStyle.named(setting.style, among: styles).name, strength)
        }
    }
}

extension PowerArea {
    /// What the page's stage plays once this area's control is let go, or nil for one that shows on
    /// it the whole time.
    public var trial: PowerBoard.Trial? {
        switch self {
        case .lists, .chat, .arena, .box, .names: return nil
        case .pick, .keys, .touch: return .pick
        case .send, .window: return .send
        case .sound: return .hear
        }
    }
}
