import Foundation

/// Something on a surface that can be stood on.
public struct PadSpot: Equatable, Sendable {
    /// All of it that belongs to it, whether or not it is scrolled into sight, `y` growing downwards.
    public var frame: SplitRect
    /// The area it scrolls in, by its place in the list of them.
    public var area: Int?

    public init(frame: SplitRect, area: Int? = nil) {
        self.frame = frame
        self.area = area
    }
}

/// A part of a surface that scrolls: where it is, and the ways there is more of it.
public struct PadArea: Equatable, Sendable {
    public var frame: SplitRect
    public var room: Set<PadDirection>
    /// The area this one scrolls in itself, such as the page a line of cards is on.
    public var within: Int?

    public init(frame: SplitRect, room: Set<PadDirection> = [], within: Int? = nil) {
        self.frame = frame
        self.room = room
        self.within = within
    }
}

/// Which of the things on a surface is next from the one that is stood on, told by where everything is and
/// nothing else. It holds for lists, grids, bars and panes beside each other alike, whichever client laid
/// them out.
public struct PadSpace: Sendable {
    public enum Step: Equatable, Sendable {
        /// To this one.
        case spot(Int)
        /// What is next is not in sight: this area has to be scrolled that way first.
        case scroll(Int)
        /// There is nothing that way, and a stick that is kept pushed stops here.
        case nowhere
    }

    public let spots: [PadSpot]
    public let areas: [PadArea]
    /// The way everything is read, line by line.
    private let reading: [Int]
    private let bridges: [Road: Int]

    private struct Road: Hashable {
        let from: Int
        let way: PadDirection
    }

    public init(spots: [PadSpot], areas: [PadArea] = []) {
        self.spots = spots
        self.areas = areas
        reading = ReadingOrder.lines(spots.map(\.frame))
        bridges = Self.bridges(over: spots, reading: reading)
    }

    /// Where a move leads.
    ///
    /// - Parameter eye: where on the thing that is stood on the person is looking, which is not its middle
    ///   when they came down a column onto something as wide as the page.
    /// - Parameter isFresh: whether the hand has just pushed. Only then does a move past the last thing that
    ///   way go round to the other end, so a stick that is kept pushed comes to rest at an end.
    public func step(_ way: PadDirection, from here: Int, eye: (x: Double, y: Double)? = nil, isFresh: Bool = true) -> Step {
        guard spots.indices.contains(here) else { return spots.isEmpty ? .nowhere : .spot(0) }
        let from = spots[here]
        if let area = around(from).first(where: { areas[$0].room.contains(way) }) {
            if Self.isCut(from.frame, by: areas[area].frame, way) { return .scroll(area) }
            let inside = spots.indices.filter { around(spots[$0]).contains(area) }
            guard let next = nearest(way, from: here, eye: eye, among: inside),
                Self.gap(from.frame, spots[next].frame, way) < Self.strides * Self.extent(of: areas[area].frame, way)
            else { return .scroll(area) }
            return .spot(next)
        }
        if let bridge = bridges[Road(from: here, way: way)] { return .spot(bridge) }
        if let next = nearest(way, from: here, eye: eye, among: Array(spots.indices)) { return .spot(next) }
        return isFresh ? round(way, from: here).map(Step.spot) ?? .nowhere : .nowhere
    }

    /// The areas something scrolls in, the nearest first.
    private func around(_ spot: PadSpot) -> [Int] {
        var found: [Int] = []
        var next = spot.area
        while let area = next, areas.indices.contains(area), !found.contains(area) {
            found.append(area)
            next = areas[area].within
        }
        return found
    }

    /// The one to stand on to begin with: what the client says matters most, or the first that is read.
    ///
    /// - Parameter page: a part that scrolls, which is looked through first.
    public func first(near point: (x: Double, y: Double)? = nil, on page: SplitRect? = nil) -> Int? {
        guard let point else { return reading.first }
        let own = page.map { page in
            spots.indices.filter { spots[$0].area.map { areas.indices.contains($0) && Self.isOne(areas[$0].frame, page) } ?? false }
        }
        return (own.flatMap { $0.isEmpty ? nil : $0 } ?? Array(spots.indices)).min { Self.distance(spots[$0].frame, to: point) < Self.distance(spots[$1].frame, to: point) }
    }

    private static func isOne(_ frame: SplitRect, _ other: SplitRect) -> Bool {
        abs(frame.x - other.x) < 24 && abs(frame.maxX - other.maxX) < 24 && min(frame.maxY, other.maxY) - max(frame.y, other.y) > other.height / 2
    }

    /// The one that covers most of the same place, where one covers half of it at least.
    func first(like frame: SplitRect) -> Int? {
        func share(_ other: SplitRect) -> Double {
            let wide = min(frame.maxX, other.maxX) - max(frame.x, other.x), high = min(frame.maxY, other.maxY) - max(frame.y, other.y)
            guard wide > 0, high > 0 else { return 0 }
            return wide * high / (frame.width * frame.height + other.width * other.height - wide * high)
        }
        return spots.indices.map { ($0, share(spots[$0].frame)) }.filter { $0.1 >= 0.5 }.max { $0.1 < $1.1 }?.0
    }

    /// The first thing of the next line of the page that begins a part of it, for a button that goes from part
    /// to part. `heads` are where the parts begin, from the top.
    public static func part(_ way: PadDirection, from y: Double, heads: [Double]) -> Double? {
        way.isForward ? heads.filter { $0 > y + 2 }.min() : heads.filter { $0 < y - 2 }.max()
    }

    /// How far along its page a move may lead before the page is scrolled to what is between instead.
    private static let strides = 0.62

    /// Past the last thing that way. Up and down go round to the other end of the column that is stood in, and
    /// across goes on to the next line, from the last one to the first.
    private func round(_ way: PadDirection, from here: Int) -> Int? {
        guard reading.count > 1, let at = reading.firstIndex(of: here) else { return nil }
        let from = spots[here].frame
        if way.isVertical {
            let column = spots.indices.filter { min(spots[$0].frame.maxX, from.maxX) - max(spots[$0].frame.x, from.x) > 1 }
            let end = way == .down ? column.min { spots[$0].frame.y < spots[$1].frame.y } : column.max { spots[$0].frame.maxY < spots[$1].frame.maxY }
            if let end, end != here { return end }
        }
        return reading[(at + (way.isForward ? 1 : reading.count - 1)) % reading.count]
    }

    private func nearest(_ way: PadDirection, from here: Int, eye: (x: Double, y: Double)?, among others: [Int]) -> Int? {
        let from = spots[here].frame
        let eye = eye ?? (from.midX, from.midY)
        let best = others.compactMap { other -> (Int, Double)? in
            guard other != here, let cost = Self.cost(from, spots[other].frame, way, eye: eye) else { return nil }
            return (other, cost)
        }.min { ($0.1, $0.0) < ($1.1, $1.0) }?.0
        guard let best else { return nil }
        return others.first { $0 != here && isTwin($0, of: here, in: best, way) } ?? best
    }

    /// Whether something in the row that is next is what the ring stands on in this one, such as the button at
    /// the end of each: a hand going down a list by its buttons means the next button and not its row.
    private func isTwin(_ other: Int, of here: Int, in row: Int, _ way: PadDirection) -> Bool {
        let from = spots[here].frame, to = spots[other].frame, around = spots[row].frame
        guard other != row, to.x >= around.x - 1, to.maxX <= around.maxX + 1, to.y >= around.y - 1, to.maxY <= around.maxY + 1
        else { return false }
        return way.isVertical
            ? abs(from.x - to.x) < 3 && abs(from.maxX - to.maxX) < 3 : abs(from.y - to.y) < 3 && abs(from.maxY - to.maxY) < 3
    }

    /// How much it takes to get from one rectangle to another that way, and nothing when it does not lie that
    /// way at all.
    ///
    /// What is ahead counts by how far ahead it begins, and by much more for every point it lies off to the
    /// side, so the row below wins over the button beyond its corner. Something inside what is stood on, such
    /// as a button in its row, lies the way its middle does; what is stood in lies the way back out.
    static func cost(_ from: SplitRect, _ to: SplitRect, _ way: PadDirection, eye: (x: Double, y: Double)) -> Double? {
        let here = Lane(from, way, eye: eye), there = Lane(to, way, eye: eye)
        if here.holds(there) {
            let isDeep = !way.isVertical || here.length > there.length * 2.4
            guard isDeep, there.middle - here.middle > here.length * 0.12 else { return nil }
            return there.start - here.start + there.aside(from: here.eye) * 0.3
        }
        if there.holds(here) {
            guard there.middle > here.middle + 1 else { return nil }
            return max(1, (there.end - here.end) * 0.5)
        }
        guard there.middle > here.middle + 1, there.end > here.end + 1, there.start > here.start + 1 else { return nil }
        let ahead = max(0, there.start - here.end)
        let overlap = max(0, here.end - there.start)
        let across = max(0, max(here.near, there.near) - min(here.far, there.far))
        guard overlap <= min(here.length, there.length) * 0.5 || across > 0 && overlap < here.length * 0.9 else { return nil }
        guard across <= max(24, (there.middle - here.middle) * 2.5) else { return nil }
        return ahead + overlap * 0.6 + across * 2.6 + there.aside(from: here.eye) * 0.35
    }

    /// A rectangle as seen by somebody going one way: where it starts and ends along the way, and how far it
    /// reaches to either side of it.
    private struct Lane {
        let start, end, near, far, eye: Double

        init(_ rect: SplitRect, _ way: PadDirection, eye: (x: Double, y: Double)) {
            switch way {
            case .down: (start, end, near, far) = (rect.y, rect.maxY, rect.x, rect.maxX)
            case .up: (start, end, near, far) = (-rect.maxY, -rect.y, rect.x, rect.maxX)
            case .right: (start, end, near, far) = (rect.x, rect.maxX, rect.y, rect.maxY)
            case .left: (start, end, near, far) = (-rect.maxX, -rect.x, rect.y, rect.maxY)
            }
            self.eye = way.isVertical ? eye.x : eye.y
        }

        var middle: Double { (start + end) / 2 }
        var length: Double { end - start }

        func holds(_ other: Lane) -> Bool {
            start <= other.start + 1 && end >= other.end - 1 && near <= other.near + 1 && far >= other.far - 1
                && (length > other.length + 2 || far - near > other.far - other.near + 2)
        }

        /// How far to the side of the way ahead it lies.
        func aside(from eye: Double) -> Double { eye < near ? near - eye : eye > far ? eye - far : 0 }
    }

    /// Whether more of it is out of sight that way, so that going on would pass over what it says.
    private static func isCut(_ frame: SplitRect, by area: SplitRect, _ way: PadDirection) -> Bool {
        switch way {
        case .up: return frame.y < area.y - 8
        case .down: return frame.maxY > area.maxY + 8
        case .left: return frame.x < area.x - 8
        case .right: return frame.maxX > area.maxX + 8
        }
    }

    private static func gap(_ from: SplitRect, _ to: SplitRect, _ way: PadDirection) -> Double {
        switch way {
        case .up: return from.y - to.maxY
        case .down: return to.y - from.maxY
        case .left: return from.x - to.maxX
        case .right: return to.x - from.maxX
        }
    }

    private static func extent(of area: SplitRect, _ way: PadDirection) -> Double { way.isVertical ? area.height : area.width }

    private static func distance(_ rect: SplitRect, to point: (x: Double, y: Double)) -> Double {
        let across = max(rect.x - point.x, 0, point.x - rect.maxX)
        let down = max(rect.y - point.y, 0, point.y - rect.maxY)
        return across * across + down * down
    }

    /// Moves that are bent so that everything can be got to and nothing is a dead end. Where things are says
    /// which is nearest and not that every one of them is some other's nearest, and a control nobody can reach
    /// does not exist for a person with a pad. Whatever is left over is put in on the way to what it stands
    /// nearest to, and leads on to where that way led before.
    private static func bridges(over spots: [PadSpot], reading: [Int]) -> [Road: Int] {
        guard spots.count > 1, spots.count <= 400 else { return [:] }
        let plain = PadSpace(plain: spots, areas: [], reading: reading)
        var roads: [Road: Int] = [:]
        for here in spots.indices {
            for way in PadDirection.allCases {
                let middle = (spots[here].frame.midX, spots[here].frame.midY)
                roads[Road(from: here, way: way)] =
                    plain.nearest(way, from: here, eye: middle, among: Array(spots.indices)) ?? plain.round(way, from: here)
            }
        }
        var bent: [Road: Int] = [:]
        for _ in 0..<(spots.count * 2) {
            let ahead = reached(from: 0, by: roads)
            let lost = Set(spots.indices).subtracting(ahead)
            if let (road, spot) = cheapest(from: ahead, to: lost, spots) {
                if let old = roads[road] { roads[Road(from: spot, way: road.way)] = old; bent[Road(from: spot, way: road.way)] = old }
                roads[road] = spot
                bent[road] = spot
                continue
            }
            let back = reaching(0, by: roads)
            let stuck = Set(spots.indices).subtracting(back)
            guard let (road, spot) = cheapest(from: stuck, to: back, spots) else { break }
            roads[road] = spot
            bent[road] = spot
        }
        return bent
    }

    init(plain spots: [PadSpot], areas: [PadArea], reading: [Int]? = nil) {
        self.spots = spots
        self.areas = areas
        self.reading = reading ?? ReadingOrder.lines(spots.map(\.frame))
        bridges = [:]
    }

    private static func reached(from start: Int, by roads: [Road: Int]) -> Set<Int> {
        var found: Set<Int> = [start]
        var edge = [start]
        while let here = edge.popLast() {
            for way in PadDirection.allCases {
                if let next = roads[Road(from: here, way: way)], found.insert(next).inserted { edge.append(next) }
            }
        }
        return found
    }

    private static func reaching(_ end: Int, by roads: [Road: Int]) -> Set<Int> {
        var into: [Int: [Int]] = [:]
        for (road, next) in roads { into[next, default: []].append(road.from) }
        var found: Set<Int> = [end]
        var edge = [end]
        while let here = edge.popLast() {
            for before in into[here] ?? [] where found.insert(before).inserted { edge.append(before) }
        }
        return found
    }

    /// The shortest move from any of one set to any of the other, however far to the side it leads.
    private static func cheapest(from some: Set<Int>, to others: Set<Int>, _ spots: [PadSpot]) -> (Road, Int)? {
        var best: (road: Road, spot: Int, cost: Double)?
        for here in some.sorted() {
            for there in others.sorted() {
                let from = spots[here].frame, to = spots[there].frame
                let across = to.midX - from.midX, down = to.midY - from.midY
                let way: PadDirection = abs(across) > abs(down) ? (across > 0 ? .right : .left) : (down > 0 ? .down : .up)
                let cost = abs(across) + abs(down)
                if best.map({ cost < $0.cost }) ?? true { best = (Road(from: here, way: way), there, cost) }
            }
        }
        return best.map { ($0.road, $0.spot) }
    }
}

/// The order things on a page are read in.
enum ReadingOrder {
    /// Line by line, and a tall thing beside others before the ones that stand next to it.
    static func lines(_ parts: [SplitRect]) -> [Int] {
        var left = parts.indices.sorted { (parts[$0].y, parts[$0].x, $0) < (parts[$1].y, parts[$1].x, $1) }
        var order: [Int] = []
        while let top = left.first {
            let bottom = parts[top].maxY
            let line = left.filter { index in
                let part = parts[index]
                return index == top
                    || min(bottom, part.maxY) - max(parts[top].y, part.y) > min(parts[top].height, part.height) / 2
            }.sorted { (parts[$0].x, parts[$0].y, $0) < (parts[$1].x, parts[$1].y, $1) }
            order += line
            let taken = Set(line)
            left.removeAll(where: taken.contains)
        }
        return order
    }
}
