import CAdw
import CGtkShim
import Foundation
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
                paint.insist(on: action)
                hub.rumble(.refuse)
            }
        }
        if !deeds.isEmpty, isShown { wake() }
    }

    func refuse(_ way: PadDirection) {
        paint.refuse(way)
        hub.rumble(.refuse, strength: 0.5)
    }

    private func stand(on name: PadName, isMove: Bool) {
        if isMove { hub.rumble(.tick) }
        guard let sight, let index = sight.index(name), let window else { return }
        let thing = sight.things[index]
        if isMove, let box = tailscode_pad_writing(window), box != thing.widget, sight.surface == window { gtk_window_set_focus(ptr(window), nil) }
        tailscode_pad_hover(thing.widget)
        desk?.padStands(on: thing, in: place)
        reveal(index, of: sight)
    }

    /// Scrolls whatever the thing is in until all of it is in sight, or its beginning when it is longer than
    /// the page.
    private func reveal(_ index: Int, of sight: PadSight) {
        let spot = sight.look.spots[index]
        var area = spot.area
        while let at = area {
            let place = sight.look.areas[at].frame
            for upAndDown in [true, false] {
                let page = PadPage(sight.scrollers[at], upAndDown)
                guard page.runs else { continue }
                let was = gliding(page), shift = was - page.at
                let near = (upAndDown ? spot.frame.y : spot.frame.x) - shift, long = upAndDown ? spot.frame.height : spot.frame.width
                let from = upAndDown ? place.y : place.x, room = upAndDown ? place.height : place.width
                let air = min(12, max(0, (room - long) / 2))
                var target = was
                if near < from + air || long > room - air * 2 {
                    target += near - from - air
                } else if near + long > from + room - air {
                    target += near + long - from - room + air
                }
                if abs(page.kept(target) - was) > 0.5 { glide(page, to: target) }
            }
            area = sight.look.areas[at].within
        }
    }

    private func turnPage(_ area: Int, _ way: PadDirection) {
        guard let sight, sight.scrollers.indices.contains(area) else { return }
        let page = PadPage(sight.scrollers[area], way.isVertical)
        glide(page, to: gliding(page) + page.seen * 0.55 * (way.isForward ? 1 : -1)) { [weak self] in
            guard let self, let sight = self.sight else { return }
            carryOut(flight.again(sight.look))
        }
    }

    private func turn(_ name: PadName, _ way: PadDirection) {
        guard let thing = sight?.thing(name) else { return }
        let step: Int32 = way.isForward ? 1 : -1
        let isTurned = thing.deed == TAILSCODE_PAD_WRITE ? tailscode_pad_move_caret(thing.widget, step, 0) : tailscode_pad_turn(thing.widget, step)
        if isTurned != 0 { hub.rumble(.tick) } else { refuse(way) }
    }

    private func begin(_ action: PadAction, on name: PadName?) {
        guard action == .press else {
            if action == .talk { desk?.padTalks(.begins, in: place) }
            return
        }
        paint.press(true)
        guard let thing = sight?.thing(name) else { return }
        tailscode_pad_light(thing.widget, 1)
        if thing.ground == .holdsItself { ColosseumDoor.shared?.view?.buttons.padDown(on: thing.widget) }
    }

    private func end(_ action: PadAction, on name: PadName?, _ ending: PadEnding) {
        guard action == .press else {
            if action == .talk { desk?.padTalks(.ends(ending), in: place) }
            return
        }
        paint.press(false)
        paint.fill(0)
        guard let thing = sight?.thing(name) else { return }
        tailscode_pad_light(thing.widget, 0)
        if thing.ground == .holdsItself { ColosseumDoor.shared?.view?.buttons.padUp(isCut: ending != .released) }
    }
}
