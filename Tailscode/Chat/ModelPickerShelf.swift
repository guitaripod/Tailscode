import CodingAgentKit
import MidgarCore
import TailscodeCore
import UIKit

/// What one opening of the model list is for: the servers and the model in hand, what the sheet
/// says about the chat, and what its presses do.
struct ModelPickerOrder {
    var sources: [ModelSource]
    var selected: ModelSelection?
    var quotas: [UsageQuota] = []
    var recents: [ModelSelection] = RecentModelsStore.all()
    var dial: ModelPickerViewController.Dial?
    var context: ModelPickerViewController.Context = .chat
    /// The masters offered above the models, and what a pick of one does: a new task, carrying the
    /// chat it was opened from when there is one.
    var masters: [MasterRow] = []
    var note: String?
    var onMaster: ((MasterRow) -> Void)?
    var onSelect: (ModelPick) -> Void

    /// Pinned pairs lead the list when there is a level to pair a model with. A server's own screen
    /// has none: it sets a default, not a send.
    var showsPairs: Bool { dial != nil && context != .serverDefault && context != .party }

    /// The list is told what the chat is doing, its level and what each model can take, so a row
    /// can say what a pick would run at.
    var aim: ChooserAim? {
        dial.map { ChooserAim(effort: $0.effort, agentOptions: $0.agentOptions) }
    }

    func ask() -> ModelChooserAsk {
        ModelChooserAsk(
            sources: sources, selected: selected, recents: recents, quotas: quotas,
            showsPairs: showsPairs, aim: aim)
    }

    /// Whether a sheet drawn for this order is drawn right for another, their lists being equal.
    func draws(as other: ModelPickerOrder) -> Bool {
        context == other.context && masters == other.masters && note == other.note
            && (onMaster == nil) == (other.onMaster == nil) && dial?.face == other.dial?.face
    }
}

extension ModelPickerViewController.Dial {
    struct Face: Equatable {
        let words: [String?]
        let levels: [[String]]
        let chip: ModelChip?
    }

    /// What the effort card shows, apart from what it does.
    var face: Face {
        Face(words: [modelName, effort, modelID], levels: [options, agentOptions], chip: chip)
    }
}

/// The app's one model list, made before the press that opens it and kept between openings.
///
/// A list of every model on every server is a navigation bar, a search field, two strips of chips
/// and a screenful of cells, and an older phone spent a tenth of a second and more on them between
/// the press and the first frame. So whichever screen could open the list says so ahead
/// (`foresee`): the catalogs are folded off the main thread, and the sheet is built, laid out and
/// drawn off screen while nobody waits, a part to a turn of the run loop. The press then presents
/// it. A sheet that stands for another ask than the press's is told the press's on the spot, so
/// what opens is never out of date.
@MainActor
enum ModelPickerShelf {
    private static var spare: ModelPickerViewController?
    private static var foreseen: (() -> ModelPickerOrder?)?
    private static weak var foreseer: UIViewController?
    private static let wings = PickerWings()
    /// How tall the sheet stood the last time it was open, by the size of the window it was over.
    private static var known: [CGSize: CGSize] = [:]
    /// Counts what was asked of the shelf, so work for an ask that has been replaced is dropped.
    private static var turn = 0
    /// When the list is next made ready.
    private static var due: ContinuousClock.Instant?

    /// Has the list ready for what the closure answers `delay` from now, or sooner when it was
    /// already going to be: the closure is asked then, and again after every opening, so it reads
    /// the screen as it is at that moment and a later ask has nothing to put off.
    static func foresee(
        after delay: Duration, over presenter: UIViewController,
        _ order: @escaping () -> ModelPickerOrder?
    ) {
        _ = watch
        foreseen = order
        foreseer = presenter
        let moment = ContinuousClock.now + delay
        if let due, due <= moment { return }
        due = moment
        turn += 1
        let turn = turn
        Task {
            try? await Task.sleep(for: delay)
            guard turn == self.turn else { return }
            due = nil
            guard UIApplication.shared.applicationState != .background, let presenter = foreseer,
                let next = foreseen?()
            else { return }
            let ask = await made(next)
            RunLoopTurn.whenStill(over: presenter) { [weak presenter] in
                guard turn == self.turn, let presenter else { return }
                stand(next, ask: ask, over: presenter, turn: turn)
            }
        }
    }

    /// Opens the list over a screen, at rest in the next frame.
    @discardableResult
    static func open(_ order: ModelPickerOrder, over presenter: UIViewController) -> ModelPickerViewController {
        turn += 1
        due = nil
        let ask = order.ask()
        ModelChooserShelf.shared.prepare(ask)
        let picker = free ?? ModelPickerViewController(order: order, ask: ask)
        if spare == nil { spare = picker }
        MidgarLog.debug(
            "model list opens \(picker.stale(for: order, ask: ask).map { "telling again: \($0)" } ?? "as it stood")",
            category: .performance)
        picker.settle(on: order, ask: ask)
        let navigation = ModelPickerViewController.dressed(picker, over: presenter)
        PickerWings.release(navigation)
        show(navigation, over: presenter)
        return picker
    }

    /// Puts a list on screen: in the party's place when the party is what it was opened from, and
    /// in a sheet of its own otherwise. A list that takes the whole of a wide iPad has no place in
    /// a sheet, so there the party goes first.
    static func show(_ list: UINavigationController, over presenter: UIViewController) {
        guard let party = presenter.presentedViewController as? PartyViewController,
            !party.isBeingDismissed
        else { return presenter.presentAtOnce(list) }
        guard list.modalPresentationStyle == .fullScreen else { return party.giveWay(to: list) }
        party.dismiss(animated: false) { presenter.presentAtOnce(list) }
    }

    /// Told by the sheet as it is laid out on screen, so the next one is made ready at that size.
    static func learned(_ size: CGSize, in window: UIWindow) {
        guard known[window.bounds.size] != size else { return }
        if known.count > 8 { known = [:] }
        known[window.bounds.size] = size
    }

    /// A sheet that has gone away is made ready again for the screen that will open it next.
    static func returned(_ picker: ModelPickerViewController) {
        guard picker === spare, let foreseen, let foreseer else { return }
        foresee(after: .milliseconds(450), over: foreseer, foreseen)
    }

    /// The kept sheet, when nobody has it open.
    private static var free: ModelPickerViewController? {
        guard let spare, !spare.isOut else { return nil }
        return spare
    }

    private static func made(_ order: ModelPickerOrder) async -> ModelChooserAsk {
        let (sources, selected, recents, quotas) = (
            order.sources, order.selected, order.recents, order.quotas
        )
        let (pairs, aim) = (order.showsPairs, order.aim)
        return await Task.detached(priority: .userInitiated) {
            let ask = ModelChooserAsk(
                sources: sources, selected: selected, recents: recents, quotas: quotas,
                showsPairs: pairs, aim: aim)
            ModelChooserShelf.shared.prepare(ask)
            return ask
        }.value
    }

    /// Builds the sheet, then lays it out, then draws it, each in a turn of its own.
    private static func stand(
        _ order: ModelPickerOrder, ask: ModelChooserAsk, over presenter: UIViewController, turn: Int
    ) {
        if spare == nil { spare = ModelPickerViewController(order: order, ask: ask) }
        guard let picker = free, picker.stale(for: order, ask: ask) != nil else { return }
        let navigation = ModelPickerViewController.dressed(picker, over: presenter)
        picker.settle(on: order, ask: ask)
        next(turn, over: presenter) {
            wings.stand(navigation, over: presenter, size: standingSize(of: navigation, over: presenter))
            next(turn, over: presenter) { navigation.view.drawAhead() }
        }
    }

    private static func next(
        _ turn: Int, over presenter: UIViewController, _ work: @escaping @MainActor () -> Void
    ) {
        RunLoopTurn.whenStill(over: presenter) {
            guard turn == self.turn, free != nil else { return }
            work()
        }
    }

    private static func standingSize(of sheet: UIViewController, over presenter: UIViewController) -> CGSize {
        guard let window = presenter.view.window else { return presenter.view.bounds.size }
        guard sheet.modalPresentationStyle != .fullScreen else { return window.bounds.size }
        return known[window.bounds.size]
            ?? CGSize(
                width: window.bounds.width,
                height: window.bounds.height - window.safeAreaInsets.top - 10)
    }

    /// Nothing is kept for nobody when memory runs short; the next screen to settle makes another.
    private static let watch: Void = {
        NotificationCenter.default.addObserver(
            forName: UIApplication.didReceiveMemoryWarningNotification, object: nil, queue: .main
        ) { _ in
            MainActor.assumeIsolated {
                ModelChooserShelf.shared.empty()
                guard let picker = free else { return }
                PickerWings.release(picker.navigationController ?? picker)
                spare = nil
            }
        }
    }()
}

extension UIView {
    /// Has every layer under this one draw what it shows, for a view that is about to be on screen:
    /// the words of a label are otherwise drawn in the frame that first shows them.
    func drawAhead() {
        layer.displayIfNeeded()
        for view in subviews where !view.isHidden { view.drawAhead() }
    }
}

extension UIViewController {
    /// Presents a sheet standing where it rests from its first frame, so a press that asks for a
    /// list is answered by the list and not by half a second of it travelling. What moves is the
    /// last few points of its way up, which the render server draws and nothing waits for. It
    /// leaves the way every sheet does.
    func presentAtOnce(_ sheet: UIViewController) {
        present(sheet, animated: false)
        guard !UIAccessibility.isReduceMotionEnabled, sheet.modalPresentationStyle != .fullScreen,
            let view = sheet.presentationController?.presentedView
        else { return }
        let settle = CABasicAnimation(keyPath: "transform.translation.y")
        settle.fromValue = 14
        settle.toValue = 0
        settle.isAdditive = true
        settle.duration = 0.16
        settle.timingFunction = CAMediaTimingFunction(name: .easeOut)
        view.layer.add(settle, forKey: "settle")
    }
}
