import Foundation

/// One key an action is on, read once: the chords a hand presses, where they are heard, and what
/// they do.
public struct KeyBinding: Equatable, Sendable {
    public let id: String
    public let chords: [KeyChord]
    public let contexts: Set<KeyContext>
    public let action: KeyAction
}

/// What the second key of a sequence would do, for the card that answers a hand which stopped after
/// the first one.
public struct KeyContinuation: Equatable, Sendable, Identifiable {
    public let id: String
    public let title: String
    public let category: ShortcutCategory
    /// Every key that does it from here, the first one first.
    public let chords: [KeyChord]
    public let action: KeyAction
}

/// How long the keyboard's own cards wait before they show, so a hand that knows its keys never
/// sees one.
public enum KeyPace {
    /// From the first key of a sequence to the card that lists the second ones.
    public static let continuations: TimeInterval = 0.35
}

/// The lines of the card that says what a second key does, dealt into as many columns as leave every
/// one of them whole, one column after the other so a family of keys reads down.
public enum KeyCardGrid {
    /// How wide a line's caps and its words are drawn.
    public struct Line: Equatable, Sendable {
        public let keys: Double
        public let title: Double

        public init(keys: Double, title: Double) {
            self.keys = keys
            self.title = title
        }
    }

    /// Which lines each column holds. `apart` is the room between columns and `inside` the room
    /// between a line's caps and its words.
    public static func columns(_ lines: [Line], in room: Double, apart: Double, inside: Double) -> [Range<Int>] {
        for count in [4, 3, 2] {
            let dealt = deal(lines.count, into: count)
            let width = dealt.reduce(-apart) { width, column in
                width + apart + inside + (lines[column].map(\.keys).max() ?? 0) + (lines[column].map(\.title).max() ?? 0)
            }
            if width <= room { return dealt }
        }
        return deal(lines.count, into: 1)
    }

    private static func deal(_ count: Int, into columns: Int) -> [Range<Int>] {
        let used = min(columns, max(1, count / shortest))
        let tall = max(1, (count + used - 1) / used)
        return stride(from: 0, to: count, by: tall).map { $0..<min($0 + tall, count) }
    }

    /// Fewer lines than this and another column only makes the card harder to read.
    private static let shortest = 6
}

extension ShortcutSet {
    /// What can follow a key already pressed, in the order the registry lists the actions.
    public func continuations(after pending: [KeyChord], context: KeyContext) -> [KeyContinuation] {
        guard let first = pending.last else { return [] }
        var order: [String] = []
        var seconds: [String: [KeyChord]] = [:]
        for binding in bindings
        where binding.chords.count == 2 && binding.chords[0] == first && binding.contexts.contains(context) {
            if seconds[binding.id] == nil { order.append(binding.id) }
            seconds[binding.id, default: []].append(binding.chords[1])
        }
        return order.compactMap { id in
            guard let definition = ShortcutRegistry.definition(id), let chords = seconds[id] else { return nil }
            return KeyContinuation(
                id: id, title: definition.title, category: definition.category, chords: chords,
                action: definition.action)
        }
    }

    /// The shortest way to an action among the keys that would do it right now, or nothing when none
    /// of them would. `reaches` is asked about each of its keys, because what a letter does depends
    /// on where the keyboard is and on what the prompt box makes of it.
    public func quickest(_ id: String, reaches: ([KeyChord]) -> Bool) -> [KeyChord]? {
        bindings.filter { $0.id == id && reaches($0.chords) }
            .enumerated()
            .min { ($0.element.effort, $0.offset) < ($1.element.effort, $1.offset) }?
            .element.chords
    }

    /// The key that does something while the keys work the app, written out for a line of help.
    public func spelled(_ id: String, on platform: SummonPlatform) -> String? {
        guard let action = ShortcutRegistry.definition(id)?.action else { return nil }
        return quickest(id) { leads($0, to: action, context: .normal) }
            .map { $0.map { $0.spelled(on: platform) }.joined(separator: " ") }
    }

    /// Whether these keys, pressed one after another from here, end in this action.
    public func leads(
        _ chords: [KeyChord], to action: KeyAction, context: KeyContext, awaitingApproval: Bool = false
    ) -> Bool {
        var pending: [KeyChord] = []
        for chord in chords {
            switch resolve(chord, context: context, pending: pending, awaitingApproval: awaitingApproval) {
            case .pending(let held): pending = held
            case .run(let found): return found == action && chord == chords.last
            case .unbound: return false
            }
        }
        return false
    }
}

extension KeyBinding {
    /// How much a hand has to do: every key pressed or held counts one.
    fileprivate var effort: Int {
        chords.reduce(0) { $0 + 1 + ($1.control ? 1 : 0) + ($1.alt ? 1 : 0) + ($1.shift ? 1 : 0) }
    }
}
