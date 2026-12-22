import AppKit
import TailscodeCore

extension PadDriver {
    /// Does what a hand on the pad came to, one thing after the other.
    func carryOut(_ deeds: [PadDeed<PadName>]) {
        for deed in deeds {
            switch deed {
            case .stand(let name, let isMove): stand(on: name, isMove: isMove)
            case .scroll(let area, let way): turnPage(area, way)
            case .refuse(let way): refuse(way)
            case .turn(let name, let way): turn(name, way)
            case .run(let action, let name): run(action, on: name)
            case .begin(let action, let name): begin(action, on: name)
            case .end(let action, let name, let ending): end(action, on: name, ending)
            case .tooShort(let action, _):
                insist(on: action)
                hub.rumble(.refuse)
            }
        }
    }

    func refuse(_ way: PadDirection) {
        overlay?.ring.refuse(way)
        hub.rumble(.refuse, strength: 0.5)
    }

    private func stand(on name: PadName, isMove: Bool) {
        if isMove { hub.rumble(.tick) }
        guard let window, let index = sight.index(name) else { return }
        let thing = sight.things[index]
        if isMove, let box = window.padWriting, box !== thing.view { window.makeFirstResponder(nil) }
        desk?.padStands(on: thing, in: place)
        reveal(index)
    }

    /// Scrolls whatever the thing is in until all of it is in sight, or its beginning when it is longer than
    /// the page.
    private func reveal(_ index: Int) {
        let spot = sight.look.spots[index]
        var area = spot.area
        while let at = area, sight.areas.indices.contains(at) {
            let view = sight.areas[at], place = sight.look.areas[at].frame
            let was = gliding(view), now = view.padAt
            var target = was
            if view.padRuns(true) { target.y += Self.shift(spot.frame.y - (was.y - now.y), spot.frame.height, into: place.y, place.height) }
            if view.padRuns(false) { target.x += Self.shift(spot.frame.x - (was.x - now.x), spot.frame.width, into: place.x, place.width) }
            let kept = view.padKept(target)
            if abs(kept.x - was.x) > 0.5 || abs(kept.y - was.y) > 0.5 { glide(view, to: kept) }
            area = sight.look.areas[at].within
        }
    }

    /// How far a page has to go for something on it to be in sight.
    private static func shift(_ near: Double, _ long: Double, into from: Double, _ room: Double) -> Double {
        let air = min(12, max(0, (room - long) / 2))
        if near < from + air || long > room - air * 2 { return near - from - air }
        return near + long > from + room - air ? near + long - from - room + air : 0
    }

    private func turnPage(_ area: Int, _ way: PadDirection) {
        guard sight.areas.indices.contains(area) else { return }
        let view = sight.areas[area], seen = view.contentView.bounds.size
        var target = gliding(view)
        let far = 0.55 * (way.isForward ? 1.0 : -1.0)
        if way.isVertical { target.y += seen.height * far } else { target.x += seen.width * far }
        glide(view, to: target) { [weak self] in
            guard let self else { return }
            carryOut(flight.again(sight.look))
        }
    }

    private func turn(_ name: PadName, _ way: PadDirection) {
        guard let thing = sight.thing(name) else { return }
        switch thing.kind {
        case .turn(let control): if PadPresser.turn(control, way) { hub.rumble(.tick) } else { refuse(way) }
        case .text:
            guard let text = window?.firstResponder as? NSTextView else { return }
            if way.isForward { text.moveRight(nil) } else { text.moveLeft(nil) }
        default: break
        }
    }

    private func begin(_ action: PadAction, on name: PadName?) {
        guard action == .press else {
            if action == .talk { desk?.padTalks(.begins) }
            return
        }
        overlay?.ring.press(true)
        if let button = sight.thing(name)?.view as? ColosseumButton, button.padGround == .holdsItself { button.padDown() }
    }

    private func end(_ action: PadAction, on name: PadName?, _ ending: PadEnding) {
        guard action == .press else {
            if action == .talk { desk?.padTalks(.ends(ending)) }
            return
        }
        overlay?.ring.press(false)
        overlay?.ring.fill(0)
        if let button = sight.thing(name)?.view as? ColosseumButton, button.padGround == .holdsItself { button.padUp(isCut: ending != .released) }
    }
}
