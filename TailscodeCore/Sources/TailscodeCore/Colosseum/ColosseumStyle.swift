import Foundation

/// How the Colosseum behaves on one device, kept there and never synced. It is stored under the
/// names the wall it replaced used where a choice carried over, so what a person had chosen stands.
public struct ColosseumStyle: Codable, Sendable, Equatable {
    /// How the agents fight: as hard as they work, with the blows but not the quakes and flashes, or
    /// not at all, everyone standing where they are.
    public enum Fight: String, Codable, Sendable, CaseIterable { case lively, gentle, still }

    /// Which sky stands over the walls: the hour's own, or one of the four always.
    public enum Sky: String, Codable, Sendable, CaseIterable { case hour, night, dawn, day, dusk }

    /// When the whole world is dimmed and warmed for a dark room.
    public enum Night: String, Codable, Sendable, CaseIterable { case off, scheduled, always }

    public enum KeepAwake: String, Codable, Sendable, CaseIterable { case whileCharging, always, never }

    /// Whether a command is approved here, by holding, or in its chat.
    public enum Approvals: String, Codable, Sendable, CaseIterable { case hold, openChat }

    /// Which of its rooms is looked into: the one that was open last.
    public var room: ColosseumRoom
    public var fight: Fight
    public var sky: Sky
    public var night: Night
    public var keepAwake: KeepAwake
    public var approvals: Approvals
    /// How long all has to be quiet before the world dims; nil never dims it.
    public var dimAfter: TimeInterval?
    public var showsClock: Bool
    public var showsHour: Bool
    public var showsStands: Bool

    public static let dimChoices: [TimeInterval?] = [300, 600, 1800, nil]
    public static let standard = ColosseumStyle()

    public init(
        room: ColosseumRoom = .hunt, fight: Fight = .lively, sky: Sky = .hour, night: Night = .off, keepAwake: KeepAwake = .whileCharging,
        approvals: Approvals = .hold, dimAfter: TimeInterval? = 600, showsClock: Bool = true, showsHour: Bool = true,
        showsStands: Bool = true
    ) {
        self.room = room
        self.fight = fight
        self.sky = sky
        self.night = night
        self.keepAwake = keepAwake
        self.approvals = approvals
        self.dimAfter = dimAfter
        self.showsClock = showsClock
        self.showsHour = showsHour
        self.showsStands = showsStands
    }

    private enum CodingKeys: String, CodingKey {
        case room, fight, sky, night, keepAwake, approvals, dimAfter, showsClock, showsHour
        case showsStands = "showsRails"
        case effects, still
        /// How many rooms there were to choose from when one was: a choice made before the hunt was there is not one
        /// against it.
        case rooms
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        func word<Value: RawRepresentable>(_ key: CodingKeys, _ fallback: Value) -> Value where Value.RawValue == String {
            ((try? values.decodeIfPresent(String.self, forKey: key)) ?? nil).flatMap(Value.init(rawValue:)) ?? fallback
        }
        func flag(_ key: CodingKeys, _ fallback: Bool) -> Bool {
            ((try? values.decodeIfPresent(Bool.self, forKey: key)) ?? nil) ?? fallback
        }
        let base = ColosseumStyle.standard
        let rooms = (try? values.decodeIfPresent(Int.self, forKey: .rooms)) ?? nil
        room = rooms == nil ? base.room : word(.room, base.room)
        let before: Fight = flag(.still, false) ? .still : (word(.effects, WallEffectsWord.subtle) == .off ? .gentle : base.fight)
        fight = word(.fight, before)
        sky = word(.sky, base.sky)
        night = word(.night, base.night)
        keepAwake = word(.keepAwake, base.keepAwake)
        approvals = word(.approvals, base.approvals)
        if (try? values.decodeNil(forKey: .dimAfter)) == true {
            dimAfter = nil
        } else {
            dimAfter = ((try? values.decodeIfPresent(TimeInterval.self, forKey: .dimAfter)) ?? nil) ?? base.dimAfter
        }
        showsClock = flag(.showsClock, base.showsClock)
        showsHour = flag(.showsHour, base.showsHour)
        showsStands = flag(.showsStands, base.showsStands)
    }

    /// The words the wall kept for how much it moved.
    private enum WallEffectsWord: String { case off, subtle, lively }

    public func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(room, forKey: .room)
        try values.encode(ColosseumRoom.allCases.count, forKey: .rooms)
        try values.encode(fight, forKey: .fight)
        try values.encode(sky, forKey: .sky)
        try values.encode(night, forKey: .night)
        try values.encode(keepAwake, forKey: .keepAwake)
        try values.encode(approvals, forKey: .approvals)
        try values.encode(dimAfter, forKey: .dimAfter)
        try values.encode(showsClock, forKey: .showsClock)
        try values.encode(showsHour, forKey: .showsHour)
        try values.encode(showsStands, forKey: .showsStands)
    }

    public func isNight(at date: Date, calendar: Calendar = .current) -> Bool {
        switch night {
        case .always: return true
        case .off: return false
        case .scheduled:
            let hour = calendar.component(.hour, from: date)
            return hour >= 22 || hour < 7
        }
    }

    public func encoded() -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(self), let text = String(data: data, encoding: .utf8) else { return "{}" }
        return text
    }

    /// The style a stored text holds; nothing or garbage is the standard one.
    public static func decoded(_ text: String?) -> ColosseumStyle {
        guard let data = text?.data(using: .utf8), let style = try? JSONDecoder().decode(ColosseumStyle.self, from: data)
        else { return .standard }
        return style
    }
}
