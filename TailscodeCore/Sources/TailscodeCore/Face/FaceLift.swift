import Foundation

/// The agent lifted out of a chat's title while it transforms: a face a few times the title's
/// springs out past its size to stand over the chat, holds there through the whole show, and flies
/// home gathering speed as the tier settles in, while the new tier's name is called out under it on
/// the blow. Every client draws it from these curves, so a face lifts the same on every desk, and
/// from the journey they make (`FaceJourney`).
public enum FaceLift {
    /// How long the face takes to spring out of the title, and to fly back into it at the end.
    public static let out = 0.3, back = 0.34

    /// How far past its square the lifted face is painted, as a share of it: further than a face
    /// standing anywhere else, since a show turned up throws its light wider than any light at rest,
    /// and nothing of it may be cut off flat.
    public static let bleed = 0.4

    /// The share of its square past which the lifted face's light begins to bend back: where every
    /// other face's does as a show was drawn, and out toward `bleed` when it is turned up past that.
    public static func room(wear: PowerWear = Power.current.wear(.send)) -> Double {
        0.24 + (bleed - 0.24) * min(1, max(0, wear.strength - 1))
    }

    /// How much of that is kept clear of the title above it and the name below it, as a share of its
    /// square.
    public static let margin = 0.24

    /// The side the lifted face is drawn at over a chat `width` by `height` points: about a quarter
    /// of the smaller of the two, never under 84 nor over 120, so the show it throws round itself
    /// still leaves the chat in view; larger or smaller with how strongly `wear` shows, and never
    /// more than the chat has room for. In a chat that `begins` with it there is nothing yet to keep
    /// in view, and it stands a quarter larger.
    public static func side(
        width: Double, height: Double, begins: Bool = false, wear: PowerWear = Power.current.wear(.send)
    ) -> Double {
        let drawn = min(120, max(84, (min(width, height) * 0.26).rounded()))
        let side = begins ? (drawn * 1.25).rounded() : drawn
        guard wear.strength != 1 else { return side }
        return min(side * PowerStrength.weight(wear.strength), max(84, min(width, height) * 0.42)).rounded()
    }

    /// How far from the title toward its spot the face stands `time` seconds into a show of
    /// `duration`, and its scale against the lifted size, starting from `shrunk`, the title's:
    /// out fast and past its size, settling, held, then home, quickening as it goes in.
    public static func flight(at time: Double, duration: Double, shrunk: Double) -> (share: Double, scale: Double) {
        if time < out {
            let share = 1 - pow(1 - time / out, 3)
            guard time >= 0.2 else { return (share, shrunk + (1.14 - shrunk) * (1 - pow(1 - time / 0.2, 2))) }
            return (share, 1.14 - 0.18 * sin(.pi / 2 * min(1, (time - 0.2) / 0.1)))
        }
        if time < 0.38 { return (1, 0.96 + 0.04 * (time - out) / 0.08) }
        if time < duration - back { return (1, 1) }
        let k = min(1, (time - (duration - back)) / back)
        let ease = k * k * k
        return (1 - ease, 1 + (shrunk - 1) * ease)
    }

    /// How the tier's name stands `time` seconds into `move`: unseen until the blow, called out as
    /// the show's style calls one, held while the tier blazes and gone as the face sets off home,
    /// `flight` seconds before the end.
    public static func shout(
        at time: Double, move: PowerMoment, flight: Double = back, wear: PowerWear = Power.current.wear(.send)
    ) -> (alpha: Double, scale: Double) {
        let called = wear.style.show.shout(since: time - move.impact)
        let leaving = time - (move.duration - flight)
        return (called.alpha * (1 - min(1, max(0, leaving / 0.14))), called.scale)
    }

    /// The same as `count` frames spread evenly over the move, for a client that hands the whole of it
    /// to its compositor, with one more on the blow itself so a name never fades in ahead of it.
    public static func shouted(
        over move: PowerMoment, flight: Double = back, frames count: Int = 120,
        wear: PowerWear = Power.current.wear(.send)
    ) -> [(time: Double, alpha: Double, scale: Double)] {
        let even = (0...count).map { move.duration * Double($0) / Double(count) }
        return (even + [move.impact - 1e-4, move.impact]).sorted().map { time in
            let stands = shout(at: time, move: move, flight: flight, wear: wear)
            return (time, stands.alpha, stands.scale)
        }
    }
}
