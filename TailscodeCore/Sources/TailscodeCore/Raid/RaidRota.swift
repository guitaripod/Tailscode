import Foundation

/// Who is redrawn in which frame. The faces, the glow round the boss and its shadow are soft or small, and nobody
/// sees them being a few thousandths of a second old, so on a fast screen they take turns, no frame having all of
/// them to draw. On one that is no faster than they have to be, each is drawn in every frame.
struct RaidRota {
    /// What a frame draws anew of the boss, beside the boss itself.
    struct Duty: Equatable {
        var glow: Bool
        var shadow: Bool
    }

    /// The longest any of them is kept while frames come faster than that, in seconds.
    static let turn = 1.0 / 76

    private var glow = -9.0
    private var shadow = -9.0
    private var last = -9.0

    /// `isBusy` is whether the frame of `time` has the faces to draw; `isNew` whether there is nothing to keep.
    mutating func take(at time: Double, isBusy: Bool, isNew: Bool) -> Duty {
        let step = time - last, isSlow = isNew || step < 0 || step >= Self.turn
        last = time
        guard !isSlow else {
            (glow, shadow) = (time, time)
            return Duty(glow: true, shadow: true)
        }
        var duty = Duty(glow: time - glow >= Self.turn, shadow: time - shadow >= Self.turn)
        if duty.glow, isBusy, time - glow < 2 * Self.turn { duty.glow = false }
        if duty.glow, duty.shadow, time - shadow < 2 * Self.turn { duty.shadow = false }
        if duty.glow { glow = time }
        if duty.shadow { shadow = time }
        return duty
    }
}
