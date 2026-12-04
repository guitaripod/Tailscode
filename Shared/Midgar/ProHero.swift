import Foundation
import MidgarStage

/// The hero at the top of a Pro screen: the shared stage, dressed as `ProStage` decides for the theme and the machines
/// it is handed. The iPhone's sheet and the Mac's window each keep one.
@MainActor
final class ProHero {
    let view: MidgarHeroView
    private var dress: Dress
    private var hanging: Task<Void, Never>?
    private var celebratedAt: ContinuousClock.Instant?
    /// The ids of the cards that hang or are on their way.
    private var hung: [String] = []

    /// Called whenever another benefit's card takes the front of a tour or sets out for it.
    var onFront: ((ProStage.Benefit) -> Void)?

    private struct Dress: Equatable {
        var subject: ProStage.Subject
        var inks: ProStage.Inks
    }

    /// Two reports of one arrival, the store's answer and the news of it, land well inside this; Pro arriving again
    /// later, as a purchase after the week began on the same screen, is past it and celebrates anew.
    private static let oneArrival: Duration = .seconds(3)

    init(_ subject: ProStage.Subject, inks: ProStage.Inks) {
        dress = Dress(subject: subject, inks: inks)
        view = MidgarHeroView(label: "Pro hero", look: ProStage.look(inks, for: subject))
        view.onFront = { [weak self] id in
            guard let benefit = ProStage.Benefit(cardID: id) else { return }
            self?.onFront?(benefit)
        }
        hang()
    }

    /// Moves a tour along by one card.
    func advance() {
        view.advance()
    }

    /// Brings `benefit`'s card to the front of a tour.
    func bring(_ benefit: ProStage.Benefit) {
        guard let id = hung.first(where: { ProStage.Benefit(cardID: $0) == benefit }) else { return }
        view.bring(id)
    }

    /// Lights the stage and hangs the cards anew once the theme or the machines are no longer what it shows.
    func show(_ subject: ProStage.Subject, inks: ProStage.Inks) {
        let next = Dress(subject: subject, inks: inks)
        guard next != dress else { return }
        dress = next
        view.look = ProStage.look(inks, for: subject)
        hang()
    }

    /// A swell of light for a choice the person made by hand.
    func pulse() {
        view.pulse()
    }

    /// Celebrates Pro arriving and says how much of that is still worth watching before the screen closes itself: nil
    /// where the hero does not move, and once it has been watched.
    @discardableResult
    func celebrate() -> Duration? {
        let now = ContinuousClock.now
        if let celebratedAt, now - celebratedAt < Self.oneArrival {
            return worthWatching(after: now - celebratedAt)
        }
        celebratedAt = now
        view.celebrate()
        return worthWatching(after: .zero)
    }

    private func worthWatching(after watched: Duration) -> Duration? {
        guard view.isRunning, let whole = MidgarHeroView.celebrationWorthWatching, whole > watched else { return nil }
        return whole - watched
    }

    private func hang() {
        let dress = dress
        hanging?.cancel()
        hanging = Task { [weak self] in
            let cards = await ProStage.cards(for: dress.subject, inks: dress.inks)
            guard !Task.isCancelled, let self else { return }
            hung = cards.map(\.id)
            view.show(cards)
        }
    }
}
