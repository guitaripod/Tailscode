import Foundation

/// Where a key that moves the keyboard takes it among the controls of a window, told by where each of
/// them stands. They are given in the order Tab comes to them.
public enum KeySteps {
    public enum Way: Sendable, Equatable {
        case next
        case previous
        case first
        case last
        case up
        case down
        case left
        case right
    }

    /// - Parameter wraps: whether a step past the last one begins again at the other end, as it does in a
    ///   menu. Without it such a step leads nowhere, and the key can go on to mean something else.
    public static func step(_ way: Way, from here: Int?, among frames: [SplitRect], wraps: Bool = true) -> Int? {
        guard !frames.isEmpty else { return nil }
        let last = frames.count - 1
        guard let here, frames.indices.contains(here) else {
            return [.previous, .last, .up, .left].contains(way) ? last : 0
        }
        switch way {
        case .first: return 0
        case .last: return last
        case .next: return here < last ? here + 1 : wraps ? 0 : nil
        case .previous: return here > 0 ? here - 1 : wraps ? last : nil
        case .down, .up: return line(from: here, among: frames, down: way == .down) ?? (wraps ? (way == .down ? 0 : last) : nil)
        case .left, .right: return beside(here, among: frames, right: way == .right)
        }
    }

    /// The order Tab goes in where words lead straight to the next words, as they do in every form on a
    /// Mac, and pass over the controls between. Those come last, so that once round comes to everything.
    ///
    /// - Parameter words: for a control that is written in, the next one of its kind. Nothing for any
    ///   other, which leads to the one that stands next.
    public static func round(_ count: Int, words: (Int) -> Int?) -> [Int] {
        var order: [Int] = []
        var here = 0
        while here < count {
            order.append(here)
            here = max(here + 1, words(here) ?? 0)
        }
        let reached = Set(order)
        return order + (0..<max(0, count)).filter { !reached.contains($0) }
    }

    /// The order the parts of something are read in: line by line, and a tall part beside others before
    /// the ones that stand next to it.
    public static func reading(_ parts: [SplitRect]) -> [Int] {
        var left = parts.indices.sorted { (parts[$0].y, parts[$0].x, $0) < (parts[$1].y, parts[$1].x, $1) }
        var order: [Int] = []
        while let top = left.first {
            let bottom = parts[top].y + parts[top].height
            let line = left.filter { index in
                let part = parts[index]
                return index == top || min(bottom, part.y + part.height) - max(parts[top].y, part.y) > min(parts[top].height, part.height) / 2
            }.sorted { (parts[$0].x, parts[$0].y, $0) < (parts[$1].x, parts[$1].y, $1) }
            order += line
            left.removeAll { line.contains($0) }
        }
        return order
    }

    /// The nearest thing on the next line down or up.
    private static func line(from here: Int, among frames: [SplitRect], down: Bool) -> Int? {
        let from = frames[here]
        let beyond = frames.indices.filter { down ? frames[$0].midY > from.midY + sameLine : frames[$0].midY < from.midY - sameLine }
        guard let line = beyond.map({ frames[$0].midY }).min(by: { abs($0 - from.midY) < abs($1 - from.midY) }) else { return nil }
        return beyond.filter { abs(frames[$0].midY - line) <= sameLine }
            .min { abs(frames[$0].midX - from.midX) < abs(frames[$1].midX - from.midX) }
    }

    /// The nearest thing on the same line that way.
    private static func beside(_ here: Int, among frames: [SplitRect], right: Bool) -> Int? {
        let from = frames[here]
        return frames.indices.filter { index in
            index != here && abs(frames[index].midY - from.midY) <= max(sameLine, from.height / 2)
                && (right ? frames[index].midX > from.midX : frames[index].midX < from.midX)
        }.min { abs(frames[$0].midX - from.midX) < abs(frames[$1].midX - from.midX) }
    }

    /// How far apart two controls' middles may lie and still stand on one line.
    private static let sameLine = 10.0
}
