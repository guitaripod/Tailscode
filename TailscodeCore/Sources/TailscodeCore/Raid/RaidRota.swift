import Foundation

/// Who is redrawn in which frame. The faces, the glow round the boss and its shadow are soft or small, and nobody
/// sees them being a few thousandths of a second old, so on a fast screen they take turns, no frame having all of
/// them to draw. On one that is no faster than they have to be, each is drawn in every frame.
struct RaidRota {
    /// What a frame draws anew of the boss, beside the boss itself.
    struct Duty: Equatable {
        var glow: Bool
        var shadow: Bool
        /// The boss itself, whose last picture stays where this is false.
        var boss = true
    }

    /// The longest any of them is kept while frames come faster than that, in seconds.
    static let turn = 1.0 / 76

    private var glow = -9.0
    private var shadow = -9.0
    private var last = -9.0
    private var boss = -9.0

    /// In a small window: how long what glows of the boss and its shadow are kept, and the boss while faces are drawn.
    private static let kept = 0.13
    private static let stood = 0.06

    /// `isBusy` is whether the frame of `time` has the faces to draw; `isNew` whether there is nothing to keep;
    /// `isGlimpse` whether it is a small window, where all of them take turns however far apart the frames are.
    mutating func take(at time: Double, isBusy: Bool, isNew: Bool, isGlimpse: Bool = false) -> Duty {
        if isGlimpse, !isNew, time >= last {
            last = time
            var duty = Duty(glow: false, shadow: false, boss: !isBusy || time - boss >= Self.stood)
            if min(glow, shadow) <= time - Self.kept {
                duty.glow = glow <= shadow
                duty.shadow = !duty.glow
            }
            if duty.boss { boss = time }
            if duty.glow { glow = time }
            if duty.shadow { shadow = time }
            return duty
        }
        let step = time - last, isSlow = isNew || step < 0 || step >= Self.turn
        last = time
        guard !isSlow else {
            (glow, shadow, boss) = (time, time, time)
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
