import Foundation

/// Where caps are set down over the controls they belong to: on the control's edge, inside the
/// window, clear of each other and of the words around them, so every one of them can be read and
/// so can everything under them.
public enum KeyCapLayout {
    public enum Style: Sendable {
        /// The letters of a hint, at the corner reading starts from.
        case hint
        /// The key a control answers to, at its foot, or at the far end of one that is wide.
        case key
        /// The number a row of a list answers to, where a numbered list keeps them: all of them in one line.
        case number
    }

    public struct Size: Equatable, Sendable {
        public let width: Double
        public let height: Double

        public init(width: Double, height: Double) {
            self.width = width
            self.height = height
        }
    }

    public struct Cap: Equatable, Sendable {
        public let size: Size
        public let control: SplitRect
        public let style: Style

        public init(_ size: Size, on control: SplitRect, style: Style) {
            self.size = size
            self.control = control
            self.style = style
        }
    }

    /// What lies around the controls that have caps: the words and pictures, which are there to be read,
    /// and the other controls, which a cap on their edge would seem to belong to.
    public struct Ground: Equatable, Sendable {
        public var words: [SplitRect]
        public var controls: [SplitRect]

        public init(words: [SplitRect] = [], controls: [SplitRect] = []) {
            self.words = words
            self.controls = controls
        }

        /// Takes out what a solid ground drawn over all of this hides, a sheet for one. Of something it
        /// hides in part, what sticks out from under it stays.
        public mutating func hide(under cover: SplitRect) {
            words = words.flatMap { Self.parts(of: $0, outside: cover) }
            controls = controls.flatMap { Self.parts(of: $0, outside: cover) }
        }

        private static func parts(of area: SplitRect, outside cover: SplitRect) -> [SplitRect] {
            let left = max(area.x, cover.x), right = min(area.maxX, cover.maxX)
            let top = max(area.y, cover.y), foot = min(area.maxY, cover.maxY)
            guard left < right, top < foot else { return [area] }
            return [
                SplitRect(x: area.x, y: area.y, width: area.width, height: top - area.y),
                SplitRect(x: area.x, y: foot, width: area.width, height: area.maxY - foot),
                SplitRect(x: area.x, y: top, width: left - area.x, height: foot - top),
                SplitRect(x: right, y: top, width: area.maxX - right, height: foot - top),
            ].filter { $0.width > 0 && $0.height > 0 }
        }
    }

    /// A place for each cap, in the order they were given: the first one around its control that
    /// covers nothing, and where there is none, the one that covers the least. Another cap counts
    /// for far more than a word, and a word for more than the empty part of a neighbour.
    public static func place(_ caps: [Cap], in bounds: SplitRect, around ground: Ground = Ground()) -> [SplitRect] {
        let line = line(of: caps, in: bounds, clearOf: ground)
        return caps.reduce(into: []) { down, cap in
            down.append(spot(for: cap, onLine: line, in: bounds, clearOf: ground, and: down))
        }
    }

    /// The same, without the caps that have nowhere to stand but on something that is there to be
    /// read. What a control says matters more than its key, which hover help and the letters still
    /// tell. The numbers of a list all stand, because one missing would make the next one doubtful.
    public static func placeClear(_ caps: [Cap], in bounds: SplitRect, around ground: Ground) -> [SplitRect?] {
        var down: [SplitRect] = []
        let line = line(of: caps, in: bounds, clearOf: ground)
        return caps.map { cap in
            let spot = spot(for: cap, onLine: line, in: bounds, clearOf: ground, and: down)
            guard cap.style == .number || covered(spot, by: ground.words + down) <= cap.size.width * cap.size.height * grazing
            else { return nil }
            down.append(spot)
            return spot
        }
    }

    /// The place beside its row where the numbers of a list hide the least of all the rows together, so
    /// they stand in one line down its side however the rows differ.
    private static func line(of caps: [Cap], in bounds: SplitRect, clearOf ground: Ground) -> Int {
        let numbers = caps.filter { $0.style == .number }
        guard let first = numbers.first else { return 0 }
        let hidden = corners(first).indices.map { side in
            numbers.reduce(Double(side) * reluctance) { sum, cap in
                let corner = corners(cap)[side]
                let spot = SplitRect(x: corner.x, y: corner.y, width: cap.size.width, height: cap.size.height)
                return sum + covered(held(spot, in: bounds), by: ground.words)
            }
        }
        return hidden.indices.min { hidden[$0] < hidden[$1] } ?? 0
    }

    private static func spot(
        for cap: Cap, onLine line: Int, in bounds: SplitRect, clearOf ground: Ground, and down: [SplitRect]
    ) -> SplitRect {
        var best: (spot: SplitRect, cost: Double)?
        var corners = corners(cap)
        if cap.style == .number { corners.insert(corners.remove(at: line), at: 0) }
        let neighbours = ground.controls.filter { covered(cap.control, by: [$0]) == 0 }
        let step = cap.size.width * cap.size.height * reluctance
        for (rank, corner) in corners.enumerated() {
            let start = Double(rank) * step
            if let best, best.cost <= start { break }
            let spot = held(
                SplitRect(x: corner.x, y: corner.y, width: cap.size.width, height: cap.size.height), in: bounds)
            let cost = start + covered(spot, by: ground.words) + covered(spot, by: neighbours) * shyness
                + covered(spot, by: down) * apart
            if cost < best?.cost ?? .infinity { best = (spot, cost) }
        }
        return best?.spot ?? cap.control
    }

    /// How much of a cap may lie over the edge of words, as a share of it: the room around letters
    /// counts as theirs, so this much touches none of them.
    private static let grazing = 0.1
    /// How much of a cap may be covered before the next place along is tried, as a share of it.
    private static let reluctance = 0.002
    /// How much worse it is to cover another cap than to cover a word.
    private static let apart = 12.0
    /// How bad it is to lie on another control where it says nothing, as a share of covering a word. All
    /// of a cap on a neighbour is no worse than the most of it that may lie on words, so none is ever
    /// pushed onto words, and left out for it, to be clear of a neighbour.
    private static let shyness = grazing

    private static func corners(_ cap: Cap) -> [(x: Double, y: Double)] {
        let size = cap.size
        let control = cap.control
        let lean = size.height / 3
        let left = control.x - lean
        let right = control.maxX - size.width + lean
        let middle = control.midX - size.width / 2
        let top = control.y - lean
        let foot = control.maxY - size.height + lean
        let level = control.midY - size.height / 2
        let around = [
            (left, top), (right, top), (left, foot), (right, foot), (middle, foot), (middle, top), (middle, level),
            (control.x - size.width, level), (control.maxX, level), (middle, control.y - size.height),
            (middle, control.maxY),
        ]
        let within = (
            left: control.x + lean, right: control.maxX - size.width - lean, top: control.y + lean / 2,
            foot: control.maxY - size.height - lean / 2
        )
        switch cap.style {
        case .hint: return around
        case .number:
            return [
                (within.left, within.top), (within.left, level), (within.left, within.foot), (left, level), (left, top),
                (left, foot), (control.x - size.width, level),
            ]
        case .key:
            guard control.width > size.width * 4 else {
                return [(middle, foot), (middle, control.maxY), (middle, top), (right, foot), (left, foot)] + around
            }
            let isTall = control.height > size.height * 3
            return [(within.right, isTall ? within.foot : level), (within.right, isTall ? level : within.foot)]
                + stride(from: 0.9, through: 0.2, by: -0.1).map { (control.x + (control.width - size.width) * $0, level) }
                + [(within.right, within.top), (within.left, level), (middle, foot), (middle, control.maxY)] + around
        }
    }

    /// The same cap, moved just far enough to lie inside the window with all of its outline.
    private static func held(_ spot: SplitRect, in bounds: SplitRect) -> SplitRect {
        SplitRect(
            x: max(bounds.x + rim, min(spot.x, bounds.maxX - rim - spot.width)),
            y: max(bounds.y + rim, min(spot.y, bounds.maxY - rim - spot.height)), width: spot.width, height: spot.height)
    }

    /// How far a cap keeps off the window's edge, which would cut the line drawn around it.
    private static let rim = 1.0

    /// How much of a spot these others lie over.
    public static func covered(_ spot: SplitRect, by others: [SplitRect]) -> Double {
        others.reduce(0) { sum, other in
            sum + max(0, min(spot.maxX, other.maxX) - max(spot.x, other.x))
                * max(0, min(spot.maxY, other.maxY) - max(spot.y, other.y))
        }
    }
}
