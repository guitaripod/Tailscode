import TailscodeCore
import UIKit

/// A finger on the row: what it holds up, what it takes by resting on a key, and what it takes back by leaving.
extension PowerDeckView {
    /// What a finger has done since it came down.
    struct Finger {
        /// The level it found picked, or none where the server decides.
        let found: String?
        /// The level about to be taken from under it.
        var rest: DispatchWorkItem?
        /// The key whose level it asked for and nobody gave.
        var refused: Int?
    }

    /// Lifts the agent over the key at `index` in the form it takes there, whose level is in force once the
    /// finger has rested on it.
    func hold(_ index: Int) {
        guard layout != nil, let content else { return }
        if EffortRail.ticks(from: held ?? stands, to: index) { Theme.Haptics.notch() }
        let isLifted = held == nil, isFirst = finger == nil
        if isFirst { finger = Finger(found: content.effort) }
        held = index
        journeys += 1
        if isLifted {
            for cap in caps { cap.stand(lit: false, by: { DeckMotion.ease(0.12) }) }
            perch.isHidden = false
            sharpen(isUp: true)
        }
        inflate(over: index)
        wear(index)
        let place = perch.layer.seen("position"), size = perch.layer.seen("transform")
        callOff()
        for name in ["land", "quake", "rock", "surge", "leave"] { perch.layer.removeAnimation(forKey: name) }
        perch.layer.opacity = 1
        perch.layer.bring("position", to: NSValue(cgPoint: aloft(index)), from: place, by: DeckMotion.pop)
        perch.layer.bring("transform", to: NSValue(caTransform3D: CATransform3DIdentity), from: size, by: DeckMotion.pop)
        lights.forEach { $0.still() }
        shine(from: index, over: 0.2)
        rest(on: index, isFirst: isFirst)
    }

    /// Has the balloon stand over the key at `index`, blown out of it or gone there from another.
    func inflate(over index: Int) {
        guard let layout, let deck = content?.deck else { return }
        balloon.open(
            over: layout.keys[index].box, body: layout.balloon(index).box, says: deck.keys[index], light: glow(index),
            round: CGFloat(layout.build.keyCorner))
    }

    /// Has the level at `index` taken once the finger has stayed on its key for as long as that needs.
    private func rest(on index: Int, isFirst: Bool) {
        finger?.rest?.cancel()
        guard index != content?.deck.lit else { return }
        let rest = DispatchWorkItem { [weak self] in
            guard let self, self.held == index, index != self.content?.deck.lit else { return }
            self.ask(for: index)
        }
        finger?.rest = rest
        DispatchQueue.main.asyncAfter(deadline: .now() + PowerDeck.rest(isFirst: isFirst) / TransformationStage.pace, execute: rest)
    }

    /// Asks for the level at `index`, and lets the agent be where it is when nobody gave it.
    private func ask(for index: Int, from leap: Leap = .balloon) {
        guard let deck = content?.deck else { return }
        ask(for: deck.keys[index].level, from: leap)
        if content?.deck.lit != index { finger?.refused = index }
    }

    private func ask(for level: String?, from leap: Leap) {
        asked = leap
        onPick?(level)
        guard asked != nil else { return }
        isOwed = true
        walk()
    }

    /// A key picked without a finger on it, by a screen reader: nothing is held up, and the agent goes there
    /// from the key it is on.
    func pick(_ index: Int) {
        guard isEnabled, held == nil, let content, index != content.deck.lit else { return }
        ask(for: index, from: .row)
        onRest?(content.effort)
    }

    /// Lets go of the key under the finger. A tap was too short for its level to be taken and has it taken now,
    /// the agent coming down with the blow.
    func release() {
        finger?.rest?.cancel()
        defer { finger = nil }
        guard let index = held, let deck = content?.deck, let finger else { return }
        held = nil
        if index != deck.lit, index != finger.refused { ask(for: index) } else { alight() }
        onRest?(finger.found)
    }

    /// Takes back whatever the finger took since it came down, for one that has left the row.
    func takeBack() {
        finger?.rest?.cancel()
        held = nil
        guard let finger, let content, content.effort != finger.found else { return alight() }
        callOff()
        ask(for: finger.found, from: .balloon)
    }

    /// Comes down on the key of the level in force, together with its blow where that has yet to land.
    private func alight() {
        guard let deck = content?.deck, let to = deck.lit else { return leave(from: .balloon) }
        let wait = max(0, lands - CACurrentMediaTime()) * TransformationStage.pace
        strike(to, press: .step(to: deck.keys[to].tier, lands: wait), from: .balloon, isStruck: wait > 0)
    }

    /// Goes from the row, where no level is in force: back into the balloon's key with it, or from where it stands.
    func leave(from leap: Leap) {
        stands = nil
        guard leap == .balloon, balloon.isOpen, let layout, !UIAccessibility.isReduceMotionEnabled else { return settle() }
        journeys += 1
        let mine = journeys, over = 0.12, key = layout.key(at: Double(perch.layer.position.x), held: nil) ?? 0
        balloon.close(into: layout.keys[key].box, corner: CGFloat(layout.build.keyCorner), over: over, after: 0)
        shine(from: nil, over: over)
        perch.layer.bring("opacity", to: Float(0), by: DeckMotion.ease(over, DeckMotion.falling))
        DispatchQueue.main.asyncAfter(deadline: .now() + (over + 0.05) / TransformationStage.pace) { [weak self] in
            guard let self, self.journeys == mine else { return }
            self.settle()
        }
    }
}
