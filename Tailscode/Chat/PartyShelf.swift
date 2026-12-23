import TailscodeCore
import UIKit

/// One screen's party, made before the press that opens it and kept from one opening to the next.
///
/// The six cards, the recent models and the news are most of what opening the party used to cost,
/// and none of it depends on the press. So the screen has them made once it has settled, every
/// change is read again while nobody looks, and a press only checks the reading and presents it.
@MainActor
final class PartyShelf {
    private var party: PartyViewController?
    private var place: AnyHashable?
    private var wanted: AnyHashable?
    private var turn = 0
    private var due: ContinuousClock.Instant?
    private var warning: NSObjectProtocol?
    private let wings = PickerWings()

    init() {
        warning = NotificationCenter.default.addObserver(
            forName: UIApplication.didReceiveMemoryWarningNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.drop() }
        }
    }

    isolated deinit {
        if let warning { NotificationCenter.default.removeObserver(warning) }
    }

    /// Has the party of `place` standing `delay` from now, or sooner when it was already going to
    /// be, unless a press comes first.
    func ready(
        for place: AnyHashable, after delay: Duration, over presenter: UIViewController,
        make: @escaping () -> PartyViewController
    ) {
        let moment = ContinuousClock.now + delay
        if let due, due <= moment, wanted == place { return }
        due = moment
        wanted = place
        turn += 1
        let turn = turn
        Task { [weak self, weak presenter] in
            try? await Task.sleep(for: delay)
            guard let self, self.turn == turn else { return }
            due = nil
            guard let presenter else { return }
            RunLoopTurn.whenStill(over: presenter) { [weak self, weak presenter] in
                guard let self, let presenter, self.turn == turn else { return }
                self.stand(place, over: presenter, make: make)
            }
        }
    }

    private func stand(_ place: AnyHashable, over presenter: UIViewController, make: () -> PartyViewController) {
        guard UIApplication.shared.applicationState != .background, presenter.view.window != nil, party?.isOut != true
        else { return }
        let turn = turn, party = party(for: place, make: make)
        party.standBy(in: wings, over: presenter)
        RunLoopTurn.whenStill(over: presenter) { [weak self] in
            guard self?.turn == turn, !party.isOut else { return }
            party.view.drawAhead()
        }
    }

    /// Opens the party of `place` over a screen, at rest in the next frame.
    func open(
        for place: AnyHashable, editing: Bool, over presenter: UIViewController,
        make: () -> PartyViewController
    ) {
        turn += 1
        due = nil
        if party?.isOut == true { party = nil }
        party(for: place, make: make).open(over: presenter, editing: editing)
    }

    func drop() {
        guard party?.isOut != true else { return }
        if let party { PickerWings.release(party) }
        party = nil
        place = nil
    }

    private func party(for place: AnyHashable, make: () -> PartyViewController) -> PartyViewController {
        if let party, self.place == place { return party }
        let made = make()
        party = made
        self.place = place
        return made
    }
}
