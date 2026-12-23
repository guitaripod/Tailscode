import Foundation

/// What one area wears: whether power shows there at all, how strongly, and in which style when not
/// the one worn everywhere.
public struct PowerDial: Sendable, Equatable, Hashable, Codable {
    public var isOn: Bool
    /// 1 as its style was drawn, up or down from there.
    public var strength: Double
    public var style: PowerStyle.ID?

    public init(isOn: Bool = true, strength: Double = 1, style: PowerStyle.ID? = nil) {
        self.isOn = isOn
        self.strength = strength
        self.style = style
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        isOn = (try? values.decodeIfPresent(Bool.self, forKey: .isOn)) ?? true
        strength = (try? values.decodeIfPresent(Double.self, forKey: .strength)) ?? 1
        style = try? values.decodeIfPresent(PowerStyle.ID.self, forKey: .style)
    }
}

/// Everything a person decides about how power shows, kept as one value: whether it does at all, the
/// style it wears, and each area's own dial. Only what was changed is kept, so an area nobody touched
/// goes on following what the app ships, and an area or a style this version does not know is kept
/// as it was written for the one that does.
public struct PowerSetting: Sendable, Equatable, Codable {
    public var isOn: Bool
    public var style: PowerStyle.ID
    private var dials: [String: PowerDial]

    public init(isOn: Bool = true, style: PowerStyle.ID = PowerStyle.standard.id) {
        self.isOn = isOn
        self.style = style
        dials = [:]
    }

    public static let standard = PowerSetting()

    /// How an area ships: on and as drawn, but for sound, which waits to be asked for.
    public static func shipped(_ area: PowerArea) -> PowerDial {
        area == .sound ? PowerDial(isOn: false, strength: 0.7) : PowerDial()
    }

    public subscript(area: PowerArea) -> PowerDial {
        get {
            var dial = dials[area.rawValue] ?? Self.shipped(area)
            dial.strength = Self.held(dial.strength, in: area)
            return dial
        }
        set {
            var dial = newValue
            dial.strength = Self.held(dial.strength, in: area)
            dials[area.rawValue] = dial == Self.shipped(area) ? nil : dial
        }
    }

    /// The style an area wears out of `styles`: its own, or the one worn everywhere.
    public func style(of area: PowerArea, among styles: [PowerStyle] = PowerStyle.all) -> PowerStyle {
        .named(self[area].style ?? style, among: styles)
    }

    /// Whether any area is dressed otherwise than the rest.
    public func isMixed(among styles: [PowerStyle] = PowerStyle.all) -> Bool {
        let worn = PowerStyle.named(style, among: styles)
        return PowerArea.allCases.contains { style(of: $0, among: styles) != worn }
    }

    /// Dresses everything in one style.
    public mutating func wear(_ style: PowerStyle.ID) {
        self.style = style
        for area in PowerArea.allCases where self[area].style != nil { self[area].style = nil }
    }

    private static func held(_ strength: Double, in area: PowerArea) -> Double {
        guard strength.isFinite else { return shipped(area).strength }
        return min(area.range.upperBound, max(area.range.lowerBound, strength))
    }

    private enum CodingKeys: String, CodingKey {
        case isOn, style, dials
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        isOn = (try? values.decodeIfPresent(Bool.self, forKey: .isOn)) ?? true
        style = (try? values.decodeIfPresent(PowerStyle.ID.self, forKey: .style)) ?? PowerStyle.standard.id
        let written = (try? values.decodeIfPresent([String: Written].self, forKey: .dials)) ?? [:]
        dials = written.compactMapValues(\.dial)
    }

    /// A dial as it stands in what was saved, read on its own so one nobody can read costs its own
    /// area its setting and no other.
    private struct Written: Decodable {
        let dial: PowerDial?

        init(from decoder: Decoder) throws { dial = try? PowerDial(from: decoder) }
    }
}

/// How strongly power shows all over at once, over whatever styles are worn. Whether anything is
/// heard is never a preset's to change: a sound nobody asked for is not a strength.
public enum PowerPreset: String, Sendable, CaseIterable {
    case subtle, standard, most

    public var title: String {
        switch self {
        case .subtle: return Localized.text("Subtle")
        case .standard: return Localized.text("Standard")
        case .most: return Localized.text("Max")
        }
    }

    private func dial(_ area: PowerArea) -> PowerDial {
        switch self {
        case .subtle:
            switch area {
            case .lists, .box, .pick, .keys, .touch: return PowerDial(strength: 0.5)
            case .chat, .arena, .send: return PowerDial(strength: 0.6)
            case .window: return PowerDial(isOn: false)
            case .sound, .names: return PowerSetting.shipped(area)
            }
        case .standard: return PowerSetting.shipped(area)
        case .most: return area.isGraded && area != .sound ? PowerDial(strength: area.range.upperBound) : PowerSetting.shipped(area)
        }
    }

    /// `setting` turned to this strength, its styles and its sounds as they are.
    public func applied(to setting: PowerSetting) -> PowerSetting {
        var turned = setting
        turned.isOn = true
        for area in PowerArea.allCases where area != .sound {
            var dial = dial(area)
            dial.style = setting[area].style
            turned[area] = dial
        }
        return turned
    }

    /// The preset `setting` stands at, or nil when it is a person's own.
    public static func worn(by setting: PowerSetting) -> PowerPreset? {
        allCases.first { $0.applied(to: setting) == setting }
    }
}

/// The person's setting, kept on the device like everything else about how this app looks, and the
/// power it makes.
public enum PowerStore {
    public static let key = "tailscode.power.setting"
    public static let didChange = Notification.Name("tailscode.power.didChange")
    /// Where the sounds' switch and volume were kept before power had a setting of its own.
    static let soundsKey = "auraSoundsEnabled", volumeKey = "auraSoundVolume"

    private static let lock = NSLock()
    nonisolated(unsafe) private static var memo: Power?

    /// What the person's setting makes of power, worked out once for every change of it.
    public static var current: Power { lock.withLock { currentLocked() } }

    private static func currentLocked() -> Power {
        if let memo { return memo }
        let read = Power(saved(in: .standard))
        memo = read
        return read
    }

    /// The setting `defaults` holds, or what the app ships with the sounds' old switch and volume.
    static func saved(in defaults: UserDefaults) -> PowerSetting {
        if let data = defaults.data(forKey: key), let read = try? JSONDecoder().decode(PowerSetting.self, from: data) {
            return read
        }
        var setting = PowerSetting.standard
        if let on = defaults.object(forKey: soundsKey) as? Bool { setting[.sound].isOn = on }
        if let volume = defaults.object(forKey: volumeKey) as? Double { setting[.sound].strength = volume }
        return setting
    }

    /// Changes the setting as one step with the read it starts from, so two changes made at once never
    /// drop each other's.
    public static func update(_ change: (inout PowerSetting) -> Void) {
        let changed = lock.withLock {
            let before = currentLocked().setting
            var setting = before
            change(&setting)
            guard setting != before else { return false }
            if let data = try? JSONEncoder().encode(setting) { UserDefaults.standard.set(data, forKey: key) }
            memo = Power(setting)
            return true
        }
        if changed { StoreNotice.post(didChange) }
    }

    /// Reads the stored setting again: another window or a settings file changed it.
    public static func reload() {
        lock.withLock { memo = nil }
        StoreNotice.post(didChange)
    }
}
