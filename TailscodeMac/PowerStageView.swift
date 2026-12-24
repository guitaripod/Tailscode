import AppKit
import TailscodeCore

/// The live stage at the top of the Power page: a small window with an agent in its list, the same
/// one at the head of its chat and a prompt box to send from, all drawn by the very views the app
/// draws them with. A level picked is answered by the box and the card's edge as in a chat, Send
/// lifts the agent out to transform inside it, and a control let go is played on it, so every choice
/// on the page is seen before it is met.
@MainActor
final class PowerStageView: NSView {
    private let card = PowerPlate(MacTheme.Color.canvas, radius: Metrics.corners, edged: true)
    private let scene = NSView()
    private let rail = PowerPlate(MacTheme.Color.canvasRaised)
    private let chat = NSView()
    /// The part of the chat over its box, which the agent powers up in so its name is called out clear
    /// of the box's words.
    private let air = NSView()
    private let box = PowerPlate(MacTheme.Color.canvasRaised, radius: Metrics.box / 2)
    private let row = AgentFaceView(size: .list)
    private let head = AgentFaceView(size: .header)
    private let level = NSTextField(labelWithString: "")
    private let name = NSTextField(labelWithString: "")
    private let picker = NSSegmentedControl(
        labels: PowerBoard.levels.map(\.effort), trackingMode: .selectOne, target: nil, action: nil)
    private let aura: ComposerAura
    /// The level the box stands at, which the next send goes out at.
    private(set) var tier = PowerTier.top
    /// Told of every level picked, for whatever else on the page shows one.
    var onPick: ((PowerTier) -> Void)?

    private enum Metrics {
        static let corners: CGFloat = 16, box: CGFloat = 36, height: CGFloat = 208
        static let rail: CGFloat = 176, row: CGFloat = 44, bar: CGFloat = 48
    }

    private static let seed = "power-stage"

    init() {
        aura = ComposerAura(around: box, cornerRadius: Metrics.box / 2)
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        build()
        box.onLayout = { [weak self] in self?.aura.layout() }
        aura.surface = TransformationStage.Surface(frame: card, corners: Metrics.corners)
        for face in [head, row] { show(face, at: tier) }
        aura.wear(tier)
        say()
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        aura.layout()
        say()
    }

    /// Everything on the stage as power is set now, at once, for a hand still on a control.
    func refresh() {
        aura.dress()
        head.dress()
        row.dress()
        say()
    }

    /// Stands the agent there in the icon it wears now.
    func wear() {
        for face in [head, row] { show(face, at: tier) }
    }

    func pick(_ next: PowerTier) {
        guard next != tier else { return }
        let old = tier
        tier = next
        aura.wear(next)
        aura.answer(from: old, moved: true)
        picker.selectedSegment = PowerBoard.levels.firstIndex { $0.tier == next } ?? -1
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
                seed: Self.seed, pane: air)
            TransformationStage.play(move, on: aura.surface, box: box, aura: aura, lift: lift)
        }
        if heard, !power.isOn(.sound) { MacAuraSpeaker.shared.audition(power.sounded(tier)) }
    }

    /// Plays what a control that was let go turned; one whose area stands on the stage the whole time
    /// has already been seen.
    func play(_ trial: PowerBoard.Trial?) {
        switch trial {
        case .pick: aura.answer(from: .rest, moved: true)
        case .send: send()
        case .hear, nil: break
        }
    }

    private func show(_ face: AgentFaceView, at tier: PowerTier) {
        face.show(PowerBoard.crest(tier), icon: PowerBoard.working, seed: Self.seed)
    }

    /// The level in the box, as its effort is asked for, and what the style calls it.
    private func say() {
        level.stringValue = PowerBoard.levels.first { $0.tier == tier }?.effort ?? ""
        let called = Power.current.callout(tier, dark: effectiveAppearance.isDark)
        name.stringValue = called?.title ?? ""
        name.isHidden = called == nil
        if let called { name.textColor = ComposerAura.color(called.ink) }
        picker.setAccessibilityValueDescription(called?.title)
    }

    @objc private func picked() {
        guard PowerBoard.levels.indices.contains(picker.selectedSegment) else { return }
        pick(PowerBoard.levels[picker.selectedSegment].tier)
    }

    @objc private func sendPressed() { send() }

    private func build() {
        for view in [scene, chat] as [NSView] {
            view.wantsLayer = true
            view.translatesAutoresizingMaskIntoConstraints = false
        }
        picker.translatesAutoresizingMaskIntoConstraints = false
        picker.segmentDistribution = .fillProportionally
        picker.setContentCompressionResistancePriority(
            .init(MacTheme.Layout.belowWindowSize.rawValue - 1), for: .horizontal)
        picker.selectedSegment = PowerBoard.levels.count - 1
        picker.target = self
        picker.action = #selector(picked)
        picker.setAccessibilityLabel(PowerBoard.Words.stage)
        let hint = MacDialogs.detailLabel(PowerBoard.Words.stage, wraps: true)
        hint.alignment = .center
        hint.translatesAutoresizingMaskIntoConstraints = false
        addSubview(card)
        addSubview(picker)
        addSubview(hint)
        card.addSubview(scene)
        scene.addSubview(rail)
        scene.addSubview(chat)
        buildRail()
        buildChat()
        NSLayoutConstraint.activate([
            card.topAnchor.constraint(equalTo: topAnchor),
            card.leadingAnchor.constraint(equalTo: leadingAnchor),
            card.trailingAnchor.constraint(equalTo: trailingAnchor),
            card.heightAnchor.constraint(equalToConstant: Metrics.height),
            picker.topAnchor.constraint(equalTo: card.bottomAnchor, constant: MacTheme.Spacing.m),
            picker.leadingAnchor.constraint(equalTo: leadingAnchor),
            picker.trailingAnchor.constraint(equalTo: trailingAnchor),
            hint.topAnchor.constraint(equalTo: picker.bottomAnchor, constant: 6),
            hint.leadingAnchor.constraint(equalTo: leadingAnchor),
            hint.trailingAnchor.constraint(equalTo: trailingAnchor),
            hint.bottomAnchor.constraint(equalTo: bottomAnchor),
            rail.widthAnchor.constraint(equalToConstant: Metrics.rail),
            rail.leadingAnchor.constraint(equalTo: scene.leadingAnchor),
            chat.leadingAnchor.constraint(equalTo: rail.trailingAnchor),
            chat.trailingAnchor.constraint(equalTo: scene.trailingAnchor),
            scene.leadingAnchor.constraint(equalTo: card.leadingAnchor),
            scene.trailingAnchor.constraint(equalTo: card.trailingAnchor),
        ])
        for (inner, outer) in [(scene, card), (rail, scene), (chat, scene)] as [(NSView, NSView)] {
            inner.topAnchor.constraint(equalTo: outer.topAnchor).isActive = true
            inner.bottomAnchor.constraint(equalTo: outer.bottomAnchor).isActive = true
        }
    }

    /// A list with the agent's row lit among others, its words drawn as bars so nothing on it reads as
    /// something to open.
    private func buildRail() {
        let lit = PowerPlate(MacTheme.Color.accent.withAlphaComponent(0.16), radius: 8)
        for view in [lit, row] as [NSView] { rail.addSubview(view) }
        var above: NSView = lit
        NSLayoutConstraint.activate([
            lit.topAnchor.constraint(equalTo: rail.topAnchor, constant: 8),
            lit.leadingAnchor.constraint(equalTo: rail.leadingAnchor, constant: 6),
            lit.trailingAnchor.constraint(equalTo: rail.trailingAnchor, constant: -6),
            lit.heightAnchor.constraint(equalToConstant: Metrics.row),
            row.centerXAnchor.constraint(equalTo: rail.leadingAnchor, constant: 28),
            row.centerYAnchor.constraint(equalTo: lit.centerYAnchor, constant: 1),
        ])
        for (index, wide) in [(86.0, 58.0), (72, 96), (98, 50), (66, 80)].enumerated() {
            let words = Self.lines(wide.0, wide.1)
            rail.addSubview(words)
            words.leadingAnchor.constraint(equalTo: rail.leadingAnchor, constant: 52).isActive = true
            guard index > 0 else {
                words.centerYAnchor.constraint(equalTo: lit.centerYAnchor).isActive = true
                continue
            }
            let mark = Self.bar(width: 18, height: 18)
            rail.addSubview(mark)
            NSLayoutConstraint.activate([
                mark.topAnchor.constraint(equalTo: above.bottomAnchor, constant: above === lit ? 16 : 24),
                mark.centerXAnchor.constraint(equalTo: rail.leadingAnchor, constant: 28),
                words.centerYAnchor.constraint(equalTo: mark.centerYAnchor),
            ])
            above = mark
        }
    }

    private func buildChat() {
        let title = Self.bar(width: 118, height: 7)
        let rule = PowerPlate(MacTheme.Color.separator), edge = PowerPlate(MacTheme.Color.separator)
        let words = NSStackView(views: [214, 262, 158].map { Self.bar(width: $0, height: 6) })
        words.orientation = .vertical
        words.alignment = .leading
        words.spacing = 8
        words.translatesAutoresizingMaskIntoConstraints = false
        air.translatesAutoresizingMaskIntoConstraints = false
        for view in [air, words, title, head, rule, edge, box] as [NSView] { chat.addSubview(view) }
        buildBox()
        NSLayoutConstraint.activate([
            edge.leadingAnchor.constraint(equalTo: chat.leadingAnchor),
            edge.topAnchor.constraint(equalTo: chat.topAnchor),
            edge.bottomAnchor.constraint(equalTo: chat.bottomAnchor),
            edge.widthAnchor.constraint(equalToConstant: 1),
            head.leadingAnchor.constraint(equalTo: chat.leadingAnchor, constant: 16),
            head.centerYAnchor.constraint(equalTo: chat.topAnchor, constant: Metrics.bar / 2 + 1),
            title.leadingAnchor.constraint(equalTo: head.trailingAnchor, constant: 12),
            title.centerYAnchor.constraint(equalTo: chat.topAnchor, constant: Metrics.bar / 2),
            rule.topAnchor.constraint(equalTo: chat.topAnchor, constant: Metrics.bar),
            rule.leadingAnchor.constraint(equalTo: chat.leadingAnchor),
            rule.trailingAnchor.constraint(equalTo: chat.trailingAnchor),
            rule.heightAnchor.constraint(equalToConstant: 1),
            words.topAnchor.constraint(equalTo: rule.bottomAnchor, constant: 18),
            words.leadingAnchor.constraint(equalTo: chat.leadingAnchor, constant: 18),
            air.topAnchor.constraint(equalTo: chat.topAnchor, constant: 10),
            air.bottomAnchor.constraint(equalTo: box.topAnchor),
            air.leadingAnchor.constraint(equalTo: chat.leadingAnchor),
            air.trailingAnchor.constraint(equalTo: chat.trailingAnchor),
            box.leadingAnchor.constraint(equalTo: chat.leadingAnchor, constant: 14),
            box.trailingAnchor.constraint(equalTo: chat.trailingAnchor, constant: -14),
            box.bottomAnchor.constraint(equalTo: chat.bottomAnchor, constant: -14),
            box.heightAnchor.constraint(equalToConstant: Metrics.box),
        ])
    }

    private func buildBox() {
        level.font = MacTheme.Ramp.font(.hint)
        level.textColor = MacTheme.Color.secondaryLabel
        name.font = .systemFont(ofSize: (level.font?.pointSize ?? 11) + 1, weight: .bold)
        let words = NSStackView(views: [level, name])
        words.alignment = .firstBaseline
        words.spacing = 6
        words.translatesAutoresizingMaskIntoConstraints = false
        let arrow = NSImage(systemSymbolName: "arrow.up", accessibilityDescription: nil)?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 12, weight: .bold))
        let send = NSButton(image: arrow ?? NSImage(), target: self, action: #selector(sendPressed))
        send.translatesAutoresizingMaskIntoConstraints = false
        send.bezelStyle = .glass
        send.borderShape = .circle
        send.bezelColor = MacTheme.Color.accent
        send.contentTintColor = MacTheme.Color.onAccent
        send.setAccessibilityLabel(PowerBoard.Words.send)
        send.toolTip = PowerBoard.Words.send
        for view in [words, send] as [NSView] { box.addSubview(view) }
        NSLayoutConstraint.activate([
            words.leadingAnchor.constraint(equalTo: box.leadingAnchor, constant: 14),
            words.centerYAnchor.constraint(equalTo: box.centerYAnchor),
            words.trailingAnchor.constraint(lessThanOrEqualTo: send.leadingAnchor, constant: -8),
            send.trailingAnchor.constraint(equalTo: box.trailingAnchor, constant: -5),
            send.centerYAnchor.constraint(equalTo: box.centerYAnchor),
            send.widthAnchor.constraint(equalToConstant: 26),
            send.heightAnchor.constraint(equalToConstant: 26),
        ])
    }

    private static func bar(width: CGFloat, height: CGFloat) -> NSView {
        let bar = PowerPlate(MacTheme.Color.label.withAlphaComponent(0.13), radius: height / 2)
        bar.heightAnchor.constraint(equalToConstant: height).isActive = true
        let wide = bar.widthAnchor.constraint(equalToConstant: width)
        wide.priority = .defaultHigh
        wide.isActive = true
        return bar
    }

    private static func lines(_ first: CGFloat, _ second: CGFloat) -> NSView {
        let lines = NSStackView(views: [bar(width: first, height: 6), bar(width: second, height: 6)])
        lines.translatesAutoresizingMaskIntoConstraints = false
        lines.orientation = .vertical
        lines.alignment = .leading
        lines.spacing = 6
        return lines
    }
}

/// A flat plate of one theme colour, its corners as round as it is asked for, with a hairline round it
/// when it stands for a window of its own.
@MainActor
final class PowerPlate: NSView {
    private let fill: NSColor
    private let edged: Bool
    /// Told each time the plate is laid out, for what is drawn round it.
    var onLayout: (() -> Void)?

    init(_ fill: NSColor, radius: CGFloat = 0, edged: Bool = false) {
        self.fill = fill
        self.edged = edged
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        wantsLayer = true
        layer?.cornerRadius = radius
        layer?.cornerCurve = .continuous
        layer?.masksToBounds = edged
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        onLayout?()
    }

    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = fill.cgColor
            guard edged else { return }
            layer?.borderWidth = 1
            layer?.borderColor = MacTheme.Color.separator.cgColor
        }
    }
}
