import TailscodeCore
import UIKit

/// The live stage at the top of the Power page: a small screen with an agent in its list, the same
/// one at the head of its chat, a prompt box to send from and the keyboard it is written on, all drawn
/// by the very views the app draws them with. A level picked on the keyboard is answered by it, the
/// box and the card's edge as in a chat, Send lifts the agent out to transform inside it, and a
/// control let go is played on it, so every choice on the page is seen before it is met.
@MainActor
final class PowerStageView: UIView {
    private let card = UIView()
    private let scene = UIView()
    private let rail = UIView()
    private let chat = UIView()
    /// The part of the chat over its box, which the agent powers up in so its name is called out clear
    /// of the box's words.
    private let air = UIView()
    private let box = UIView()
    private let ring = PowerRingView()
    private let row = AgentFaceView(size: .list(36))
    private let head = AgentFaceView(size: .header)
    private let level = UILabel()
    private let name = UILabel()
    private let sendButton = UIButton(configuration: .filled())
    private let keys = PowerDeckView(isDrawn: true)
    /// The levels where the person has the keyboard's own turned off.
    private let picker = UISegmentedControl(items: PowerBoard.levels.map(\.effort))
    private var keysHeight: NSLayoutConstraint?
    private lazy var aura = ComposerAura(around: ring, cornerRadius: Metrics.box / 2)
    /// What only a list with room for words shows beside its faces.
    private var railWords: [UIView] = []
    private var railWidth: NSLayoutConstraint?
    /// The level the box stands at, which the next send goes out at.
    private(set) var tier = PowerTier.top
    /// Told of every level picked, for whatever else on the page shows one.
    var onPick: ((PowerTier) -> Void)?
    /// Whether the page has room for the keyboard's row of levels and none of the keys under it.
    var isShort = false {
        didSet { if isShort != oldValue { fit() } }
    }

    private enum Metrics {
        static let corners: CGFloat = 22, box: CGFloat = 44, height: CGFloat = 226, board: CGFloat = 60
        static let narrow: CGFloat = 60, wide: CGFloat = 190
    }

    private static let seed = "power-stage"

    override init(frame: CGRect) {
        super.init(frame: frame)
        maximumContentSizeCategory = .extraLarge
        build()
        ring.onLayout = { [weak self] in self?.aura.layout() }
        aura.surface = TransformationStage.Surface(frame: card, content: scene, corners: Metrics.corners)
        aura.keyboard = keys
        for face in [head, row] { show(face, at: tier) }
        aura.wear(tier)
        fit()
        stand()
        say()
        registerForTraitChanges([UITraitUserInterfaceStyle.self, ThemeIdentityTrait.self]) { (stage: PowerStageView, _) in
            stage.edge()
            stage.say()
        }
        edge()
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        let isWide = bounds.width >= 560
        railWidth?.constant = isWide ? Metrics.wide : Metrics.narrow
        for words in railWords { words.isHidden = !isWide }
    }

    /// Everything on the stage as power is set now, at once, for a hand still on a control.
    func refresh() {
        aura.dress()
        head.dress()
        row.dress()
        stand()
        say()
    }

    /// Stands the agent there in the icon it wears now.
    func wear() {
        for face in [head, row] { show(face, at: tier) }
        stand()
    }

    private func fit() {
        let below = isShort ? 0 : Metrics.board
        keysHeight?.constant = CGFloat(KeyboardFinish.of(traitCollection).build.height) + below
        keys.stand(over: below, lower: Metrics.corners)
    }

    /// Has the levels on the stage's keyboard, or over it in a plain row while the keyboard shows none.
    private func stand() {
        let isOn = Power.current.isOn(.keys)
        let deck = isOn ? PowerDeck.stage(at: tier) : nil
        keys.show(
            deck.map { deck in
                PowerDeckView.Content(
                    deck: deck, crest: PowerBoard.crest(tier), seed: Self.seed, effort: deck.lit.flatMap { deck.keys[$0].level })
            })
        picker.isHidden = isOn
    }

    func pick(_ next: PowerTier) {
        guard next != tier else { return }
        let old = tier
        tier = next
        aura.wear(next)
        stand()
        aura.answer(from: old, moved: true, box: box)
        picker.selectedSegmentIndex = PowerBoard.levels.firstIndex { $0.tier == next } ?? UISegmentedControl.noSegment
        say()
        onPick?(next)
    }

    /// Sends the message on the stage: its agent powers up from rest to the level picked, however
    /// often it is asked. `heard` plays the sound of it whether or not the sounds are on.
    func send(heard: Bool = false) {
        let power = Power.current
        for face in [head, row] { show(face, at: tier) }
        if let move = power.moment(from: .rest, to: tier) {
            let lift = TransformationLift.Face(
                view: head, before: PowerBoard.crest(.rest), after: PowerBoard.crest(tier), icon: PowerBoard.working,
                seed: Self.seed)
            TransformationStage.play(move, on: aura.surface, box: box, aura: aura, lift: lift, over: air)
        }
        if heard || power.isOn(.sound) { AuraSpeaker.shared.audition(power.sounded(tier)) }
    }

    /// Plays what a control that was let go turned; one whose area stands on the stage the whole time
    /// has already been seen.
    func play(_ trial: PowerBoard.Trial?) {
        switch trial {
        case .pick:
            aura.answer(from: .rest, moved: true, box: box)
            keys.land(from: .rest)
        case .send: send()
        case .hear, nil: break
        }
    }

    private func show(_ face: AgentFaceView, at tier: PowerTier) {
        face.show(PowerBoard.crest(tier), icon: PowerBoard.working, seed: Self.seed)
    }

    /// The level in the box, as its effort is asked for, and what the style calls it.
    private func say() {
        level.text = PowerBoard.levels.first { $0.tier == tier }?.effort
        let called = Power.current.callout(tier, dark: traitCollection.userInterfaceStyle == .dark)
        name.text = called?.title
        name.isHidden = called == nil
        if let called { name.textColor = ComposerAura.ui(called.ink) }
        picker.accessibilityValue = called?.title
    }

    private func edge() { card.layer.borderColor = Theme.Color.separator.resolvedColor(with: traitCollection).cgColor }

    private func build() {
        for view in [card, scene, rail, chat, box, ring, row, head, keys, picker] as [UIView] {
            view.translatesAutoresizingMaskIntoConstraints = false
        }
        card.backgroundColor = Theme.Color.background
        card.layer.cornerRadius = Metrics.corners
        card.layer.cornerCurve = .continuous
        card.layer.borderWidth = 1
        card.clipsToBounds = true
        picker.apportionsSegmentWidthsByContent = true
        picker.selectedSegmentIndex = PowerBoard.levels.count - 1
        picker.addAction(
            UIAction { [weak self] _ in
                guard let self, PowerBoard.levels.indices.contains(self.picker.selectedSegmentIndex) else { return }
                self.pick(PowerBoard.levels[self.picker.selectedSegmentIndex].tier)
            }, for: .valueChanged)
        keys.onPick = { [weak self] level in
            guard let picked = PowerBoard.levels.first(where: { $0.effort == level }) else { return }
            self?.pick(picked.tier)
        }
        let hint = UILabel()
        hint.translatesAutoresizingMaskIntoConstraints = false
        hint.text = PowerBoard.Words.stage
        hint.font = Theme.Ramp.font(.panelFootnote)
        hint.textColor = Theme.Color.secondaryLabel
        hint.textAlignment = .center
        hint.numberOfLines = 0
        addSubview(card)
        addSubview(hint)
        for view in [scene, keys, picker] as [UIView] { card.addSubview(view) }
        scene.addSubview(rail)
        scene.addSubview(chat)
        buildRail()
        buildChat()
        let railWidth = rail.widthAnchor.constraint(equalToConstant: Metrics.narrow)
        self.railWidth = railWidth
        let keysHeight = keys.heightAnchor.constraint(equalToConstant: 0)
        self.keysHeight = keysHeight
        NSLayoutConstraint.activate([
            card.topAnchor.constraint(equalTo: topAnchor),
            card.leadingAnchor.constraint(equalTo: leadingAnchor),
            card.trailingAnchor.constraint(equalTo: trailingAnchor),
            keysHeight,
            keys.leadingAnchor.constraint(equalTo: card.leadingAnchor),
            keys.trailingAnchor.constraint(equalTo: card.trailingAnchor),
            keys.bottomAnchor.constraint(equalTo: card.bottomAnchor),
            picker.centerYAnchor.constraint(equalTo: keys.topAnchor, constant: 22),
            picker.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 12),
            picker.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -12),
            hint.topAnchor.constraint(equalTo: card.bottomAnchor, constant: Theme.Spacing.s),
            hint.leadingAnchor.constraint(equalTo: leadingAnchor),
            hint.trailingAnchor.constraint(equalTo: trailingAnchor),
            hint.bottomAnchor.constraint(equalTo: bottomAnchor),
            scene.topAnchor.constraint(equalTo: card.topAnchor),
            scene.heightAnchor.constraint(equalToConstant: Metrics.height),
            scene.bottomAnchor.constraint(equalTo: keys.topAnchor),
            scene.leadingAnchor.constraint(equalTo: card.leadingAnchor),
            scene.trailingAnchor.constraint(equalTo: card.trailingAnchor),
            railWidth,
            rail.topAnchor.constraint(equalTo: scene.topAnchor),
            rail.bottomAnchor.constraint(equalTo: scene.bottomAnchor),
            rail.leadingAnchor.constraint(equalTo: scene.leadingAnchor),
            chat.topAnchor.constraint(equalTo: scene.topAnchor),
            chat.bottomAnchor.constraint(equalTo: scene.bottomAnchor),
            chat.leadingAnchor.constraint(equalTo: rail.trailingAnchor),
            chat.trailingAnchor.constraint(equalTo: scene.trailingAnchor),
        ])
    }

    /// A list with the agent's row lit among others, its words drawn as bars so nothing on it reads as
    /// something to open.
    private func buildRail() {
        rail.backgroundColor = Theme.Color.secondaryBackground
        let lit = UIView()
        lit.translatesAutoresizingMaskIntoConstraints = false
        lit.backgroundColor = Theme.Color.accent.withAlphaComponent(0.14)
        lit.layer.cornerRadius = 12
        lit.layer.cornerCurve = .continuous
        rail.addSubview(lit)
        rail.addSubview(row)
        let words = Self.lines(92, 60)
        rail.addSubview(words)
        railWords = [words]
        NSLayoutConstraint.activate([
            lit.topAnchor.constraint(equalTo: rail.topAnchor, constant: 6),
            lit.leadingAnchor.constraint(equalTo: rail.leadingAnchor, constant: 6),
            lit.trailingAnchor.constraint(equalTo: rail.trailingAnchor, constant: -6),
            lit.heightAnchor.constraint(equalToConstant: 56),
            row.centerXAnchor.constraint(equalTo: rail.leadingAnchor, constant: Metrics.narrow / 2),
            row.centerYAnchor.constraint(equalTo: lit.centerYAnchor, constant: 3),
            words.leadingAnchor.constraint(equalTo: rail.leadingAnchor, constant: Metrics.narrow),
            words.centerYAnchor.constraint(equalTo: lit.centerYAnchor),
        ])
        var above: UIView = lit
        for (first, second) in [(78, 100), (104, 54), (70, 86)] as [(CGFloat, CGFloat)] {
            let mark = Self.bar(width: 26, height: 26), words = Self.lines(first, second)
            rail.addSubview(mark)
            rail.addSubview(words)
            railWords.append(words)
            NSLayoutConstraint.activate([
                mark.topAnchor.constraint(equalTo: above.bottomAnchor, constant: above === lit ? 14 : 22),
                mark.centerXAnchor.constraint(equalTo: rail.leadingAnchor, constant: Metrics.narrow / 2),
                words.leadingAnchor.constraint(equalTo: rail.leadingAnchor, constant: Metrics.narrow),
                words.centerYAnchor.constraint(equalTo: mark.centerYAnchor),
            ])
            above = mark
        }
    }

    private func buildChat() {
        let title = Self.bar(width: 118, height: 8), rule = UIView(), edge = UIView()
        let words = UIStackView(arrangedSubviews: [196, 226, 148].map { Self.bar(width: $0, height: 7) })
        words.axis = .vertical
        words.alignment = .leading
        words.spacing = 9
        for line in [rule, edge] { line.backgroundColor = Theme.Color.separator }
        for view in [rule, edge, words] as [UIView] { view.translatesAutoresizingMaskIntoConstraints = false }
        box.backgroundColor = Theme.Color.secondaryBackground
        box.layer.cornerRadius = Metrics.box / 2
        box.layer.cornerCurve = .continuous
        ring.isUserInteractionEnabled = false
        air.isUserInteractionEnabled = false
        air.translatesAutoresizingMaskIntoConstraints = false
        for view in [air, words, head, title, rule, edge, box] as [UIView] { chat.addSubview(view) }
        buildBox()
        let hair = 1 / max(1, traitCollection.displayScale)
        NSLayoutConstraint.activate([
            edge.leadingAnchor.constraint(equalTo: chat.leadingAnchor),
            edge.topAnchor.constraint(equalTo: chat.topAnchor),
            edge.bottomAnchor.constraint(equalTo: chat.bottomAnchor),
            edge.widthAnchor.constraint(equalToConstant: hair),
            head.leadingAnchor.constraint(equalTo: chat.leadingAnchor, constant: 14),
            head.centerYAnchor.constraint(equalTo: chat.topAnchor, constant: 33),
            title.leadingAnchor.constraint(equalTo: head.trailingAnchor, constant: 12),
            title.centerYAnchor.constraint(equalTo: chat.topAnchor, constant: 33),
            rule.topAnchor.constraint(equalTo: chat.topAnchor, constant: 62),
            rule.leadingAnchor.constraint(equalTo: chat.leadingAnchor),
            rule.trailingAnchor.constraint(equalTo: chat.trailingAnchor),
            rule.heightAnchor.constraint(equalToConstant: hair),
            words.topAnchor.constraint(equalTo: rule.bottomAnchor, constant: 16),
            words.leadingAnchor.constraint(equalTo: chat.leadingAnchor, constant: 16),
            air.topAnchor.constraint(equalTo: chat.topAnchor, constant: 14),
            air.bottomAnchor.constraint(equalTo: box.topAnchor),
            air.leadingAnchor.constraint(equalTo: chat.leadingAnchor),
            air.trailingAnchor.constraint(equalTo: chat.trailingAnchor),
            box.leadingAnchor.constraint(equalTo: chat.leadingAnchor, constant: 12),
            box.trailingAnchor.constraint(equalTo: chat.trailingAnchor, constant: -12),
            box.bottomAnchor.constraint(equalTo: chat.bottomAnchor, constant: -12),
            box.heightAnchor.constraint(equalToConstant: Metrics.box),
        ])
    }

    private func buildBox() {
        level.font = Theme.Ramp.font(.hint)
        level.textColor = Theme.Color.secondaryLabel
        name.font = .systemFont(ofSize: level.font.pointSize + 1, weight: .bold)
        name.adjustsFontSizeToFitWidth = true
        name.minimumScaleFactor = 0.7
        level.setContentCompressionResistancePriority(.required, for: .horizontal)
        let words = UIStackView(arrangedSubviews: [level, name])
        words.alignment = .firstBaseline
        words.spacing = 7
        words.translatesAutoresizingMaskIntoConstraints = false
        sendButton.translatesAutoresizingMaskIntoConstraints = false
        var look = UIButton.Configuration.filled()
        look.cornerStyle = .capsule
        look.baseBackgroundColor = Theme.Color.accent
        look.baseForegroundColor = Theme.Color.onAccent
        look.image = UIImage(systemName: "arrow.up")
        look.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(pointSize: 14, weight: .bold)
        look.contentInsets = .zero
        sendButton.configuration = look
        sendButton.accessibilityLabel = PowerBoard.Words.send
        sendButton.addAction(UIAction { [weak self] _ in self?.send() }, for: .primaryActionTriggered)
        for view in [words, ring, sendButton] as [UIView] { box.addSubview(view) }
        NSLayoutConstraint.activate([
            words.leadingAnchor.constraint(equalTo: box.leadingAnchor, constant: 16),
            words.centerYAnchor.constraint(equalTo: box.centerYAnchor),
            words.trailingAnchor.constraint(lessThanOrEqualTo: sendButton.leadingAnchor, constant: -8),
            sendButton.trailingAnchor.constraint(equalTo: box.trailingAnchor, constant: -6),
            sendButton.centerYAnchor.constraint(equalTo: box.centerYAnchor),
            sendButton.widthAnchor.constraint(equalToConstant: 44),
            sendButton.heightAnchor.constraint(equalToConstant: 32),
            ring.topAnchor.constraint(equalTo: box.topAnchor),
            ring.bottomAnchor.constraint(equalTo: box.bottomAnchor),
            ring.leadingAnchor.constraint(equalTo: box.leadingAnchor),
            ring.trailingAnchor.constraint(equalTo: box.trailingAnchor),
        ])
    }

    private static func bar(width: CGFloat, height: CGFloat) -> UIView {
        let bar = UIView()
        bar.translatesAutoresizingMaskIntoConstraints = false
        bar.backgroundColor = Theme.Color.label.withAlphaComponent(0.12)
        bar.layer.cornerRadius = height / 2
        bar.heightAnchor.constraint(equalToConstant: height).isActive = true
        let wide = bar.widthAnchor.constraint(equalToConstant: width)
        wide.priority = .defaultHigh
        wide.isActive = true
        return bar
    }

    private static func lines(_ first: CGFloat, _ second: CGFloat) -> UIView {
        let lines = UIStackView(arrangedSubviews: [bar(width: first, height: 7), bar(width: second, height: 7)])
        lines.translatesAutoresizingMaskIntoConstraints = false
        lines.axis = .vertical
        lines.alignment = .leading
        lines.spacing = 7
        return lines
    }
}

/// What the stage's box wears its ring on, told each time it is laid out, since the box is laid out
/// after the stage it stands on.
private final class PowerRingView: UIView {
    var onLayout: (() -> Void)?

    override func layoutSubviews() {
        super.layoutSubviews()
        onLayout?()
    }
}
