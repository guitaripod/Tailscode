import TailscodeCore
import UIKit

extension PadDriver {
    /// The screens that have a say, the one the ring is on first.
    var hosts: [any PadHost] {
        guard sight.cover == nil else { return [] }
        var found: [any PadHost] = []
        if let thing = sight.thing(flight.name), let near = host(over: thing.view) { found.append(near) }
        for leaf in PadScreens.leaves(of: sight.front).reversed() {
            if let host = leaf as? any PadHost, !found.contains(where: { $0 === host }) { found.append(host) }
        }
        return found
    }

    /// What answers wherever the person is.
    var app: (any PadApp)? { window?.windowScene?.delegate as? any PadApp }

    /// The moment as the pilot has to know it.
    func scene() -> PadScene {
        let thing = sight.thing(flight.name)
        let hosts = hosts
        let own = hosts.first?.padContext
        var context: PadContext = own ?? (sight.isSheet ? .sheet : .list)
        let isOnDraft = thing.map { thing in hosts.contains { $0.padDraft.map(thing.view.isDescendant(of:)) ?? false } } ?? false
        if sight.writing != nil || isOnDraft {
            context = own == .terminal ? .terminal : .writing
        } else if thing?.asker != nil {
            context = .asking
        }
        var can = hosts.reduce(into: app?.padCan ?? []) { $0.formUnion($1.padCan) }
        can.formUnion([.help])
        if canGoBack { can.insert(.back) }
        if let thing, PadPresser.hasMenu(thing) { can.insert(.itemMenu) }
        if thing?.asker != nil { can.insert(.deny) } else if context != .colosseum, context != .raid { can.remove(.deny) }
        if sight.page(of: flight.name) != nil { can.formUnion([.pageUp, .pageDown]) }
        if !can.contains(.next), heads(of: flight.name) != nil { can.formUnion([.previous, .next]) }
        if PadScreens.leaves(of: sight.front).count > 1 { can.insert(.nextPane) }
        if sight.writing?.hasText == true { can.insert(.erase) }
        var words: [PadAction: String] = [:]
        if let thing, thing.view.padGround != .plain, let said = Self.words(of: thing) { words[.press] = said }
        if let thing, case .text = thing.kind, sight.writing == nil { words[.press] = PadAction.write.hint(in: context) }
        let isInBox = thing.map { thing in sight.writing.map { $0 === thing.view || $0.isDescendant(of: thing.view) } ?? false } ?? false
        return PadScene(context, ground: isInBox ? .nothing : thing.map(\.view.padGround) ?? .nothing, can: can, words: words)
    }

    fileprivate static func words(of thing: PadThing) -> String? {
        guard case .control(let control) = thing.kind else { return nil }
        let said = (control as? UIButton)?.configuration?.title ?? (control as? UIButton)?.currentTitle ?? control.accessibilityLabel
        return said.flatMap { $0.isEmpty || $0.count > 24 ? nil : $0 }
    }

    func run(_ action: PadAction, on name: PadName?) {
        let thing = sight.thing(name)
        switch action {
        case .press: press(thing)
        case .back: goBack()
        case .itemMenu:
            guard let thing, let menu = PadPresser.menu(of: thing) else { return }
            show(menu, at: thing)
        case .deny where thing?.asker != nil: thing?.asker?.padDeny()
        case .pageUp, .pageDown: turnPage(action == .pageDown ? .down : .up)
        case .nextPane: goToNextPane()
        case .erase: eraseWord()
        case .help: showHelp()
        case .previous, .next:
            if !answered(action) { goToPart(action == .next ? .down : .up) }
        default: _ = answered(action)
        }
    }

    @discardableResult
    private func answered(_ action: PadAction) -> Bool {
        for host in hosts where host.padCan.contains(action) && host.padRun(action) {
            hub.rumble(.press)
            return true
        }
        guard let app, app.padCan.contains(action), app.padRun(action) else { return false }
        hub.rumble(.press)
        return true
    }

    private func press(_ thing: PadThing?) {
        guard let thing else { return }
        hub.rumble(thing.view.padGround == .held ? .settled : .press)
        ring.press(true)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.09) { [weak ring] in ring?.press(false) }
        switch PadPresser.press(thing, in: sight) {
        case .done: break
        case .menu(let menu): show(menu, at: thing)
        case .nothing:
            guard let menu = PadPresser.menu(of: thing) else { return }
            show(menu, at: thing)
        }
    }

    private func show(_ menu: UIMenu, at thing: PadThing) {
        guard let window, let front = sight.front else { return }
        hub.rumble(.press)
        PadMenuViewController.present(menu, from: front, at: thing.frame(in: window), sender: thing.view)
    }

    private func showHelp() {
        guard let window, let front = sight.front, !(front is PadMenuViewController) else { return }
        let taken = hub.taken.buttons
        let rows = PadHint.all(for: moment, map: flight.pilot.map, taken: taken)
        PadMenuViewController.presentHelp(rows, on: hub.pad?.kind ?? .generic, from: front, in: window)
    }

    /// Where the parts of a list begin, for one that has parts.
    private func heads(of name: PadName?) -> (UICollectionView, [Double])? {
        guard let list = sight.page(of: name) as? UICollectionView, list.numberOfSections > 1 else { return nil }
        let heads = (0..<list.numberOfSections).compactMap { section -> Double? in
            guard list.numberOfItems(inSection: section) > 0 else { return nil }
            return list.layoutAttributesForItem(at: IndexPath(item: 0, section: section)).map { Double($0.frame.minY) }
        }
        return heads.count > 1 ? (list, heads) : nil
    }

    private func goToPart(_ way: PadDirection) {
        guard let window, let (list, heads) = heads(of: flight.name) else { return }
        let here = sight.thing(flight.name).map { list.convert($0.frame(in: window), from: window).minY } ?? list.contentOffset.y
        guard let head = PadSpace.part(way, from: Double(here), heads: heads) else {
            ring.refuse(way)
            hub.rumble(.refuse, strength: 0.5)
            return
        }
        let target = CGPoint(x: list.contentOffset.x, y: CGFloat(head) - list.padInset.top - 44)
        let across = sight.thing(flight.name).map { $0.frame(in: window).minX + 24 } ?? 60
        glide(list, to: target) { [weak self, weak list] in
            guard let self, let list, let window = self.window else { return }
            let point = list.convert(CGPoint(x: across, y: CGFloat(head) + 12), to: window)
            self.stand(near: point)
        }
    }

    /// Goes most of a page up or down, with the ring as high on it as it was.
    private func turnPage(_ way: PadDirection) {
        guard let window, let view = sight.page(of: flight.name) else { return }
        let point = sight.thing(flight.name).map { $0.frame(in: window) }.map { CGPoint(x: $0.midX, y: $0.midY) }
        var target = gliding(view)
        let before = target
        target.y += (way == .down ? 1 : -1) * (view.bounds.height - view.padInset.top - view.padInset.bottom) * 0.82
        let limits = view.padLimits
        target.y = min(max(target.y, limits.low.y), limits.high.y)
        guard target != before else {
            ring.refuse(way)
            return hub.rumble(.refuse, strength: 0.5)
        }
        hub.rumble(.tick)
        glide(view, to: target) { [weak self] in self?.stand(near: point ?? CGPoint(x: window.bounds.midX, y: window.bounds.midY)) }
    }

    private func stand(near point: CGPoint) {
        flight.stand(near: (Double(point.x), Double(point.y)), sight.look)
        guard let name = flight.name else { return }
        carryOut([.stand(name, isMove: true)])
    }

    private func goToNextPane() {
        let leaves = PadScreens.leaves(of: sight.front)
        guard leaves.count > 1 else { return }
        let here = sight.thing(flight.name).flatMap { PadScreens.leaf(of: $0.view, among: leaves) }
        let at = here.flatMap { here in leaves.firstIndex { $0 === here } } ?? 0
        for step in 1..<leaves.count {
            guard let name = start(of: leaves[(at + step) % leaves.count]), name != flight.name else { continue }
            flight.stand(on: name, sight.look)
            carryOut([.stand(name, isMove: true)])
            return
        }
    }

    /// Takes the last word before the caret away, letter by letter, so whoever listens to the box hears it.
    private func eraseWord() {
        guard let box = sight.writing, let caret = box.selectedTextRange else { return }
        hub.rumble(.tick)
        guard caret.isEmpty, let before = box.textRange(from: box.beginningOfDocument, to: caret.start), let text = box.text(in: before) else {
            return box.deleteBackward()
        }
        let kept = text.reversed().drop { $0.isWhitespace }.drop { !$0.isWhitespace }.count
        for _ in 0..<max(1, text.count - kept) where box.hasText { box.deleteBackward() }
    }
}

#if DEBUG
    extension PadDriver {
        /// What the ring is on and what the buttons do there, in one line.
        var report: String {
            guard isShown else { return "away" }
            return PadRig.report(
                moment, on: standing.flatMap(Self.words), at: sight.look.names.firstIndex { $0 == flight.name }.map { sight.look.spots[$0].frame },
                of: sight.things.count, map: flight.pilot.map)
        }
    }
#endif
