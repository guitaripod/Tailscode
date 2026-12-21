import AppKit
import TailscodeCore

/// The Arena lens's roster: a card for every fighter in a row over the stage, the ones waiting on
/// the person first, each with its name, its chat, the share of its window it has left and its
/// move, and the approval it waits on with the buttons that answer it.
@MainActor
final class AgentsArenaRoster: NSStackView {
    var onPeek: ((String) -> Void)?
    var onDecide: ((String, Bool) -> Void)?
    var onOption: ((String, String) -> Void)?
    var onAnswer: ((String) -> Void)?

    private var cards: [String: AgentsArenaCard] = [:]
    private var shown: [ArenaCard] = []
    private var asks: [String: AgentAsk] = [:]
    private var phases: [String: AgentsActions.Phase] = [:]
    private var seated: [WallChip] = []
    private var seatCards: [String: AgentsArenaCard] = [:]
    private let more = NSTextField(labelWithString: "")
    private let measure = AgentsArenaCard()

    /// The room the roster takes at its tallest, a card asking a question included.
    var reserve: CGFloat { measure.askingHeight }

    override init(frame: NSRect) {
        super.init(frame: frame)
        orientation = .horizontal
        alignment = .top
        spacing = 8
        distribution = .fill
        setHuggingPriority(AgentsArenaCard.hug, for: .vertical)
        setAccessibilityRole(.list)
        setAccessibilityLabel(Localized.text("Fighters"))
        more.font = .systemFont(ofSize: 11, weight: .semibold)
        more.textColor = NSColor.white.withAlphaComponent(0.6)
        more.isHidden = true
        addArrangedSubview(more)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func show(_ roster: [ArenaCard]) {
        let ordered = roster.sorted { a, b in a.needsYou != b.needsYou ? a.needsYou : a.slot < b.slot }
        guard ordered != shown else { return }
        let reorder = ordered.map(\.id) != shown.map(\.id)
        shown = ordered
        let live = Set(ordered.map(\.id))
        for (id, card) in cards where !live.contains(id) {
            removeArrangedSubview(card)
            card.removeFromSuperview()
            cards[id] = nil
        }
        for card in ordered {
            let view = cards[card.id] ?? make(card.id)
            view.configure(card, ask: asks[card.id], phase: phases[card.id] ?? .idle)
        }
        if reorder {
            for (index, card) in ordered.enumerated() {
                guard let view = cards[card.id] else { continue }
                removeArrangedSubview(view)
                insertArrangedSubview(view, at: index)
            }
        }
        settleVisibility()
    }

    /// The running agents with no fight, a seat each after the fighters, and how many more there are.
    func seats(_ chips: [WallChip], more count: Int) {
        more.stringValue = ArenaStands.more(count) ?? ""
        more.isHidden = more.stringValue.isEmpty
        guard chips != seated else { return settleVisibility() }
        let reorder = chips.map(\.id) != seated.map(\.id)
        seated = chips
        let live = Set(chips.map(\.id))
        for (id, card) in seatCards where !live.contains(id) {
            removeArrangedSubview(card)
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
                removeArrangedSubview(view)
                addArrangedSubview(view)
            }
            removeArrangedSubview(more)
            addArrangedSubview(more)
        }
        settleVisibility()
    }

    private func settleVisibility() {
        isHidden = shown.isEmpty && seated.isEmpty
    }

    /// The fighters' cards in the order they stand.
    var cardViews: [AgentsArenaCard] { shown.compactMap { cards[$0.id] } }

    /// The seats in the stands, after the fighters.
    var seatViews: [AgentsArenaCard] { seated.compactMap { seatCards[$0.id] } }

    /// Every card's id in the order they stand, fighters then the stands.
    var order: [String] { shown.map(\.id) + seated.map(\.id) }

    /// Lights the card of the agent whose peek is open.
    func highlight(_ key: String?) {
        for (id, card) in cards { card.isSelected = id == key }
        for (id, card) in seatCards { card.isSelected = id == key }
    }

    /// What each fighter asks and how its answer stands.
    func asks(_ tiles: [WallTile], actions: AgentsActions) {
        var next: [String: AgentAsk] = [:]
        var nextPhases: [String: AgentsActions.Phase] = [:]
        for tile in tiles {
            guard let ask = tile.ask else { continue }
            next[tile.id] = ask
            nextPhases[tile.id] = actions.phase(for: tile.id, askID: ask.id)
        }
        guard next != asks || nextPhases != phases else { return }
        asks = next
        phases = nextPhases
        for card in shown {
            cards[card.id]?.configure(card, ask: next[card.id], phase: nextPhases[card.id] ?? .idle)
        }
    }

    private func make(_ id: String) -> AgentsArenaCard {
        let view = AgentsArenaCard()
        view.onPeek = { [weak self] in self?.onPeek?(id) }
        view.onDecide = { [weak self] allow in self?.onDecide?(id, allow) }
        view.onOption = { [weak self] option in self?.onOption?(id, option) }
        view.onAnswer = { [weak self] in self?.onAnswer?(id) }
        cards[id] = view
        insertArrangedSubview(view, at: min(cards.count - 1, arrangedSubviews.count))
        return view
    }

    private func makeSeat(_ id: String) -> AgentsArenaCard {
        let view = AgentsArenaCard()
        view.onPeek = { [weak self] in self?.onPeek?(id) }
        seatCards[id] = view
        insertArrangedSubview(view, at: max(0, arrangedSubviews.count - 1))
        return view
    }
}

/// One fighter's card: a dot in its ink, its name and move, its chat, a bar of the window it has
/// left, and while it waits on the person the whole of what it asks with the answers in place, in
/// the same block the peek holds. A click anywhere else on the card puts its peek in the inspector.
@MainActor
final class AgentsArenaCard: NSView {
    var onPeek: (() -> Void)?
    var onDecide: ((Bool) -> Void)?
    var onOption: ((String) -> Void)?
    var onAnswer: (() -> Void)?

    /// How hard the card's rows hug what they hold: firmly, yet below a label's own hold on its
    /// height, so the label keeps its line and the row takes the tallest of what it holds.
    static let hug = NSLayoutConstraint.Priority(700)
    private static let width: CGFloat = 210
    private static let askWidth: CGFloat = 320

    private let dot = NSView()
    private let name = NSTextField(labelWithString: "")
    private let move = NSTextField(labelWithString: "")
    private let title = NSTextField(labelWithString: "")
    private let track = NSView()
    private let fill = NSView()
    private let left = NSTextField(labelWithString: "")
    private let lead = NSTextField(wrappingLabelWithString: "")
    let block = AgentsAskBlockView()
    private lazy var answer = NSButton(
        title: Localized.text("Answer in chat"), target: self, action: #selector(answerPressed))
    private let askStack = NSStackView()
    private let meter = NSStackView()
    private var widthRule: NSLayoutConstraint!
    private var fillRule: NSLayoutConstraint!
    private var health: Double?
    private var ink = NSColor.white
    private var flash = 0.0
    private var waiting = false

    /// Whether the card holds an ask and its answers.
    var isAsking: Bool { !askStack.isHidden }

    var isSelected = false {
        didSet {
            guard isSelected != oldValue else { return }
            paintEdge()
        }
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.cornerRadius = 12
        layer?.cornerCurve = .continuous
        layer?.borderWidth = 1
        layer?.backgroundColor = NSColor(white: 0.04, alpha: 0.7).cgColor
        dot.wantsLayer = true
        dot.layer?.cornerRadius = 4
        style(name, size: 13, weight: .semibold, alpha: 1)
        style(move, size: 10, weight: .bold, alpha: 1)
        style(title, size: 11, weight: .regular, alpha: 0.7)
        style(left, size: 10, weight: .medium, alpha: 0.7)
        left.font = .monospacedDigitSystemFont(ofSize: 10, weight: .medium)
        move.setContentCompressionResistancePriority(.required, for: .horizontal)
        name.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        title.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        track.wantsLayer = true
        track.layer?.backgroundColor = NSColor.white.withAlphaComponent(0.12).cgColor
        track.layer?.cornerRadius = 2
        fill.wantsLayer = true
        fill.layer?.cornerRadius = 2
        lead.font = .systemFont(ofSize: 12, weight: .semibold)
        lead.textColor = .white
        block.onDecide = { [weak self] allow in self?.onDecide?(allow) }
        block.onOption = { [weak self] option in self?.onOption?(option) }
        answer.bezelStyle = .push
        answer.controlSize = .small
        answer.bezelColor = .controlAccentColor
        assemble()
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        addGestureRecognizer(NSClickGestureRecognizer(target: self, action: #selector(pressed)))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    private func style(_ label: NSTextField, size: CGFloat, weight: NSFont.Weight, alpha: CGFloat) {
        label.font = .systemFont(ofSize: size, weight: weight)
        label.textColor = NSColor.white.withAlphaComponent(alpha)
        label.lineBreakMode = .byTruncatingTail
        label.maximumNumberOfLines = 1
    }

    private func assemble() {
        let head = NSStackView(views: [dot, name, move])
        head.orientation = .horizontal
        head.alignment = .centerY
        head.spacing = 6
        head.distribution = .fill
        head.setHuggingPriority(Self.hug, for: .vertical)
        name.setContentHuggingPriority(.defaultLow, for: .horizontal)
        move.setContentHuggingPriority(.required, for: .horizontal)
        track.addSubview(fill)
        for part in [track, left] as [NSView] { meter.addArrangedSubview(part) }
        meter.orientation = .horizontal
        meter.alignment = .centerY
        meter.spacing = 8
        meter.distribution = .fill
        meter.setHuggingPriority(Self.hug, for: .vertical)
        track.setContentHuggingPriority(.defaultLow, for: .horizontal)
        left.setContentHuggingPriority(.required, for: .horizontal)
        left.setContentCompressionResistancePriority(.required, for: .horizontal)
        askStack.orientation = .vertical
        askStack.alignment = .leading
        askStack.spacing = 6
        askStack.distribution = .fill
        askStack.setHuggingPriority(Self.hug, for: .vertical)
        for part in [lead, block, answer] as [NSView] { askStack.addArrangedSubview(part) }
        let column = NSStackView(views: [head, title, meter, askStack])
        column.orientation = .vertical
        column.alignment = .leading
        column.spacing = 5
        column.distribution = .fill
        column.setHuggingPriority(Self.hug, for: .vertical)
        for part in [column, dot, fill, track] as [NSView] { part.translatesAutoresizingMaskIntoConstraints = false }
        addSubview(column)
        widthRule = widthAnchor.constraint(equalToConstant: Self.width)
        fillRule = fill.widthAnchor.constraint(equalToConstant: 0)
        NSLayoutConstraint.activate([
            widthRule,
            column.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            column.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
            column.topAnchor.constraint(equalTo: topAnchor, constant: 9),
            column.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -9),
            head.widthAnchor.constraint(equalTo: column.widthAnchor),
            meter.widthAnchor.constraint(equalTo: column.widthAnchor),
            askStack.widthAnchor.constraint(equalTo: column.widthAnchor),
            lead.widthAnchor.constraint(equalTo: askStack.widthAnchor),
            block.widthAnchor.constraint(equalTo: askStack.widthAnchor),
            dot.widthAnchor.constraint(equalToConstant: 8),
            dot.heightAnchor.constraint(equalToConstant: 8),
            track.heightAnchor.constraint(equalToConstant: 4),
            fill.leadingAnchor.constraint(equalTo: track.leadingAnchor),
            fill.topAnchor.constraint(equalTo: track.topAnchor),
            fill.bottomAnchor.constraint(equalTo: track.bottomAnchor),
            fillRule,
        ])
    }

    /// How tall a card asking a two-line question stands, which the arena keeps its ground clear of.
    var askingHeight: CGFloat {
        let line = { (font: NSFont?) -> CGFloat in
            guard let font else { return 14 }
            return ceil(font.ascender - font.descender + font.leading)
        }
        let code = NSLayoutManager().defaultLineHeight(for: MacTheme.Ramp.font(.code))
        return 18 + line(name.font) + 5 + line(title.font) + 5 + max(4, line(left.font)) + 5
            + line(lead.font) + 6 + code * 2 + 16 + 6 + 28
    }

    override func layout() {
        super.layout()
        placeFill()
    }

    private func placeFill() {
        let share = health.map { CGFloat(max(0, min(1, $0))) } ?? 0
        let width = track.bounds.width * share
        if abs(fillRule.constant - width) > 0.5 { fillRule.constant = width }
    }

    func configure(_ card: ArenaCard, ask: AgentAsk?, phase: AgentsActions.Phase) {
        meter.isHidden = false
        health = card.health
        let ink = NSColor(red: card.ink.red, green: card.ink.green, blue: card.ink.blue, alpha: 1)
        dot.layer?.backgroundColor = ink.cgColor
        fill.layer?.backgroundColor = ink.cgColor
        name.stringValue = card.name
        title.stringValue = card.title
        let moveTitle = card.move.title
        move.stringValue = moveTitle?.uppercased() ?? ""
        move.textColor = ink
        move.isHidden = moveTitle == nil
        left.stringValue = card.health.map(Self.percent) ?? "—"
        let waiting = card.needsYou && ask != nil
        self.ink = ink
        self.waiting = waiting
        flash = card.flash
        paintEdge()
        widthRule.constant = waiting ? Self.askWidth : Self.width
        askStack.isHidden = !waiting
        if let ask, waiting { configureAsk(ask, phase: phase) }
        needsLayout = true
        speak(card, ask: waiting ? ask : nil)
    }

    /// A running agent with no fight: its chat, what it is doing, and the stands it sits in.
    func configure(seat chip: WallChip) {
        let ink = NSColor.white.withAlphaComponent(0.45)
        dot.layer?.backgroundColor = ink.cgColor
        name.stringValue = chip.title
        title.stringValue = chip.words
        move.stringValue = ArenaStands.label.uppercased()
        move.textColor = ink
        move.isHidden = false
        meter.isHidden = true
        askStack.isHidden = true
        health = nil
        self.ink = ink
        waiting = false
        flash = 0
        paintEdge()
        widthRule.constant = Self.width
        setAccessibilityLabel(ArenaStands.spoken(chip))
        setAccessibilityCustomActions([])
    }

    private func paintEdge() {
        let edge: NSColor
        if isSelected {
            edge = .controlAccentColor
        } else if waiting {
            edge = .systemOrange
        } else {
            edge = ink.withAlphaComponent(0.28 + 0.6 * flash)
        }
        layer?.borderColor = edge.cgColor
        layer?.borderWidth = isSelected || waiting ? 2 : 1
        setAccessibilitySelected(isSelected)
    }

    private func configureAsk(_ ask: AgentAsk, phase: AgentsActions.Phase) {
        lead.stringValue = ask.lead
        block.configure(ask: ask, phase: phase, away: false, note: nil)
        answer.isHidden = ask.isApproval || !ask.options.isEmpty
    }

    private static func percent(_ share: Double) -> String {
        max(0, min(1, share)).formatted(.percent.precision(.fractionLength(0)))
    }

    /// What VoiceOver reads for the card, and the answers it offers as actions.
    private func speak(_ card: ArenaCard, ask: AgentAsk?) {
        var parts = [card.name, card.title, card.status]
        if let health = card.health {
            parts.append(Localized.text("%@ of its window left", Self.percent(health)))
        }
        if let title = card.move.title { parts.append(title) }
        if let ask { parts.append(ask.object ?? ask.lead) }
        setAccessibilityLabel(parts.filter { !$0.isEmpty }.joined(separator: ", "))
        var answers: [NSAccessibilityCustomAction] = []
        if let ask, ask.isApproval {
            answers.append(NSAccessibilityCustomAction(name: Localized.text("Approve")) { [weak self] in
                self?.onDecide?(true)
                return true
            })
            answers.append(NSAccessibilityCustomAction(name: Localized.text("Deny")) { [weak self] in
                self?.onDecide?(false)
                return true
            })
        } else if let ask, !ask.options.isEmpty {
            for option in ask.options {
                answers.append(NSAccessibilityCustomAction(name: option) { [weak self] in
                    self?.onOption?(option)
                    return true
                })
            }
        } else if ask != nil {
            answers.append(NSAccessibilityCustomAction(name: Localized.text("Answer in chat")) { [weak self] in
                self?.onAnswer?()
                return true
            })
        }
        setAccessibilityCustomActions(answers)
    }

    override func accessibilityPerformPress() -> Bool {
        onPeek?()
        return true
    }

    @objc private func pressed() { onPeek?() }
    @objc private func answerPressed() { onAnswer?() }
}
