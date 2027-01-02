import QuartzCore

extension CAAnimation {
    /// Takes the rests out of motion that never ends, so that it stays on the beat of everything else that moves.
    ///
    /// Where a keyframe is the same as the one before it, a heartbeat between two knocks or a spark between two flashes,
    /// the render server stops drawing and begins again when the value next changes, counting its frames from that moment
    /// rather than from the beat all the others keep. Two or three such marks at thirty frames a second then have the
    /// whole screen put together fifty-five times, with every blur and every pane of glass on it. A value that is never
    /// quite the same twice is never let go of: the difference is far below what a display shows, and below nothing for
    /// what is out of sight, which so stays undrawn.
    func neverRest() {
        if let group = self as? CAAnimationGroup, let parts = group.animations {
            parts.forEach { $0.neverRest() }
            group.animations = parts
        }
        guard let frames = self as? CAKeyframeAnimation, let kept = frames.values, kept.count > 1 else { return }
        let values = kept.compactMap { ($0 as? NSNumber)?.doubleValue }
        guard values.count == kept.count else { return }
        frames.values = values.dropFirst().reduce(into: [values[0]]) { restless, value in
            restless.append(value == restless[restless.count - 1] ? value - Self.stir : value)
        }
    }

    private static var stir: Double { 0.0002 }
}
