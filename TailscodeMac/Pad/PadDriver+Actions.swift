import AppKit
import TailscodeCore

extension PadDriver {
    /// The box that is written in, when the ring is on it.
    private var writing: NSView? {
        guard let box = window?.padWriting, standing?.view === box else { return nil }
        return box
    }

    /// The moment as the pilot has to know it.
    func scene() -> PadScene {
        guard let window else { return PadScene(.list) }
        if isInMenu { return PadScene(.sheet, can: [.press, .back]) }
        let thing = standing, place = place
        var can = desk?.padCan(in: place, on: thing) ?? []
        var context = place.context
        if writing != nil, context != .terminal {
            context = .writing
        } else if thing?.asker != nil {
            context = .asking
        }
        can.insert(.help)
        if canGoBack { can.insert(.back) }
        if let thing, PadPresser.hasMenu(thing) { can.insert(.itemMenu) }
        if thing?.asker?.padRefusal != nil { can.insert(.deny) }
        if sight.page(of: flight.name) != nil { can.formUnion([.pageUp, .pageDown]) }
        if writing?.padHasWords == true { can.insert(.erase) }
        if (desk?.padRegions(in: window) ?? []).count > 1 { can.insert(.nextPane) }
        var words: [PadAction: String] = [:]
        if let thing, thing.view.padGround != .plain, let said = Self.words(of: thing) { words[.press] = said }
        if let thing, case .text = thing.kind, writing == nil { words[.press] = PadAction.write.hint(in: context) }
        if place == .sidebar { words[.previous] = PadAction.previous.hint(in: .chat) }
        return PadScene(context, ground: context == .writing ? .nothing : thing?.view.padGround ?? .nothing, can: can, words: words)
    }

    /// What a button reads, without the key that does the same.
    fileprivate static func words(of thing: PadThing) -> String? {
        let said = (thing.view as? SymbolChip)?.text ?? (thing.view as? NSButton)?.title ?? thing.view.accessibilityLabel()
        guard let words = said?.components(separatedBy: " · ").first, !words.isEmpty, words.count <= 24 else { return nil }
        return words
    }

    func run(_ action: PadAction, on name: PadName?) {
        let thing = sight.thing(name)
        switch action {
        case .press: press(thing)
        case .back: goBack()
        case .itemMenu:
            guard let thing, let window else { return }
            hub.rumble(.press)
            PadPresser.openMenu(of: thing, in: window)
        case .deny where thing?.asker?.padRefusal != nil:
            hub.rumble(.press)
            thing?.asker?.padRefusal?()
        case .pageUp, .pageDown: turnPage(action == .pageDown ? .down : .up)
        case .nextPane: goToNextRegion()
        case .erase:
            hub.rumble(.tick)
            (window?.firstResponder as? NSTextView)?.deleteWordBackward(nil)
        case .help: explain(PadHint.all(for: moment, map: flight.pilot.map, taken: hub.taken.buttons))
        case .newest where goToWhatWaits(): break
        default:
            guard desk?.padRun(action, in: place, on: thing) == true else { return }
            hub.rumble(.press)
        }
        look()
    }

    /// A press may open a menu or a panel that keeps the app until it is closed, so it is made from the run
    /// loop itself, where the pad goes on being heard meanwhile.
    private func press(_ thing: PadThing?) {
        guard let thing, let window else { return }
        hub.rumble(thing.view.padGround == .held ? .settled : .press)
        overlay?.ring.press(true)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.09) { [weak overlay] in overlay?.ring.press(false) }
        RunLoop.main.perform(inModes: [.common]) { [weak window] in
            MainActor.assumeIsolated {
                guard let window else { return }
                PadPresser.press(thing, in: window)
            }
        }
    }

    /// Goes to what an agent waits for, wherever on the window it is.
    private func goToWhatWaits() -> Bool {
        guard let ask = sight.look.asks.first, sight.things[ask].asker !== standing?.asker else { return false }
        flight.stand(on: sight.look.names[ask], sight.look)
        carryOut([.stand(sight.look.names[ask], isMove: true)])
        return true
    }

    /// Goes most of a page up or down, with the ring as high on it as it was.
    private func turnPage(_ way: PadDirection) {
        guard let view = sight.page(of: flight.name) else { return }
        let spot = sight.index(flight.name).map { sight.look.spots[$0].frame }
        let from = gliding(view), insets = view.contentInsets
        let to = view.padKept(
            NSPoint(x: from.x, y: from.y + (view.contentView.bounds.height - insets.top - insets.bottom) * 0.82 * (way.isForward ? 1 : -1)))
        guard abs(to.y - from.y) > 0.5 else { return refuse(way) }
        hub.rumble(.tick)
        glide(view, to: to) { [weak self] in
            guard let self, let spot else { return }
            flight.stand(near: (spot.midX, spot.midY), sight.look)
            if let name = flight.name { carryOut([.stand(name, isMove: true)]) }
        }
    }

    private func goToNextRegion() {
        guard let window, let regions = desk?.padRegions(in: window), regions.count > 1 else { return }
        let here = regions.firstIndex { standing?.view.isDescendant(of: $0) == true } ?? regions.count - 1
        for step in 1..<regions.count {
            let region = regions[(here + step) % regions.count]
            let own = sight.things.indices.filter { sight.things[$0].view.isDescendant(of: region) }
            guard let name = desk?.padStart(in: region, own.map { sight.things[$0] }) ?? first(of: own), name != flight.name else { continue }
            flight.stand(on: name, sight.look)
            carryOut([.stand(name, isMove: true)])
            return
        }
    }

    /// Says louder that something has to be held.
    func insist(on action: PadAction) {
        guard let window else { return }
        var ground = window
        while let under = ground.sheetParent ?? (Self.isPopover(ground) ? ground.parent : nil) { ground = under }
        PadOverlay.over(ground)?.hints.insist(on: action)
    }
}

/// The way back: whatever is in front goes first, as Escape would have it, and nothing is closed that Escape or
/// a pointer could not close.
extension PadDriver {
    var canGoBack: Bool {
        guard let window else { return false }
        return writing != nil || isInAPage || window !== desk?.window || desk?.padCanGoBack(from: place) == true
    }

    /// Whether the page the ring is on has the keyboard, which is left before anything else is.
    private var isInAPage: Bool { standing.map { $0.view is PageView && window?.firstResponder === $0.view } == true }

    func goBack() {
        guard let window else { return }
        hub.rumble(.press, strength: 0.7)
        if desk?.padTakesBack() == true { return }
        if writing != nil || isInAPage, place != .over || window === desk?.window {
            window.makeFirstResponder(nil)
        } else if window === desk?.window || place.isArena {
            _ = desk?.padGoBack(from: place)
        } else if window.sheetParent != nil || Self.isPopover(window) {
            PadPresser.escape(in: window)
        } else {
            window.performClose(nil)
        }
    }

    /// Moves about in a menu of the system's, which hears keys and nothing else.
    func answerMenu(_ event: PadEvent) {
        let map = flight.pilot.map
        switch event.kind {
        case .moved(let way, _):
            hub.rumble(.tick)
            let key: (UInt16, Int) = switch way {
            case .up: (126, NSUpArrowFunctionKey)
            case .down: (125, NSDownArrowFunctionKey)
            case .left: (123, NSLeftArrowFunctionKey)
            case .right: (124, NSRightArrowFunctionKey)
            }
            PadPresser.key(key.0, UnicodeScalar(key.1).map { String(Character($0)) } ?? "", in: window)
        case .pressed(let button):
            switch map.action(for: PadPress(button), in: .sheet) {
            case .press:
                hub.rumble(.press)
                PadPresser.key(36, "\r", in: window)
            case .back: PadPresser.key(53, "\u{1b}", in: window)
            default: break
            }
        default: break
        }
    }
}

#if DEBUG
    extension PadDriver {
        /// What the ring is on and what the buttons do there, in one line.
        var report: String {
            photograph()
            guard isShown else { return "away" }
            return PadRig.report(
                moment, on: standing.flatMap(Self.words), at: sight.look.names.firstIndex { $0 == flight.name }.map { sight.look.spots[$0].frame },
                of: sight.things.count, map: flight.pilot.map)
        }

        private static var pictures = 0

        /// The window server's own picture of the display the app is on, for a scripted hand, when
        /// `TAILSCODE_PAD_PICTURES` names a folder for them.
        private func photograph() {
            guard let folder = ProcessInfo.processInfo.environment["TAILSCODE_PAD_PICTURES"] else { return }
            Self.pictures += 1
            LiveShot.snap(to: "\(folder)/\(Self.pictures).png")
        }
    }
#endif
