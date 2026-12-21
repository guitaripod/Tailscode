import Foundation

/// The agent lifted out of a chat's title while it transforms: a face a few times the title's
/// springs out past its size to stand over the chat, holds there through the whole show, and flies
/// home gathering speed as the form settles, while the new form's name is slammed in under it on
/// the blow. Every client draws it from these curves, so a face lifts the same on every desk.
public enum FaceLift {
    /// How long the face takes to spring out of the title, and to fly back into it at the end.
    public static let out = 0.3, back = 0.34

    /// The side the lifted face is drawn at over a chat `width` by `height` points: about a quarter
    /// of the smaller of the two, never under 84 nor over 120, so the show it throws round itself
    /// still leaves the chat in view.
    public static func side(width: Double, height: Double) -> Double {
        min(120, max(84, (min(width, height) * 0.26).rounded()))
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

    /// How the form's name stands `time` seconds into a show of `duration` that lands at `impact`:
    /// unseen until the blow, slammed in too big and settling to its size, held while the form
    /// blazes and gone as the face flies home.
    public static func shout(at time: Double, impact: Double, duration: Double) -> (alpha: Double, scale: Double) {
        let since = time - impact
        let leaving = time - (duration - back)
        let alpha = since < 0 ? 0 : min(1, since / 0.05) * (1 - min(1, max(0, leaving / 0.14)))
        let scale: Double
        if since < 0 {
            scale = 1.8
        } else if since < 0.12 {
            scale = 1.8 - 0.86 * pow(since / 0.12, 2)
        } else {
            scale = 0.94 + 0.06 * min(1, (since - 0.12) / 0.08)
        }
        return (alpha, scale)
    }
}
