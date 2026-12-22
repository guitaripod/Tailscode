import TailscodeCore
import UIKit

extension PadDriver {
    /// Does what a hand on the pad came to, one thing after the other.
    func carryOut(_ deeds: [PadDeed<PadName>]) {
        for deed in deeds {
            switch deed {
            case .stand(let name, let isMove): stand(on: name, isMove: isMove)
            case .scroll(let area, let way): turnPage(area, way)
            case .refuse(let way):
                ring.refuse(way)
                hub.rumble(.refuse, strength: 0.5)
            case .turn(let name, let way): turn(name, way)
            case .run(let action, let name): run(action, on: name)
            case .begin(let action, let name): begin(action, on: name)
            case .end(let action, let name, let ending): end(action, on: name, ending)
            case .tooShort(let action, _):
                hints.insist(on: action)
                hub.rumble(.refuse)
            }
        }
    }

    private func stand(on name: PadName, isMove: Bool) {
        if isMove { hub.rumble(.tick) }
        guard let index = sight.look.names.firstIndex(of: name) else { return }
        reveal(index)
    }

    /// Scrolls whatever the thing is in until all of it is in sight, or its beginning when it is longer than
    /// the page.
    private func reveal(_ index: Int) {
        let spot = sight.look.spots[index]
        var area = spot.area
        while let at = area, sight.areas.indices.contains(at) {
            let view = sight.areas[at], place = sight.look.areas[at].frame
            var target = gliding(view)
            let shift = CGPoint(x: target.x - view.contentOffset.x, y: target.y - view.contentOffset.y)
            let top = spot.frame.y - Double(shift.y), left = spot.frame.x - Double(shift.x)
            let air = Double(Theme.Spacing.m), foot = air
            if view.padRuns(true) {
                if top < place.y + air || spot.frame.height > place.height - air - foot {
                    target.y += CGFloat(top - place.y - air)
                } else if top + spot.frame.height > place.maxY - foot {
                    target.y += CGFloat(top + spot.frame.height - place.maxY + foot)
                }
            }
            if view.padRuns(false) {
                if left < place.x + air {
                    target.x += CGFloat(left - place.x - air)
                } else if left + spot.frame.width > place.maxX - air {
                    target.x += CGFloat(left + spot.frame.width - place.maxX + air)
                }
            }
            if target != gliding(view) { glide(view, to: target) }
            area = sight.look.areas[at].within
        }
    }

    /// Puts the ring on the first thing in this view, such as the box the words went into.
    private func stand(on view: UIView?) {
        guard let view, let thing = sight.things.first(where: { $0.view.isDescendant(of: view) }) else { return }
        flight.stand(on: thing.name, sight.look)
    }

    private func turnPage(_ area: Int, _ way: PadDirection) {
        guard sight.areas.indices.contains(area) else { return }
        let view = sight.areas[area]
        let share: CGFloat = 0.55
        var target = gliding(view)
        switch way {
        case .up: target.y -= view.bounds.height * share
        case .down: target.y += view.bounds.height * share
        case .left: target.x -= view.bounds.width * share
        case .right: target.x += view.bounds.width * share
        }
        glide(view, to: target) { [weak self] in
            guard let self else { return }
            carryOut(flight.again(sight.look))
        }
    }

    private func turn(_ name: PadName, _ way: PadDirection) {
        guard let thing = sight.thing(name) else { return }
        if case .text(let text) = thing.kind { return moveCaret(in: text, way) }
        if PadPresser.turn(thing, way) { hub.rumble(.tick) } else { ring.refuse(way) }
    }

    private func moveCaret(in text: UITextView, _ way: PadDirection) {
        guard let caret = text.selectedTextRange?.start, let next = text.position(from: caret, offset: way == .right ? 1 : -1) else { return }
        text.selectedTextRange = text.textRange(from: next, to: next)
    }

    private func begin(_ action: PadAction, on name: PadName?) {
        guard action == .press else {
            hosts.first { $0.padCan.contains(action) }?.padBegin(action)
            return
        }
        ring.press(true)
        guard let thing = sight.thing(name), thing.view.padGround == .holdsItself, case .control(let control) = thing.kind else { return }
        control.sendActions(for: .touchDown)
    }

    private func end(_ action: PadAction, on name: PadName?, _ ending: PadEnding) {
        guard action == .press else {
            guard let host = hosts.first(where: { $0.padCan.contains(action) }) else { return }
            host.padEnd(action, ending)
            if action == .talk { stand(on: host.padFloor) }
            return
        }
        ring.press(false)
        ring.fill(0)
        guard let thing = sight.thing(name), thing.view.padGround == .holdsItself, case .control(let control) = thing.kind else { return }
        control.sendActions(for: ending == .released ? .touchUpInside : .touchCancel)
    }
}
