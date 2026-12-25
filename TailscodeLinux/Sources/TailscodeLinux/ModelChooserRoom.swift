import CAdw
import CGtkShim
import CodingAgentKit
import Foundation
import TailscodeCore

/// What one opening of the model list is for: the servers and the model in hand, and what its
/// presses do.
struct ModelChooserOrder: Sendable {
    var sources: [ModelSource]
    var selected: ModelSelection?
    var quotas: [UsageQuota] = []
    var recents: [ModelSelection] = RecentModelsStore.all()
    var context: ChooserContext = .chat
    var aim: ChooserAim?
    var contextTokens: Int?
    var masters: [MasterRow] = []
    /// What was run lately, for a check that must not read it off the machine it runs on.
    var reached: Set<ModelSelection>?
    var note: String?
    var onRefresh: (@Sendable () -> Void)?
    var onAddToParty: (@Sendable (ModelPick, UnsafeMutablePointer<GtkWidget>) -> Void)?
    var onMaster: (@Sendable (MasterRow) -> Void)?
    var onPick: @Sendable (ModelPick) -> Void

    func ask() -> ModelChooserAsk {
        ModelChooserAsk(
            sources: sources, selected: selected, recents: recents, quotas: quotas, aim: aim,
            reached: reached ?? ModelReach.lately())
    }

    /// Whether a room drawn for this order is drawn right for another, their lists being equal.
    func draws(as other: ModelChooserOrder) -> Bool {
        context == other.context && contextTokens == other.contextTokens
            && masters == other.masters && note == other.note
            && (onRefresh == nil) == (other.onRefresh == nil)
            && (onAddToParty == nil) == (other.onAddToParty == nil)
            && (onMaster == nil) == (other.onMaster == nil)
    }
}

/// The main window's one model room, kept from one opening to the next and laid out before the
/// press that opens it.
///
/// Building the room, styling it, measuring it and shaping its words is some fifty milliseconds,
/// and a press that waits for them is a press that is felt. So whoever could open the list says so
/// ahead (`want`): the list is made off the main loop, the rows are laid a few between two painted
/// frames, and the finished room stands behind the window, unmapped. The press then shows it, in
/// the first frame after it. A room that stands for another ask than the press's is laid out again
/// on the spot, so what opens is never out of date.
final class ModelChooserRoom: @unchecked Sendable {
    private let layer: SheetLayer
    private var kept: ModelChooserWindow?
    private var wanted: (@Sendable () -> ModelChooserOrder?)?
    /// Counts what was asked of the room, so work laid between frames for an ask that has been
    /// replaced stops where it is.
    private var turn = 0

    init(layer: SheetLayer) {
        self.layer = layer
    }

    /// Whether the room stands finished behind the window, for a check and a bench.
    var isReady: Bool {
        kept.map { $0.isStocked && !$0.isTouched } == true && layer.isStanding
    }

    /// Opens the room for an order, at rest in the next frame.
    func rise(for order: ModelChooserOrder) -> ModelChooserWindow {
        let opened = ContinuousClock.now
        turn += 1
        let ask = order.ask()
        let room = room(for: order, ask: ask)
        let wasReady = room.isReady(for: order, ask: ask)
        if wasReady {
            room.adopt(order)
        } else {
            room.wear(order, ask: ask, chooser: ModelChooserShelf.shared.take(ask))
        }
        layer.arrival = .atOnce
        layer.present()
        room.fillLater()
        Trace.mark(
            "chooser \(wasReady ? "ready" : "laid out") \(AskTimer.microseconds(since: opened))us rows=\(room.rowsStanding)")
        Trace.markAfterFrames(of: room.entry, 2) {
            "chooser shown \(AskTimer.microseconds(since: opened))us"
        }
        return room
    }

    /// Has the room ready for what the closure answers, once the main loop has been left alone for
    /// `delay` milliseconds. The closure is asked again after every opening, so it reads the chat
    /// as it is then.
    func want(after delay: UInt32, _ order: @escaping @Sendable () -> ModelChooserOrder?) {
        wanted = order
        turn += 1
        let turn = turn
        Gtk.after(delay) { [weak self] in
            Gtk.onMain { [weak self] in self?.begin(turn) }
        }
    }

    /// The sheet has gone: the room steps back behind the window, and is made ready again for the
    /// chat as this opening left it.
    func closed() {
        kept?.rest()
        layer.standReady()
        if let wanted { want(after: Self.afterClosing, wanted) }
    }

    private static let afterClosing: UInt32 = 200
    private static let dropStep = 12
    private static let layStep = 4

    private func room(for order: ModelChooserOrder, ask: ModelChooserAsk) -> ModelChooserWindow {
        if let kept { return kept }
        let made = ModelChooserWindow(
            order: order, ask: ask, chooser: ModelChooserShelf.shared.take(ask), layer: layer)
        made.roomWidth = layer.frame.width
        kept = made
        return made
    }

    private func begin(_ turn: Int) {
        guard turn == self.turn, layer.state == .closed, let order = wanted?() else { return }
        Task.detached(priority: .utility) { [weak self] in
            let ask = order.ask()
            let chooser = ModelChooserShelf.shared.prepare(ask)
            Gtk.onMain { [weak self] in self?.stock(order, ask: ask, chooser: chooser, turn: turn) }
        }
    }

    private func stock(
        _ order: ModelChooserOrder, ask: ModelChooserAsk, chooser: ModelChooser, turn: Int
    ) {
        guard turn == self.turn, layer.state == .closed else { return }
        let room = room(for: order, ask: ask)
        if room.isReady(for: order, ask: ask) {
            room.adopt(order)
            layer.standReady()
            return
        }
        room.isStocked = false
        betweenFrames(turn) { $0.clear(room, order, ask: ask, chooser: chooser, turn: turn) }
    }

    private func clear(
        _ room: ModelChooserWindow, _ order: ModelChooserOrder, ask: ModelChooserAsk,
        chooser: ModelChooser, turn: Int
    ) {
        if room.dropRows(Self.dropStep) {
            betweenFrames(turn) { $0.clear(room, order, ask: ask, chooser: chooser, turn: turn) }
            return
        }
        room.take(order, ask: ask, chooser: chooser)
        layer.standReady()
        betweenFrames(turn) { $0.lay(room, turn: turn) }
    }

    private func lay(_ room: ModelChooserWindow, turn: Int) {
        room.fill(rows: room.rowsStanding + Self.layStep)
        guard room.rowsStanding >= room.firstRows || !room.hasRowsWaiting else {
            betweenFrames(turn) { $0.lay(room, turn: turn) }
            return
        }
        room.isStocked = true
        room.rest()
        Trace.mark("chooser standing ready rows=\(room.rowsStanding)")
    }

    /// The next piece of work once a frame is on screen, unless a press or a newer ask came first.
    private func betweenFrames(_ turn: Int, _ work: @escaping @Sendable (ModelChooserRoom) -> Void) {
        Gtk.betweenFrames(of: layer.windowWidget) { [weak self] in
            Gtk.onMain { [weak self] in
                guard let self, self.turn == turn, self.layer.state == .closed else { return }
                work(self)
            }
        }
    }
}

extension ModelChooserWindow {
    /// Whether the room as it stands is the one an order would have drawn.
    func isReady(for next: ModelChooserOrder, ask: ModelChooserAsk) -> Bool {
        isStocked && !isTouched && order.draws(as: next) && wornPalette == MatrixTheme.palette
            && Date().timeIntervalSince(wornAt) < ModelChooserShelf.goodFor && worn == ask
    }

    /// Takes the presses of an order the room is already drawn for.
    func adopt(_ next: ModelChooserOrder) {
        order = next
        syncInspector()
    }

    /// Lays the whole room out for an order, now.
    func wear(_ next: ModelChooserOrder, ask: ModelChooserAsk, chooser made: ModelChooser) {
        Gtk.removeChildren(of: list)
        take(next, ask: ask, chooser: made)
        fill(rows: firstRows)
        isStocked = true
        rest()
    }

    /// Everything but the rows, for an order and the list made for it.
    func take(_ next: ModelChooserOrder, ask: ModelChooserAsk, chooser made: ModelChooser) {
        let was = worn
        order = next
        worn = ask
        wornAt = Date()
        wornPalette = MatrixTheme.palette
        chooser = made
        layHead(replacing: was)
    }

    /// Puts the list where an opening finds it: at its top, or further down when that is where the
    /// row in focus is.
    func rest() {
        if let adjustment = gtk_scrolled_window_get_vadjustment(op(scroller)) {
            gtk_adjustment_set_value(adjustment, 0)
        }
        settle(at: nil, revealingCursor: true)
    }

    /// Takes up to `count` rows off the end of a list nobody sees; whether any are left.
    func dropRows(_ count: Int) -> Bool {
        var taken = 0
        while taken < count, let last = gtk_widget_get_last_child(list) {
            gtk_box_remove(ptr(list), last)
            taken += 1
        }
        return gtk_widget_get_first_child(list) != nil
    }
}
