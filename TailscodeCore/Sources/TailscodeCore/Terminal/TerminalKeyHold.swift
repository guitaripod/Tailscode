import Foundation

/// Control and Alt on a keyboard of glass, where nobody can hold one key and press another: a press
/// holds it for the next key, a second press right after keeps it held until it is pressed again.
public struct TerminalKeyHold: Sendable, Equatable {
    public enum Key: Hashable, Sendable, CaseIterable {
        case control
        case alt

        var modifier: TerminalModifiers { self == .control ? .control : .alt }
    }

    public enum Hold: Sendable, Equatable {
        case off
        case next
        case locked
    }

    /// How soon a second press has to come to keep the key held.
    public static let doublePress = 0.35

    private var holds: [Key: Hold] = [:]
    private var pressed: [Key: TimeInterval] = [:]

    public init() {}

    public func hold(of key: Key) -> Hold { holds[key] ?? .off }

    public mutating func press(_ key: Key, at time: TimeInterval) {
        switch hold(of: key) {
        case .off: holds[key] = .next
        case .next:
            let isQuick = time - (pressed[key] ?? -.infinity) <= Self.doublePress
            holds[key] = isQuick ? .locked : .off
        case .locked: holds[key] = .off
        }
        pressed[key] = time
    }

    /// What goes with the key typed now. What was held only for it is let go.
    public mutating func spend() -> TerminalModifiers {
        var modifiers: TerminalModifiers = []
        for key in Key.allCases where hold(of: key) != .off {
            modifiers.insert(key.modifier)
            if hold(of: key) == .next { holds[key] = .off }
        }
        return modifiers
    }
}
