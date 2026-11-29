import Foundation

/// What a scroll does to the pointer's row. A list turned by the wheel carries its rows under a
/// pointer that is not moving, and a row that slides under it was never pointed at: believed, each
/// one became the hovered step, and the step's reading was built and its node lit and its leader
/// drawn for every row that passed, in the frames the scroll was asking for. A hover that arrives
/// from a surface while it is moving, or within ``rest`` of its last movement, is kept back, the
/// newest replacing the one before, and handed over once that surface has come to rest, when the
/// row under the pointer is the one the person stopped on.
///
/// The surfaces move apart: the list and the account each have a scroll of their own, and the
/// head moves only when the page they are all in does. A pointer on the head is believed while
/// the account eases to a step, because nothing under it moved.
///
/// A pure function of the timestamps the client passes, in the seconds of whatever monotonic
/// clock it draws from; nothing here reads a clock or starts a timer.
public struct NeuralScrollHover: Sendable, Equatable {
    /// A part of an open Megatron that a pointer can be over.
    public enum Surface: Sendable, Hashable, CaseIterable {
        case list
        case account
        case stage
    }

    /// How long after a surface last moved a hover from it is believed again.
    public static let rest: TimeInterval = 0.16

    private var movedAt: [Surface: Double] = [:]
    private var kept: Kept?

    private struct Kept: Sendable, Equatable {
        var id: String?
        var surface: Surface
    }

    public init() {}

    /// A surface moved under the pointer at `clock`: a notch of the wheel, a frame of a scroll
    /// easing to its place. Nil is the page every surface is in.
    public mutating func scrolled(_ surface: Surface?, at clock: Double) {
        if let surface {
            movedAt[surface] = clock
        } else {
            for each in Surface.allCases { movedAt[each] = clock }
        }
    }

    /// Whether a hover arriving from `surface` at `clock` is the scroll's doing.
    public func holds(_ surface: Surface, at clock: Double) -> Bool {
        guard let moved = movedAt[surface] else { return false }
        return clock - moved < Self.rest && clock >= moved
    }

    /// Whether anything of the Megatron is moving at `clock`.
    public func isMoving(at clock: Double) -> Bool {
        Surface.allCases.contains { holds($0, at: clock) }
    }

    /// Keeps back the hover a scroll of `surface` caused: `id`, or nil for the pointer over no
    /// step.
    public mutating func keep(_ id: String?, on surface: Surface) {
        kept = Kept(id: id, surface: surface)
    }

    /// Whether a hover was kept back and waits for its surface to rest.
    public var isKeeping: Bool { kept != nil }

    /// The hover that was kept back, handed over once and only when its surface has rested by
    /// `clock`. Nil is nothing to hand over; a nil `id` is the pointer over no step.
    public mutating func release(at clock: Double) -> (id: String?, surface: Surface)? {
        guard let held = kept, !holds(held.surface, at: clock) else { return nil }
        kept = nil
        return (held.id, held.surface)
    }
}
