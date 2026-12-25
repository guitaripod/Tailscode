import AppKit
import CodingAgentKit
import MidgarCore
import TailscodeCore

/// What one opening of the model list is for: the servers and the model in hand, what the sheet
/// says about the chat, and what its presses do.
@MainActor
struct ModelChooserOrder {
    var sources: [ModelSource]
    var selected: ModelSelection?
    var quotas: [UsageQuota] = []
    var context: ChooserContext = .chat
    var aim: ChooserAim?
    var contextTokens: Int?
    var masters: [MasterRow] = []
    /// What was run lately, for a check that must not read it off the Mac it runs on.
    var reached: Set<ModelSelection>?
    var onAddToParty: (@MainActor (ModelPick) -> String?)?
    var onMaster: (@MainActor (MasterRow) -> Void)?
    var onPick: @MainActor (ModelPick) -> Void

    func ask() -> ModelChooserAsk {
        Self.ask(sources: sources, selected: selected, quotas: quotas, aim: aim, reached: reached)
    }

    nonisolated static func ask(
        sources: [ModelSource], selected: ModelSelection?, quotas: [UsageQuota], aim: ChooserAim?,
        reached: Set<ModelSelection>?
    ) -> ModelChooserAsk {
        ModelChooserAsk(
            sources: sources, selected: selected, quotas: quotas, aim: aim,
            reached: reached ?? ModelReach.lately())
    }

    /// Whether a sheet drawn for this order is drawn right for another, their lists being equal.
    func draws(as other: ModelChooserOrder) -> Bool {
        context == other.context && contextTokens == other.contextTokens && masters == other.masters
            && (onAddToParty == nil) == (other.onAddToParty == nil)
    }
}

/// The app's one model list, made before the press that opens it and kept between openings.
///
/// The list is a table of rows with a pane beside it, two strips of chips and the week's column,
/// and making them was a quarter of a second between the press and the first frame. So whoever
/// could open the list says so ahead (`foresee`): the catalogs are folded off the main thread, and
/// the sheet is made, laid out and drawn in its window while nobody waits, a part to a turn. The
/// press then uncovers it. A sheet standing for another ask is told the press's on the spot, so
/// what opens is never out of date.
@MainActor
final class ModelChooserStand {
    static let shared = ModelChooserStand()

    private struct Foreseen {
        weak var host: NSWindow?
        let order: @MainActor () -> ModelChooserOrder?
    }

    /// One sheet for the windows it rises in, and one in a window of its own for the panels.
    private var spares: [Bool: ModelChooserSheet] = [:]
    private var foreseen: Foreseen?
    /// Counts what was asked of the stand, so work for an ask that has been replaced is dropped.
    private var turn = 0
    private var resizing: NSObjectProtocol?
    private static let calm = Duration.milliseconds(450)

    /// Has the list ready over `host` for what the closure answers `delay` from now. The closure
    /// is asked again after every opening, so it reads the chat as it is then.
    func foresee(
        on host: NSWindow, after delay: Duration = calm,
        _ order: @escaping @MainActor () -> ModelChooserOrder?
    ) {
        if foreseen?.host !== host { follow(host) }
        foreseen = Foreseen(host: host, order: order)
        turn += 1
        let turn = turn
        Task {
            try? await Task.sleep(for: delay)
            guard turn == self.turn, let host = foreseen?.host, host.isVisible,
                let next = foreseen?.order()
            else { return }
            let ask = await Self.made(next)
            guard turn == self.turn else { return }
            stand(next, ask: ask, on: host, turn: turn)
        }
    }

    /// The sheet for a press, saying what the order says.
    func take(_ order: ModelChooserOrder, inSheet: Bool) -> ModelChooserSheet {
        turn += 1
        let ask = order.ask()
        ModelChooserShelf.shared.prepare(ask)
        let sheet = spare(for: ask, inSheet: inSheet) ?? make(order, ask: ask, inSheet: inSheet)
        sheet.wear(order, ask: ask)
        return sheet
    }

    /// A sheet that has gone away is made ready again for whoever will open it next.
    func returned(_ sheet: ModelChooserSheet) {
        guard spares[sheet.isInSheet] === sheet, let foreseen, let host = foreseen.host else { return }
        foresee(on: host, foreseen.order)
    }

    private static func made(_ order: ModelChooserOrder) async -> ModelChooserAsk {
        let (sources, selected, quotas) = (order.sources, order.selected, order.quotas)
        let (aim, reached) = (order.aim, order.reached)
        return await Task.detached(priority: .userInitiated) {
            let ask = ModelChooserOrder.ask(
                sources: sources, selected: selected, quotas: quotas, aim: aim, reached: reached)
            ModelChooserShelf.shared.prepare(ask)
            return ask
        }.value
    }

    /// The kept sheet, when nobody has it open and it can say what is asked.
    private func spare(for ask: ModelChooserAsk, inSheet: Bool) -> ModelChooserSheet? {
        guard let kept = spares[inSheet], !kept.isUp, kept.look == .current, kept.canWear(ask) else {
            return nil
        }
        return kept
    }

    /// A new sheet, kept in the place of one that nobody has open.
    private func make(_ order: ModelChooserOrder, ask: ModelChooserAsk, inSheet: Bool) -> ModelChooserSheet {
        let made = ModelChooserSheet(order: order, ask: ask, inSheet: inSheet)
        let kept = spares[inSheet]
        if kept?.isUp != true {
            kept?.discard()
            spares[inSheet] = made
        }
        return made
    }

    /// Makes the sheet, dresses it, lays it out and draws it, each in a turn of its own.
    private func stand(
        _ order: ModelChooserOrder, ask: ModelChooserAsk, on host: NSWindow, turn: Int
    ) {
        let inSheet = ModelChooserSheet.risesInSheet(on: host)
        guard spares[inSheet]?.isUp != true else { return }
        if let kept = spare(for: ask, inSheet: inSheet), kept.isReady(for: order, ask: ask),
            kept.stands(in: host)
        {
            return
        }
        let sheet = spare(for: ask, inSheet: inSheet) ?? make(order, ask: ask, inSheet: inSheet)
        next(turn, sheet) {
            sheet.wear(order, ask: ask)
            self.next(turn, sheet) {
                sheet.standBy(in: host)
                self.next(turn, sheet) { sheet.drawAhead() }
            }
        }
    }

    private func next(
        _ turn: Int, _ sheet: ModelChooserSheet, _ work: @escaping @MainActor () -> Void
    ) {
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                guard turn == self.turn, !sheet.isUp else { return }
                work()
            }
        }
    }

    /// A window that changed size has the sheet laid out for the size it had: once the hand has
    /// let go, it is stood again.
    private func follow(_ host: NSWindow) {
        if let resizing { NotificationCenter.default.removeObserver(resizing) }
        resizing = NotificationCenter.default.addObserver(
            forName: NSWindow.didResizeNotification, object: host, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, let foreseen = self.foreseen, let host = foreseen.host else { return }
                self.foresee(on: host, foreseen.order)
            }
        }
    }
}
