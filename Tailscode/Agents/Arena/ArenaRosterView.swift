import TailscodeCore
import UIKit

/// The arena's roster: a card for every fighter in a row that scrolls sideways, the ones waiting on
/// the person first, each with its name, its chat, the share of its window it has left and its move,
/// and the approval it waits on with the buttons that answer it.
@MainActor
final class ArenaRosterView: UIView {
    var onPeek: ((String) -> Void)?
    var onAllow: ((String) -> Void)?
    var onDeny: ((String) -> Void)?
    var onAnswer: ((String) -> Void)?

    var inset: CGFloat = 16 {
        didSet { scroll.contentInset = UIEdgeInsets(top: 0, left: inset, bottom: 0, right: inset) }
    }

    private let scroll = UIScrollView()
    private let stack = UIStackView()
    private var cards: [String: ArenaCardView] = [:]
    private var shown: [ArenaCard] = []
    private var asks: [String: AgentAsk] = [:]
    private var actions: [String: WatchAction] = [:]
    private var seated: [WallChip] = []
    private var seatCards: [String: ArenaCardView] = [:]
    private let more = UILabel()
    private let measure = ArenaCardView()

    /// The room the roster takes at its tallest, a card asking a question included.
    var reserve: CGFloat { measure.askingHeight }

    override init(frame: CGRect) {
        super.init(frame: frame)
        scroll.showsHorizontalScrollIndicator = false
        scroll.alwaysBounceHorizontal = true
        scroll.contentInset = UIEdgeInsets(top: 0, left: inset, bottom: 0, right: inset)
        scroll.translatesAutoresizingMaskIntoConstraints = false
        stack.axis = .horizontal
        stack.alignment = .top
        stack.spacing = Theme.Spacing.s
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(scroll)
        scroll.addSubview(stack)
        NSLayoutConstraint.activate([
            scroll.leadingAnchor.constraint(equalTo: leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: trailingAnchor),
            scroll.topAnchor.constraint(equalTo: topAnchor),
            scroll.bottomAnchor.constraint(equalTo: bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor),
            stack.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor),
            stack.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor),
            heightAnchor.constraint(equalTo: stack.heightAnchor),
        ])
        accessibilityContainerType = .list
        more.font = UIFontMetrics(forTextStyle: .caption1).scaledFont(
            for: .systemFont(ofSize: 12, weight: .semibold), maximumPointSize: 18)
        more.adjustsFontForContentSizeCategory = true
        more.textColor = UIColor.white.withAlphaComponent(0.6)
        more.isHidden = true
        stack.addArrangedSubview(more)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// The roster the arena told last, the ones waiting on the person first, then by their place.
    func show(_ roster: [ArenaCard]) {
        let ordered = roster.sorted { a, b in
            a.needsYou != b.needsYou ? a.needsYou : a.slot < b.slot
        }
        guard ordered != shown else { return }
        let order = ordered.map(\.id) != shown.map(\.id)
        shown = ordered
        let live = Set(ordered.map(\.id))
        for (id, card) in cards where !live.contains(id) {
            card.removeFromSuperview()
            cards[id] = nil
        }
        for card in ordered {
            let view = cards[card.id] ?? make(card.id)
            view.configure(card, ask: asks[card.id], action: actions[card.id])
        }
        if order {
            for (index, card) in ordered.enumerated() {
                guard let view = cards[card.id] else { continue }
                stack.insertArrangedSubview(view, at: index)
            }
        }
        settleVisibility()
    }

    /// The running agents with no fight, a seat each after the fighters, and how many more there are.
    func seats(_ chips: [WallChip], more count: Int) {
        more.text = ArenaStands.more(count)
        more.isHidden = more.text == nil
        guard chips != seated else { return settleVisibility() }
        let reorder = chips.map(\.id) != seated.map(\.id)
        seated = chips
        let live = Set(chips.map(\.id))
        for (id, card) in seatCards where !live.contains(id) {
            card.removeFromSuperview()
            seatCards[id] = nil
        }
        for chip in chips {
            let view = seatCards[chip.id] ?? makeSeat(chip.id)
            view.configure(seat: chip)
        }
        if reorder {
            for chip in chips {
                guard let view = seatCards[chip.id] else { continue }
                stack.addArrangedSubview(view)
            }
            stack.addArrangedSubview(more)
        }
        settleVisibility()
    }

    /// Where a fighter's card or a seat stands in the roster, for a popover to point at.
    func frame(of id: String) -> CGRect? {
        guard let card = cards[id] ?? seatCards[id], card.window != nil else { return nil }
        return card.convert(card.bounds, to: self)
    }

    private func settleVisibility() {
        isHidden = shown.isEmpty && seated.isEmpty
    }

    /// What each fighter asks and how its answer stands, from the wall the arena was handed.
    func asks(_ tiles: [WallTile], actions: [String: WatchAction]) {
        var next: [String: AgentAsk] = [:]
        for tile in tiles {
            if let ask = tile.ask { next[tile.id] = ask }
        }
        guard next != asks || actions != self.actions else { return }
        asks = next
        self.actions = actions
        for card in shown {
            cards[card.id]?.configure(card, ask: next[card.id], action: actions[card.id])
        }
    }

    private func make(_ id: String) -> ArenaCardView {
        let view = ArenaCardView()
        view.onPeek = { [weak self] in self?.onPeek?(id) }
        view.onAllow = { [weak self] in self?.onAllow?(id) }
        view.onDeny = { [weak self] in self?.onDeny?(id) }
        view.onAnswer = { [weak self] in self?.onAnswer?(id) }
        cards[id] = view
        stack.insertArrangedSubview(view, at: min(cards.count - 1, stack.arrangedSubviews.count))
        return view
    }

    private func makeSeat(_ id: String) -> ArenaCardView {
        let view = ArenaCardView()
        view.onPeek = { [weak self] in self?.onPeek?(id) }
        seatCards[id] = view
        stack.insertArrangedSubview(view, at: max(0, stack.arrangedSubviews.count - 1))
        return view
    }
}
