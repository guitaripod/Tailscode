import Foundation

/// Who a scroll belongs to on a page that holds scrollers of its own, for a toolkit that hands
/// every event to whatever is under the pointer: the page, or the open Megatron the pointer is
/// over. The page's window says when an event arrives, the Megatron says when the event passes
/// over it and when it comes back up with nothing inside having taken it, and a list or an
/// account under the pointer asks whether the event is its own.
///
/// One turn is one owner. A turn is a gesture with phases, from the fingers touching to their
/// lifting, or the notches of a wheel that come within `ScrollHandoff.wheelTurnGap` of each
/// other. Its first event decides: over a scroller that can move that way the turn is the
/// Megatron's, and anywhere else, or at the edge the event moves past, it is the page's. A turn
/// the Megatron owns ends at its edges, so a list wheeled to its end does not send the chat
/// moving; a turn the page owns stays the page's when a list slides under the pointer, so a chat
/// being read is not caught by whatever it carries past. A pointer that leaves the Megatron takes
/// the rest of the turn to the page.
///
/// A pure function of the calls and of the times the client passes, on any monotonic clock.
public struct ScrollTurn: Sendable, Equatable {
    public enum Owner: Sendable, Equatable {
        case inside
        case page
    }

    private var owner: Owner?
    private var found: Owner?
    private var lastAt: Double?
    private var phased = false

    public init() {}

    /// Who owns the turn as the event in hand found it, nil for an event that begins one.
    public var standing: Owner? { found }

    /// The page's window saw fingers begin a gesture at `clock`.
    public mutating func began(at clock: Double) {
        phased = true
        owner = nil
        found = nil
        lastAt = clock
    }

    /// The page's window saw an event that moves, before anything took it. Until a Megatron says
    /// otherwise the event is the page's.
    public mutating func arrived(at clock: Double) {
        if !phased, let last = lastAt, !(clock - last < ScrollHandoff.wheelTurnGap && clock >= last) {
            owner = nil
        }
        lastAt = clock
        found = owner
        owner = .page
    }

    /// The page's window saw the fingers lift at `clock`. What follows within the gap of a wheel's
    /// turn is still the same owner's, which is the glide a lifted gesture leaves.
    public mutating func ended(at clock: Double) {
        phased = false
        lastAt = clock
    }

    /// The event passes over an open Megatron on its way to what is under the pointer.
    public mutating func passedInside() {
        if found != .page { owner = .inside }
    }

    /// Whether the event is the scroller's that asks: one under the pointer, standing at
    /// `metrics`, for an event that would move it by `delta`. A turn the Megatron owns is its own
    /// even at the edge, where the event moves nothing; a turn the page owns is never taken.
    public mutating func claims(_ delta: Double, in metrics: ScrollHandoff.Metrics) -> Bool {
        switch found {
        case .page:
            return false
        case .inside:
            owner = .inside
            return true
        case nil:
            guard metrics.canMove(delta) else { return false }
            owner = .inside
            found = .inside
            return true
        }
    }

    /// The event came back up through the Megatron with nothing inside having taken it. Whether
    /// it stops there: it does when the turn is the Megatron's, and otherwise it goes on to the
    /// page, which owns the turn from here.
    public mutating func stopsInside() -> Bool {
        if found == .inside {
            owner = .inside
            return true
        }
        owner = .page
        return false
    }

    /// Forgets the turn in progress.
    public mutating func reset() {
        self = ScrollTurn()
    }
}
