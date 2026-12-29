import CodingAgentKit
import Foundation

/// The mark a state wears beside its word, so no state is told by colour alone.
public enum ColosseumGlyph: Int, Sendable, Hashable {
    case working, thinking, needs, retrying, moon, done, failed, stopped, away, engine, dot, close, more, swords, isles, loud, mute, paw

    init(_ state: WallState) {
        switch state {
        case .working: self = .working
        case .thinking: self = .thinking
        case .needsYou: self = .needs
        case .retrying: self = .retrying
        case .quiet: self = .moon
        case .background: self = .engine
        case .finished(.done): self = .done
        case .finished(.failed): self = .failed
        case .finished: self = .stopped
        case .away: self = .away
        }
    }

    init(_ outcome: AgentOutcome) {
        switch outcome {
        case .running: self = .working
        case .done: self = .done
        case .failed: self = .failed
        case .stopped: self = .stopped
        }
    }

    init(_ outcome: WallOutcome?) {
        switch outcome {
        case nil: self = .working
        case .done?: self = .done
        case .failed?: self = .failed
        case .stopped?: self = .stopped
        case .unknown?: self = .dot
        }
    }

    init(_ worker: WorkerState) {
        switch worker {
        case .working: self = .working
        case .quiet: self = .moon
        case .background(let stuck): self = stuck ? .needs : .engine
        case .finished: self = .done
        }
    }
}

/// Words placed on the page. `key` is what they are whatever they say, so the same thing said
/// anew fades from the old words to the new and one that moved glides there.
public struct ColosseumInscription: Sendable, Equatable {
    public var key: String
    /// The island it stands on, or none for the headline and the stands.
    public var slot: Int?
    public var region: ColosseumRegion
    public var x: Double
    public var y: Double
    /// Whether new words simply take the old ones' place, as a counter's do.
    public var swaps: Bool
}

/// Something on the page that is not words.
public struct ColosseumFixture: Sendable, Equatable {
    public enum Kind: Sendable, Equatable {
        /// The share of the model's window still free.
        case health(Double)
        case glyph(ColosseumGlyph)
        /// The darker ground a command stands on.
        case well
        /// The dark glass one of a raid's plates is.
        case pane
        case chip
        /// One of an agent's buttons, and the id of the control over it.
        case button(ColosseumControl.Kind, id: String)
        /// One of the client's own buttons, in the corner.
        case tool(ColosseumControl.Kind)
        /// The hour the agents just had, from an hour ago to now.
        case hour(WallRibbon)
    }

    public var key: String
    public var slot: Int?
    public var kind: Kind
    public var rect: ColosseumRect
    public var ink: ColosseumInk
}

/// Something on the page a person can press. The client lays a control of its own over `rect` for
/// the pointer, the keyboard and the screen reader; the world draws what it looks like.
public struct ColosseumControl: Sendable, Equatable, Identifiable {
    public enum Kind: Sendable, Equatable {
        /// The agent itself: a look at it, or its chat.
        case agent
        case approve
        case deny
        /// A question, or a command too long to be read on the plate: answered where it can be.
        case answer
        /// One of the stands' chips.
        case chip
        /// The client's own: what else there is to do, and the way out.
        case more, close
        /// The way to a room, and whether the raid is heard.
        case room(ColosseumRoom)
        case sound(isOn: Bool)

        /// What only a client has: these stand in the corner, and are nobody's.
        public var isTool: Bool {
            switch self {
            case .more, .close, .room, .sound: return true
            case .agent, .approve, .deny, .answer, .chip: return false
            }
        }

        /// The corner of a room: whether it is heard, the way to the next one, and the client's `own`. `sound`
        /// is nil where nothing is played.
        public static func corner(of room: ColosseumRoom, sound: RaidSoundSetting?, own: [Kind]) -> [Kind] {
            let heard = room == .raid ? sound.map { [Kind.sound(isOn: $0.enabled)] } ?? [] : []
            return heard + [.room(room.next)] + own
        }

        /// What it is called in an id.
        var word: String {
            switch self {
            case .agent: return "agent"
            case .approve: return "approve"
            case .deny: return "deny"
            case .answer: return "answer"
            case .chip: return "chip"
            case .more: return "more"
            case .close: return "close"
            case .room(.hunt): return "hunt"
            case .room(.raid): return "raid"
            case .room(.board): return "board"
            case .sound(let isOn): return isOn ? "sound" : "silence"
            }
        }

        /// What a screen reader and a tip say of one that stands in the corner.
        public var title: String {
            switch self {
            case .close: return Localized.text("Close")
            case .more: return Localized.text("More")
            case .room(let room): return room.title
            case .sound(let isOn): return isOn ? RaidSoundWords.turnOff : RaidSoundWords.turnOn
            case .agent, .approve, .deny, .answer, .chip: return ""
            }
        }

        var glyph: ColosseumGlyph {
            switch self {
            case .close: return .close
            case .room(.hunt): return .paw
            case .room(.raid): return .swords
            case .room(.board): return .isles
            case .sound(let isOn): return isOn ? .loud : .mute
            case .more, .agent, .approve, .deny, .answer, .chip: return .more
            }
        }
    }

    public var kind: Kind
    /// The session's key; empty for a button that is nobody's.
    public var agent: String
    /// The request that approving, refusing or answering it answers: one that has given way to another
    /// has a control of its own, so a hold begun on it ends with it.
    public var ask: String?
    public var rect: ColosseumRect
    /// What a screen reader says it is, and how it stands.
    public var label: String
    public var value: String

    public var id: String { kind.word + "|" + agent + (ask.map { "|" + $0 } ?? "") }
}

/// Everything there is to read and press, composed for one read of the wall on one screen.
public struct ColosseumPage: Sendable {
    public var layout: ColosseumLayout
    public var seats: ColosseumSeats
    public var wall: AgentWall
    public var look: ColosseumLook
    public var inscriptions: [ColosseumInscription] = []
    public var fixtures: [ColosseumFixture] = []
    public var controls: [ColosseumControl] = []
    /// What the fight may call out, already drawn.
    public var callouts: [String: ColosseumRegion] = [:]
    public var patches: [ColosseumPatch] = []
    public var sheet: (width: Int, height: Int)
    /// Counts the sheets there have been: patches for one are nothing to the next.
    public var sheetTurn: Int
    /// Counts how often all that was on the sheet was given up, on a new one or for a new screen:
    /// words of an older count may have been drawn over.
    public var sheetWipe: Int
}

/// Which island each agent has. An agent keeps the one it first took; a newcomer takes the first
/// that is free, and when one leaves for good the last agent moves into its place, so at most one
/// of them ever moves for another's sake.
public struct ColosseumSeats: Sendable, Equatable {
    public private(set) var slots: [String?] = []
    /// When each empty island was left.
    private var left: [Int: Double] = [:]
    /// How long an island stands empty before anybody moves into it.
    static let waits = 5.0

    public init() {}

    public func slot(of id: String) -> Int? { slots.firstIndex(of: id) }
    public func agent(in slot: Int) -> String? { slots.indices.contains(slot) ? slots[slot] : nil }
    public var count: Int { slots.count }

    public mutating func seat(_ ids: [String], at time: Double) {
        let here = Set(ids)
        for index in slots.indices {
            guard let id = slots[index], !here.contains(id) else { continue }
            slots[index] = nil
            left[index] = time
        }
        for id in ids where slot(of: id) == nil {
            if let free = slots.firstIndex(where: { $0 == nil }) {
                slots[free] = id
                left[free] = nil
            } else {
                slots.append(id)
            }
        }
        settle(at: time)
    }

    private mutating func settle(at time: Double) {
        while let last = slots.last, last == nil, let when = left[slots.count - 1], time - when >= Self.waits || slots.allSatisfy({ $0 == nil }) {
            left[slots.count - 1] = nil
            slots.removeLast()
        }
        for index in slots.indices where slots[index] == nil {
            guard let when = left[index], time - when >= Self.waits,
                let from = slots.lastIndex(where: { $0 != nil }), from > index
            else { continue }
            slots[index] = slots[from]
            slots[from] = nil
            left[index] = nil
            left[from] = when
        }
        while let last = slots.last, last == nil, let when = left[slots.count - 1], time - when >= Self.waits {
            left[slots.count - 1] = nil
            slots.removeLast()
        }
    }
}
