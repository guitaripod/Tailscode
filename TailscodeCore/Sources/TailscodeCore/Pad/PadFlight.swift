import Foundation

/// Everything on a surface the ring can stand on at one moment, as a client finds it by looking.
public struct PadLook<Name: Hashable & Sendable>: Sendable {
    public var names: [Name]
    public var spots: [PadSpot]
    public var areas: [PadArea]
    /// Where the ring begins, for a page that is about one thing more than the others.
    public var home: Int?
    /// What left and right turn up and down while the ring is on it, such as a slider.
    public var turns: Set<Int>
    /// What an agent waits for, which the ring goes to by itself when it comes while the hand rests.
    public var asks: [Int]

    public init(
        names: [Name] = [], spots: [PadSpot] = [], areas: [PadArea] = [], home: Int? = nil, turns: Set<Int> = [], asks: [Int] = []
    ) {
        self.names = names
        self.spots = spots
        self.areas = areas
        self.home = home
        self.turns = turns
        self.asks = asks
    }
}

/// What a client does about a pad, one after the other.
public enum PadDeed<Name: Hashable & Sendable>: Equatable, Sendable {
    /// The ring goes there, and what is there is brought wholly into sight. `isMove` says a hand pushed it.
    case stand(Name, isMove: Bool)
    /// This area is scrolled that way by most of what it shows, and `again` is asked with what is then to be
    /// seen.
    case scroll(area: Int, PadDirection)
    /// There is nothing that way.
    case refuse(PadDirection)
    /// What the ring is on is turned up, for right, or down.
    case turn(Name, PadDirection)
    case run(PadAction, on: Name?)
    case begin(PadAction, on: Name?)
    case end(PadAction, on: Name?, PadEnding)
    /// It has to be held for longer to count.
    case tooShort(PadAction, on: Name?)
}

/// How something that lasts as long as a button is down came to its end.
public enum PadEnding: Equatable, Sendable {
    /// The button was let go of.
    case released
    /// The hand went on to something else, or the pad left.
    case cut
    /// The button that sends was pressed meanwhile, and that is all it means.
    case sent
    /// The button that goes back was, which takes back what was begun.
    case takenBack
}

/// A pad flying over a surface: where the ring stands and what every push and press comes to. A client looks
/// at its screen, says what there is to do on it, and does what comes out of this; what a hand means is worked
/// out here once for all of them.
public struct PadFlight<Name: Hashable & Sendable>: Sendable {
    public var pilot: PadPilot
    public private(set) var focus = PadFocus<Name>()

    private struct Way: Sendable {
        let direction: PadDirection
        let isFresh: Bool
        var scrolls = 0
    }

    private var going: Way?
    private var touched: TimeInterval = 0
    private var asked: Set<Name> = []

    /// How long the hand has to rest before the ring goes somewhere by itself.
    static var restful: TimeInterval { 1.2 }

    public init(pilot: PadPilot = PadPilot()) { self.pilot = pilot }

    /// What the ring is on.
    public var name: Name? { focus.name }

    /// Takes in something the hand did.
    public mutating func take(_ event: PadEvent, _ look: PadLook<Name>, _ scene: PadScene) -> [PadDeed<Name>] {
        switch event.kind {
        case .arrived, .left: break
        default: touched = event.time
        }
        let wasOnNothing = focus.name == nil || !look.names.contains { $0 == focus.name }
        var deeds = flown(pilot.take(event, in: scene), look)
        if case .pressed = event.kind, wasOnNothing, deeds.isEmpty, let start = begin(look) { deeds = [start] }
        return deeds
    }

    /// Lets time pass, for what has to be held.
    public mutating func tick(at time: TimeInterval, _ look: PadLook<Name>) -> [PadDeed<Name>] { flown(pilot.tick(at: time), look) }

    /// Goes on with a move once the area it needed has been scrolled.
    public mutating func again(_ look: PadLook<Name>) -> [PadDeed<Name>] {
        guard let going else { return [] }
        return move(going, look)
    }

    /// Whether a move waits for an area to have been scrolled.
    public var waits: Bool { going != nil }

    /// Looks where what the ring is on has gone. Its place in the look, and what is to be done: nothing most
    /// of the time, and going to what an agent has just asked when the hand rests.
    public mutating func follow(_ look: PadLook<Name>, at time: TimeInterval) -> [PadDeed<Name>] {
        let asks = look.asks.filter(look.names.indices.contains).map { look.names[$0] }
        let news = asks.first { !asked.contains($0) }
        asked = Set(asks)
        let before = focus.name
        let space = PadSpace(plain: look)
        focus.follow(look.names, in: space)
        if let news, pilot.grip == nil, time - touched > Self.restful, focus.name != news, let at = look.names.firstIndex(of: news) {
            focus.stand(on: at, look.names, space)
            return [.stand(news, isMove: false)]
        }
        guard let now = focus.name, now != before, before != nil else { return [] }
        return [.stand(now, isMove: false)]
    }

    /// Puts the ring on something itself: where a finger last was, or the page's own choice.
    public mutating func stand(on name: Name, _ look: PadLook<Name>) {
        guard let at = look.names.firstIndex(of: name) else { return }
        focus.stand(on: at, look.names, PadSpace(plain: look))
    }

    /// Puts the ring on what is nearest to a place.
    public mutating func stand(near point: (x: Double, y: Double), _ look: PadLook<Name>) {
        let space = PadSpace(plain: look)
        if let at = space.first(near: point) { focus.stand(on: at, look.names, space) }
    }

    /// Lets go of what is held and of where the ring is, for a surface that has gone.
    public mutating func leave() -> [PadDeed<Name>] {
        let deeds = flown(pilot.letGo(), PadLook())
        going = nil
        focus.clear()
        return deeds
    }

    private mutating func begin(_ look: PadLook<Name>) -> PadDeed<Name>? {
        let space = PadSpace(plain: look)
        guard let start = look.home.flatMap({ look.names.indices.contains($0) ? $0 : nil }) ?? space.first() else { return nil }
        focus.stand(on: start, look.names, space)
        return .stand(look.names[start], isMove: true)
    }

    private mutating func flown(_ orders: [PadOrder], _ look: PadLook<Name>) -> [PadDeed<Name>] {
        var deeds: [PadDeed<Name>] = []
        for (index, order) in orders.enumerated() {
            let here = focus.name
            switch order {
            case .move(let way, let step): deeds += move(Way(direction: way, isFresh: step == 0), look)
            case .run(let action):
                if index > 0, case .end(let held, isCut: true) = orders[index - 1], held.isHeldDown, action == .send || action == .back { continue }
                deeds.append(.run(action, on: here))
            case .begin(let action): deeds.append(.begin(action, on: here))
            case .tooShort(let action): deeds.append(.tooShort(action, on: here))
            case .end(let action, let isCut):
                let next = orders.indices.contains(index + 1) ? orders[index + 1] : nil
                let ending: PadEnding = !isCut ? .released : action.isHeldDown && next == .run(.send) ? .sent
                    : action.isHeldDown && next == .run(.back) ? .takenBack : .cut
                deeds.append(.end(action, on: here, ending))
            }
        }
        return deeds
    }

    private mutating func move(_ way: Way, _ look: PadLook<Name>) -> [PadDeed<Name>] {
        going = nil
        let known = focus.name.flatMap { name in look.names.firstIndex(of: name) }
        if let known, look.turns.contains(known), !way.direction.isVertical { return [.turn(look.names[known], way.direction)] }
        let space = PadSpace(spots: look.spots, areas: look.areas)
        let isLost = focus.name != nil && known == nil
        switch focus.move(way.direction, among: look.names, in: space, home: isLost ? nil : look.home, isFresh: way.isFresh) {
        case .to(let index): return [.stand(look.names[index], isMove: true)]
        case .nowhere: return [.refuse(way.direction)]
        case .scroll(let area):
            var way = way
            way.scrolls += 1
            if way.scrolls <= 4 { going = way }
            return [.scroll(area: area, way.direction)]
        }
    }
}

extension PadSpace {
    /// The same places without working out how to get from one to the other, for who only asks where things are.
    init<Name>(plain look: PadLook<Name>) { self.init(plain: look.spots, areas: look.areas) }
}
