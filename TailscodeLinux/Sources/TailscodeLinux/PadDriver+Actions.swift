import CAdw
import CGtkShim
import Foundation
import TailscodeCore

extension PadDriver {
    /// The box that is written in, when the ring is on it.
    private var writing: UnsafeMutablePointer<GtkWidget>? {
        guard let window, let box = tailscode_pad_writing(window), standing?.widget == box else { return nil }
        return box
    }

    /// The moment as the pilot has to know it.
    func scene() -> PadScene {
        guard let sight, let window else { return PadScene(.list) }
        let thing = standing, place = place
        var can = desk?.padCan(in: place, on: thing) ?? []
        var context = place.context
        if writing != nil, context != .terminal {
            context = .writing
        } else if thing?.card != nil {
            context = .asking
        }
        can.insert(.help)
        if canGoBack { can.insert(.back) }
        if thing?.hasMenu == true { can.insert(.itemMenu) }
        if thing?.refusal != nil { can.insert(.deny) }
        if let thing, sight.scroller(of: thing.name) != nil { can.formUnion([.pageUp, .pageDown]) }
        if let box = writing, tailscode_pad_has_words(box) != 0 { can.insert(.erase) }
        if regions(in: window).count > 1, sight.surface == window { can.insert(.nextPane) }
        var words: [PadAction: String] = [:]
        if let thing, thing.ground != .plain, let said = Self.words(of: thing) { words[.press] = said }
        if let thing, thing.deed == TAILSCODE_PAD_WRITE { words[.press] = PadAction.write.hint(in: context) }
        if place == .sidebar { words[.previous] = PadAction.previous.hint(in: .chat) }
        return PadScene(context, ground: context == .writing ? .nothing : thing?.ground ?? .nothing, can: can, words: words)
    }

    /// What a button reads, without the key that does the same: the first words in it.
    static func words(of thing: PadThing) -> String? { words(in: thing.widget) }

    private static func words(in widget: UnsafeMutablePointer<GtkWidget>) -> String? {
        if tailscode_is_label(widget) != 0 {
            let words = gtk_label_get_text(op(widget)).map { String(cString: $0) } ?? ""
            return words.isEmpty ? nil : words
        }
        var next = gtk_widget_get_first_child(widget)
        while let child = next {
            if let words = words(in: child) { return words }
            next = gtk_widget_get_next_sibling(child)
        }
        return nil
    }

    func run(_ action: PadAction, on name: PadName?) {
        let thing = sight?.thing(name)
        switch action {
        case .press: press(thing)
        case .back: goBack()
        case .itemMenu:
            guard let thing, tailscode_pad_menu(thing.widget) != 0 else { return }
            hub.rumble(.press)
        case .deny where thing?.refusal != nil:
            guard let no = thing?.refusal else { return }
            hub.rumble(.press)
            _ = tailscode_pad_press(no, TAILSCODE_PAD_PRESS, nil)
        case .pageUp, .pageDown: turnPage(action == .pageDown ? .down : .up)
        case .nextPane: goToNextRegion()
        case .erase:
            guard let writing else { return }
            hub.rumble(.tick)
            tailscode_pad_erase_word(writing)
        case .help: explain(PadHint.all(for: moment, map: flight.pilot.map, taken: hub.taken.buttons))
        case .newest where goToWhatWaits(): break
        default:
            guard desk?.padRun(action, in: place, on: thing) == true else { return }
            hub.rumble(.press)
        }
        look()
    }

    private func press(_ thing: PadThing?) {
        guard let thing else { return }
        hub.rumble(thing.ground == .held ? .settled : .press)
        paint.press(true)
        let light = Gtk.WeakWidget(thing.widget)
        tailscode_pad_light(thing.widget, 1)
        Gtk.after(90) {
            Gtk.onMain {
                PadDriver.shared.paint.press(false)
                PadDriver.shared.wake()
                if let widget = light.widget { tailscode_pad_light(widget, 0) }
            }
        }
        if tailscode_pad_press(thing.widget, thing.deed, thing.link) == 0, thing.hasMenu { _ = tailscode_pad_menu(thing.widget) }
        if thing.deed == TAILSCODE_PAD_WRITE { SteamKeyboard.raise() }
    }

    /// Goes to what an agent waits for, wherever on the window it is.
    private func goToWhatWaits() -> Bool {
        guard let sight, let ask = sight.look.asks.first, sight.things[ask].card != standing?.card else { return false }
        flight.stand(on: sight.look.names[ask], sight.look)
        carryOut([.stand(sight.look.names[ask], isMove: true)])
        return true
    }

    /// Goes most of a page up or down, with the ring as high on it as it was.
    private func turnPage(_ way: PadDirection) {
        guard let sight, let scroller = sight.scroller(of: flight.name) else { return }
        let page = PadPage(scroller, true)
        let spot = sight.index(flight.name).map { sight.look.spots[$0].frame }
        let from = gliding(page), to = page.kept(from + page.seen * 0.82 * (way.isForward ? 1 : -1))
        guard abs(to - from) > 0.5 else { return refuse(way) }
        hub.rumble(.tick)
        glide(page, to: to) { [weak self] in
            guard let self, let spot, let sight = self.sight else { return }
            stand(near: (spot.midX, spot.midY), on: sight)
        }
    }

    private func stand(near point: (x: Double, y: Double), on sight: PadSight) {
        flight.stand(near: point, sight.look)
        guard let name = flight.name else { return }
        carryOut([.stand(name, isMove: true)])
    }

    /// The parts of the window, for the button that goes from one to the next.
    private func regions(in window: UnsafeMutablePointer<GtkWidget>) -> [UnsafeMutablePointer<GtkWidget>] {
        desk?.padRegions(in: window) ?? []
    }

    private func goToNextRegion() {
        guard let sight, let window else { return }
        let regions = regions(in: window)
        let here = regions.firstIndex { standing?.isIn($0) == true } ?? regions.count - 1
        for step in 1..<max(2, regions.count + 1) {
            let region = regions[(here + step) % regions.count]
            let own = sight.things.indices.filter { sight.things[$0].isIn(region) }
            guard let name = desk?.padStart(in: region, own.map { sight.things[$0] }) ?? first(of: own, on: sight), name != flight.name else { continue }
            flight.stand(on: name, sight.look)
            carryOut([.stand(name, isMove: true)])
            return
        }
    }
}

/// The way back: whatever is in front goes first, as Escape would have it, and nothing is closed that Escape
/// or a pointer could not close.
extension PadDriver {
    private var isMenu: Bool { sight.map { $0.surface != window } ?? false }

    /// Whether the page the ring is on has the keyboard, which is left before anything else is.
    private var isInAPage: Bool {
        guard let window, let widget = standing?.widget else { return false }
        return tailscode_is_page(widget) != 0 && tailscode_key_focus(window) == widget
    }

    var canGoBack: Bool {
        guard let window else { return false }
        if isMenu || writing != nil || isInAPage || tailscode_pad_dialog_in(window) != nil { return true }
        return window != desk?.window || desk?.padCanGoBack(from: place) == true
    }

    func goBack() {
        guard let window, let sight else { return }
        hub.rumble(.press, strength: 0.7)
        if isMenu {
            gtk_popover_popdown(ptr(sight.surface))
        } else if desk?.padTakesBack() == true {
            return
        } else if writing != nil || isInAPage {
            gtk_window_set_focus(ptr(window), nil)
        } else if let dialog = tailscode_pad_dialog_in(window) {
            _ = adw_dialog_close(ptr(dialog))
        } else if window != desk?.window, ColosseumDoor.shared?.window != window {
            gtk_window_close(ptr(window))
        } else {
            _ = desk?.padGoBack(from: place)
        }
    }
}

/// The keyboard Steam draws, for a Deck held in the hands.
enum SteamKeyboard {
    static func raise() {
        guard PadSource.isDeck, PadHub.shared.pad?.kind == .steamDeck else { return }
        guard let steam = ["/usr/bin/steam", "/usr/local/bin/steam"].first(where: { FileManager.default.isExecutableFile(atPath: $0) }) else { return }
        let ask = Process()
        ask.executableURL = URL(fileURLWithPath: steam)
        ask.arguments = ["-ifrunning", "steam://open/keyboard"]
        ask.standardOutput = FileHandle.nullDevice
        ask.standardError = FileHandle.nullDevice
        try? ask.run()
    }
}
