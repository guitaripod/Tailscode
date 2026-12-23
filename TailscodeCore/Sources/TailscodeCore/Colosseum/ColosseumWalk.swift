import Foundation

/// How a keyboard goes about the world: round everything there is to press, or to what stands beside the
/// one it is on. The same on every desk, and all of it from where the controls lie.
public enum ColosseumWalk {
    public enum Way: Sendable, CaseIterable {
        case left, right, up, down
    }

    /// The order Tab takes: an agent and what it asks, the next agent, the stands, the corner.
    public static func order(_ controls: [ColosseumControl]) -> [ColosseumControl] {
        agents(controls).flatMap { [$0] + asks(of: $0, in: controls) } + controls.filter { $0.kind == .chip }
            + controls.filter(\.isTool)
    }

    /// The agents as they stand, a row at a time, which is how the digits count them.
    public static func agents(_ controls: [ColosseumControl]) -> [ColosseumControl] {
        controls.filter { $0.kind == .agent }.sorted { ($0.rect.y, $0.rect.x) < ($1.rect.y, $1.rect.x) }
    }

    /// One control on from `id` or back, round and round, and from nowhere the first or the last.
    public static func next(after id: String?, by step: Int, in controls: [ColosseumControl]) -> ColosseumControl? {
        let order = order(controls)
        guard !order.isEmpty else { return nil }
        guard let at = order.firstIndex(where: { $0.id == id }) else { return step > 0 ? order.first : order.last }
        return order[((at + step) % order.count + order.count) % order.count]
    }

    /// What stands beside `id` that way. An agent has what it asks under it, and those have each other
    /// beside them. Past the end of a row is the row after it, as the digits count. The stands and the
    /// corner are reached from the agents they lie over, under or beside. Nil when nothing is that way.
    public static func beside(_ id: String?, _ way: Way, in controls: [ColosseumControl]) -> ColosseumControl? {
        guard let from = controls.first(where: { $0.id == id }) else {
            return next(after: nil, by: way == .left || way == .up ? -1 : 1, in: controls.filter { !$0.isTool })
        }
        let own = asks(of: from, in: controls)
        var place = from
        if from.asks {
            if way == .up { return holder(of: from, in: controls) }
            if way != .down, let other = nearest(to: from, way, among: own.filter { $0.id != from.id }, isLevel: true) { return other }
            place = holder(of: from, in: controls) ?? from
        } else if way == .down, let ask = nearest(to: from, way, among: own) {
            return ask
        }
        guard way == .left || way == .right else {
            return nearest(to: place, way, among: controls.filter { !$0.asks && $0.id != place.id })
        }
        let row = place.kind == .agent ? agents(controls) : controls.filter { place.isTool ? $0.isTool : $0.kind == .chip }
        if let there = nearest(to: place, way, among: row, isLevel: true) { return there }
        if let at = row.firstIndex(where: { $0.id == place.id }), row.indices.contains(at + (way == .right ? 1 : -1)) {
            return row[at + (way == .right ? 1 : -1)]
        }
        let others = controls.filter { other in !other.asks && !row.contains { $0.id == other.id } }
        return nearest(to: place, way, among: others, isLevel: place.kind == .agent)
    }

    /// Where the keyboard goes once the control it was on has left the world: to that one when it is
    /// back, to the agent it was about, or to the agent standing nearest.
    public static func instead(of control: ColosseumControl, in controls: [ColosseumControl]) -> ColosseumControl? {
        controls.first { $0.id == control.id } ?? holder(of: control, in: controls)
            ?? agents(controls).min { distance($0, control) < distance($1, control) }
    }

    private static func asks(of agent: ColosseumControl, in controls: [ColosseumControl]) -> [ColosseumControl] {
        controls.filter { $0.asks && $0.agent == agent.agent }.sorted { $0.rect.x < $1.rect.x }
    }

    private static func holder(of ask: ColosseumControl, in controls: [ColosseumControl]) -> ColosseumControl? {
        controls.first { $0.kind == .agent && $0.agent == ask.agent }
    }

    /// The nearest that way, from middle to middle, where what is off to the side counts as further.
    /// `isLevel` leaves out what lies more to the side than that way.
    private static func nearest(
        to from: ColosseumControl, _ way: Way, among others: [ColosseumControl], isLevel: Bool = false
    ) -> ColosseumControl? {
        let here = from.rect.center
        return others.compactMap { other -> (ColosseumControl, Double)? in
            let there = other.rect.center
            let across = there.x - here.x, down = there.y - here.y
            let (along, aside) =
                switch way {
                case .left: (-across, abs(down))
                case .right: (across, abs(down))
                case .up: (-down, abs(across))
                case .down: (down, abs(across))
                }
            guard along > 1, !isLevel || along > aside else { return nil }
            return (other, along + aside * 2)
        }.min { $0.1 < $1.1 }?.0
    }

    private static func distance(_ one: ColosseumControl, _ other: ColosseumControl) -> Double {
        let here = one.rect.center, there = other.rect.center
        return hypot(here.x - there.x, here.y - there.y)
    }
}

extension ColosseumControl {
    /// The corner's own, which are the desk's and no agent's.
    public var isTool: Bool { kind.isTool }

    /// The key that presses one of the corner's from anywhere in the world. The way out is Escape's, which has
    /// smaller steps to take first, so whoever draws that one says when it is.
    public var key: String? {
        switch kind {
        case .more: return "."
        case .room: return "r"
        case .sound: return "m"
        case .agent, .approve, .deny, .answer, .chip, .close: return nil
        }
    }

    /// Whether it answers something an agent asks.
    public var asks: Bool { kind == .approve || kind == .deny || kind == .answer }
}
