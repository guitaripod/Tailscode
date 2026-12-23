import Foundation

/// Where the ring is, kept as what it stands on and not as a place on the screen: the app goes on drawing
/// under it, so a row moves, is made again or goes, and the ring stays with it or goes to what is nearest.
public struct PadFocus<Name: Hashable & Sendable>: Sendable {
    public private(set) var name: Name?
    /// Where that was when it was last looked at.
    public private(set) var frame: SplitRect?
    /// The part of the page it scrolls in, as that stood on the surface.
    private var page: SplitRect?
    private var eye: (x: Double, y: Double)?
    private var came: (from: Name, way: PadDirection)?

    public init() {}

    public enum Move: Equatable, Sendable {
        case to(Int)
        /// This area has to be scrolled that way, and the move made again once it has been.
        case scroll(Int)
        case nowhere
    }

    /// Follows what the ring stands on to where it is now. What has gone gives the ring to what has taken its
    /// place, as a row does that a list has drawn anew, or to the nearest thing of all that are left, those
    /// that scroll with it first: a page that is pushed on under the ring keeps it. Its place in the list, or nothing when there is nothing to stand on.
    @discardableResult
    public mutating func follow(_ names: [Name], in space: PadSpace) -> Int? {
        guard let name else { return nil }
        if let at = names.firstIndex(of: name) {
            settle(on: at, names, space, keepsEye: true)
            return at
        }
        guard let frame, let nearest = space.first(like: frame) ?? space.first(near: eye ?? (frame.midX, frame.midY), on: page) else {
            clear()
            return nil
        }
        settle(on: nearest, names, space, keepsEye: false)
        came = nil
        return nearest
    }

    /// Goes one thing further that way. A push the other way goes back to where the ring came from, which the
    /// shortest way back is not always. With nothing stood on yet it comes to `home`, or to what is read first.
    public mutating func move(
        _ way: PadDirection, among names: [Name], in space: PadSpace, home: Int? = nil, isFresh: Bool = true
    ) -> Move {
        guard !names.isEmpty else { return .nowhere }
        guard let here = follow(names, in: space) else {
            guard let start = home ?? space.first() else { return .nowhere }
            stand(on: start, names, space)
            return .to(start)
        }
        if let came, came.way == way.opposite, let back = names.firstIndex(of: came.from), back != here {
            self.came = (names[here], way)
            settle(on: back, names, space, keepsEye: true, moving: way)
            return .to(back)
        }
        switch space.step(way, from: here, eye: eye, isFresh: isFresh) {
        case .spot(let next):
            guard next != here else { return .nowhere }
            came = (names[here], way)
            settle(on: next, names, space, keepsEye: true, moving: way)
            return .to(next)
        case .scroll(let area): return .scroll(area)
        case .nowhere: return .nowhere
        }
    }

    /// Puts the ring on something itself.
    public mutating func stand(on index: Int, _ names: [Name], _ space: PadSpace) {
        guard names.indices.contains(index) else { return }
        came = nil
        settle(on: index, names, space, keepsEye: false)
    }

    public mutating func clear() {
        name = nil
        frame = nil
        page = nil
        eye = nil
        came = nil
    }

    /// Where the person looks stays in its column while the ring goes up and down, and in its line while it
    /// goes across, as far as what it stands on reaches.
    private mutating func settle(on index: Int, _ names: [Name], _ space: PadSpace, keepsEye: Bool, moving: PadDirection? = nil) {
        guard space.spots.indices.contains(index) else { return }
        let to = space.spots[index].frame
        let old = frame
        name = names[index]
        frame = to
        page = space.spots[index].area.flatMap { space.areas.indices.contains($0) ? space.areas[$0].frame : nil }
        guard keepsEye, let eye, let old else {
            self.eye = (to.midX, to.midY)
            return
        }
        if let moving {
            self.eye = moving.isVertical ? (kept(eye.x, to.x, to.maxX), to.midY) : (to.midX, kept(eye.y, to.y, to.maxY))
        } else {
            self.eye = (eye.x + to.x - old.x, eye.y + to.y - old.y)
        }
    }

    private func kept(_ value: Double, _ low: Double, _ high: Double) -> Double { min(max(value, low), max(low, high)) }
}
