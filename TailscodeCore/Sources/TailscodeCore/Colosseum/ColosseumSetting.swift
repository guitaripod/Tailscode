import Foundation

/// One thing a person can choose about the Colosseum, said and changed the same way by every client:
/// a switch, or one of a few choices.
public enum ColosseumSetting: String, CaseIterable, Sendable, Identifiable {
    case room, fight, sky, night, dim, keepAwake, clock, hour, stands, approvals

    public enum Group: Int, CaseIterable, Sendable {
        case world, screen, words, approvals

        /// What stands over its rows; nil where they speak for themselves.
        public var title: String? {
            switch self {
            case .world, .approvals: return nil
            case .screen: return Localized.text("Screen")
            case .words: return Localized.text("Also shown")
            }
        }

        public var settings: [ColosseumSetting] { ColosseumSetting.allCases.filter { $0.group == self } }
    }

    public var id: String { rawValue }

    public var group: Group {
        switch self {
        case .room, .fight, .sky: return .world
        case .night, .dim, .keepAwake: return .screen
        case .clock, .hour, .stands: return .words
        case .approvals: return .approvals
        }
    }

    public var title: String {
        switch self {
        case .room: return Localized.text("Scene")
        case .fight: return Localized.text("The fight")
        case .sky: return Localized.text("Sky")
        case .night: return Localized.text("Night light")
        case .dim: return Localized.text("Dim when calm for")
        case .keepAwake: return Localized.text("Keep the screen on")
        case .clock: return Localized.text("Clock")
        case .hour: return Localized.text("Last hour")
        case .stands: return Localized.text("Recent and also running")
        case .approvals: return Localized.text("Approve a command")
        }
    }

    /// What more there is to say about it, under its title.
    public var note: String? {
        switch self {
        case .room: return Localized.text("A tiger cub, a boss, or an island for each agent")
        case .fight: return Localized.text("Reduce Motion always keeps it still")
        default: return nil
        }
    }

    /// What there is to choose from, or nothing for a switch.
    public var choices: [String] {
        switch self {
        case .room: return Self.rooms.map(\.title)
        case .fight: return [Localized.text("Lively"), Localized.text("Gentle"), Localized.text("Still")]
        case .sky:
            return [Localized.text("By the hour"), Localized.text("Dawn"), Localized.text("Day"), Localized.text("Dusk"), Localized.text("Night")]
        case .night: return [Localized.text("Off"), Localized.text("22:00–07:00"), Localized.text("Always")]
        case .dim:
            return ColosseumStyle.dimChoices.map { $0.map { Localized.text("%d min", Int(($0 / 60).rounded())) } ?? Localized.text("Never") }
        case .keepAwake: return [Localized.text("While charging"), Localized.text("Always"), Localized.text("Never")]
        case .approvals: return [Localized.text("Hold the button"), Localized.text("Open the chat")]
        case .clock, .hour, .stands: return []
        }
    }

    /// Which of the choices stands in `style`; for a switch, `1` when it is on.
    public func chosen(in style: ColosseumStyle) -> Int { options.chosen(style) }

    /// `style` with that choice made instead.
    public func choosing(_ index: Int, in style: ColosseumStyle) -> ColosseumStyle { options.choosing(index, style) }

    /// The choice that stands in `style`, in words.
    public func value(in style: ColosseumStyle) -> String {
        let names = choices, index = chosen(in: style)
        guard !names.isEmpty else { return index == 1 ? Localized.text("On") : Localized.text("Off") }
        return names.indices.contains(index) ? names[index] : ""
    }

    /// The rooms in the order they go round.
    private static let rooms: [ColosseumRoom] = [.hunt, .raid, .board]

    private struct Options {
        let chosen: (ColosseumStyle) -> Int
        let choosing: (Int, ColosseumStyle) -> ColosseumStyle

        init<Value: Equatable>(_ key: WritableKeyPath<ColosseumStyle, Value>, _ values: [Value]) {
            chosen = { style in values.firstIndex(of: style[keyPath: key]) ?? 0 }
            choosing = { index, style in
                guard values.indices.contains(index) else { return style }
                var changed = style
                changed[keyPath: key] = values[index]
                return changed
            }
        }
    }

    private var options: Options {
        switch self {
        case .room: return Options(\.room, Self.rooms)
        case .fight: return Options(\.fight, [.lively, .gentle, .still])
        case .sky: return Options(\.sky, [.hour, .dawn, .day, .dusk, .night])
        case .night: return Options(\.night, [.off, .scheduled, .always])
        case .dim: return Options(\.dimAfter, ColosseumStyle.dimChoices)
        case .keepAwake: return Options(\.keepAwake, [.whileCharging, .always, .never])
        case .approvals: return Options(\.approvals, [.hold, .openChat])
        case .clock: return Options(\.showsClock, [false, true])
        case .hour: return Options(\.showsHour, [false, true])
        case .stands: return Options(\.showsStands, [false, true])
        }
    }
}
