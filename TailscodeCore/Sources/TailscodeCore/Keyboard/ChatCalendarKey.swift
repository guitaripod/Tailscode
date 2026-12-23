import Foundation

/// What a key asks of the calendar while its own grid has the keyboard.
public enum ChatCalendarKey: Equatable, Sendable {
    case move(Way)
    case step(ChatCalendarStep)
    /// Into what the grid stands on: the chats of a day, or a month of the year.
    case enter

    public enum Way: CaseIterable, Sendable { case left, right, up, down }

    /// An arrow, on the keypad too.
    public init?(keyval: UInt32) {
        switch Keymap.offKeypad(keyval) {
        case Keymap.left: self = .move(.left)
        case Keymap.up: self = .move(.up)
        case Keymap.right: self = .move(.right)
        case Keymap.down: self = .move(.down)
        default: return nil
        }
    }

    /// The keys that move through a conversation walk the grid, whichever a person has bound them to.
    public init?(_ action: KeyAction) {
        switch action {
        case .calendarStep(.previousDay): self = .move(.left)
        case .calendarStep(.nextDay): self = .move(.right)
        case .scrollUp: self = .move(.up)
        case .scrollDown: self = .move(.down)
        case .halfPageUp: self = .step(.previousPage)
        case .halfPageDown: self = .step(.nextPage)
        case .scrollTop, .scrollBottom: self = .step(.today)
        case .openSelected: self = .enter
        default: return nil
        }
    }
}

extension ChatCalendarFocus {
    /// The day the grid's keyboard stands on: the one that is shown, or the last of a whole month that
    /// has come.
    public func standing(bounds: ChatCalendarBounds, calendar: Calendar = .current) -> ChatDay {
        day ?? bounds.clamp(ChatDay(year: month.year, month: month.month, day: month.dayCount(calendar: calendar)))
    }

    /// Where an arrow goes: a day or a week along in a month, a month or a row of `columns` months along
    /// in a year. Nothing goes past today or before the first chat.
    public func moved(
        _ way: ChatCalendarKey.Way, columns: Int, bounds: ChatCalendarBounds, calendar: Calendar = .current
    ) -> ChatCalendarFocus {
        let isBack = way == .left || way == .up
        let isAlong = way == .left || way == .right
        switch mode {
        case .month:
            let days = (isAlong ? 1 : 7) * (isBack ? -1 : 1)
            return .showing(
                bounds.clamp(standing(bounds: bounds, calendar: calendar).adding(days: days, calendar: calendar)))
        case .year:
            let months = (isAlong ? 1 : max(columns, 1)) * (isBack ? -1 : 1)
            return ChatCalendarFocus(
                mode: .year, month: bounds.clamp(month.adding(months: months, calendar: calendar)))
        }
    }
}
