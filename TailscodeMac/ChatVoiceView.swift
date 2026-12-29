import AppKit
import CodingAgentKit
import TailscodeCore

/// The line over a model's words in a conversation more than one model speaks in (docs/guests.md):
/// its living face with a small mark of what it is doing cut into the corner, its name, and, when it
/// answers another model, that model's face at the other end of a thread the light runs along while
/// it speaks. A press on a guest's line puts the next words to it. The face stays the same view
/// while what it does changes, so it goes from one act into the next.
@MainActor
final class ChatVoiceView: NSView {
    private let face = AgentFaceView(size: .row)
    private let mark = VoiceMarkView()
    private let label = RowKit.label("", font: MacTheme.Ramp.font(.seamFootnote), color: MacTheme.Color.label)
    private let link = NSStackView()
    private var voice: ChatVoice?

    init(_ voice: ChatVoice, context: TranscriptContext) {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        link.orientation = .horizontal
        link.alignment = .centerY
        link.spacing = 0
        label.lineBreakMode = .byTruncatingTail
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let seat = NSView()
        seat.translatesAutoresizingMaskIntoConstraints = false
        for view in [face, mark] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            seat.addSubview(view)
        }
        let row = NSStackView(views: [seat, link, label])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 8
        row.translatesAutoresizingMaskIntoConstraints = false
        var held: NSView = row
        if let guest = voice.party.guest {
            let press = PressSurface(content: row)
            press.onPress = { [weak context] in context?.speakTo?(guest) }
            press.toolTip = voice.pressWords
            held = press
        }
        held.translatesAutoresizingMaskIntoConstraints = false
        addSubview(held)
        NSLayoutConstraint.activate([
            face.topAnchor.constraint(equalTo: seat.topAnchor), face.bottomAnchor.constraint(equalTo: seat.bottomAnchor),
            face.leadingAnchor.constraint(equalTo: seat.leadingAnchor),
            face.trailingAnchor.constraint(equalTo: seat.trailingAnchor),
            mark.trailingAnchor.constraint(equalTo: seat.trailingAnchor, constant: 3),
            mark.bottomAnchor.constraint(equalTo: seat.bottomAnchor, constant: 2),
            held.topAnchor.constraint(equalTo: topAnchor), held.bottomAnchor.constraint(equalTo: bottomAnchor),
            held.leadingAnchor.constraint(equalTo: leadingAnchor),
            held.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor),
        ])
        restate(voice, context: context)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// The mark the face wears and whether a light runs to the model it answers, for a harness.
    private(set) var reading = ""

    func restate(_ voice: ChatVoice, context: TranscriptContext) {
        let before = self.voice
        self.voice = voice
        face.show(
            voice.party.crest(own: context.agentType), icon: voice.act.pose,
            seed: context.peerHome + (voice.party.guest?.handle ?? ""))
        mark.show(voice.act)
        if before?.answers != voice.answers || before?.act.isLive != voice.act.isLive {
            for view in link.arrangedSubviews { view.removeFromSuperview() }
            if let answers = voice.answers {
                link.addArrangedSubview(ChatThreadView(runs: voice.act.isLive))
                link.addArrangedSubview(
                    ChatFaceView(
                        model: answers.model, name: answers.name, known: answers.look(own: context.agentType), side: 17,
                        working: false))
            }
            link.isHidden = voice.answers == nil
        }
        let font = MacTheme.Ramp.font(.seamFootnote)
        let words = NSMutableAttributedString(
            string: voice.name,
            attributes: [
                .font: NSFont.systemFont(ofSize: font.pointSize + 1, weight: .semibold),
                .foregroundColor: MacTheme.Color.label,
            ])
        let rest = [voice.toWords, voice.detail(chatServer: context.peerHome)].compactMap { $0 }.joined(separator: " · ")
        if !rest.isEmpty {
            words.append(
                NSAttributedString(
                    string: "  " + rest, attributes: [.font: font, .foregroundColor: MacTheme.Color.secondaryLabel]))
        }
        label.attributedStringValue = words
        reading = "\(words.string)|\(voice.act)|\(voice.answers != nil && voice.act.isLive)"
        setAccessibilityElement(true)
        setAccessibilityRole(voice.party.guest == nil ? .staticText : .button)
        setAccessibilityLabel(voice.spoken)
        setAccessibilityHelp(voice.pressWords)
    }

    override func accessibilityPerformPress() -> Bool {
        guard let press = subviews.first as? PressSurface else { return false }
        press.onPress?()
        return true
    }
}

/// The small mark cut into a speaking face's corner: a pencil, a glass, a bubble. It breathes while
/// the model works and rests as what the turn came to.
@MainActor
final class VoiceMarkView: NSView {
    private static let side: CGFloat = 18

    private let badge = ActivityBadgeView(pointSize: 8.5)
    private let ground = CALayer()
    private var act = VoiceAct.said

    init() {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        wantsLayer = true
        layer?.cornerRadius = Self.side / 2
        ground.cornerRadius = (Self.side - 4) / 2
        layer?.addSublayer(ground)
        badge.translatesAutoresizingMaskIntoConstraints = false
        addSubview(badge)
        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: Self.side), heightAnchor.constraint(equalToConstant: Self.side),
            badge.centerXAnchor.constraint(equalTo: centerXAnchor), badge.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
        setAccessibilityElement(false)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    func show(_ act: VoiceAct) {
        self.act = act
        badge.overrideColor = act.icon.tone == .quiet ? MacTheme.Color.secondaryLabel : .white
        badge.show(act.icon, spoken: nil)
        paint()
    }

    override func layout() {
        super.layout()
        ground.frame = bounds.insetBy(dx: 2, dy: 2)
        paint()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        paint()
    }

    private func paint() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = MacTheme.Color.canvas.cgColor
            let tone = act.icon.tone
            ground.backgroundColor = (tone == .quiet ? NSColor.quaternarySystemFill : tone.color).cgColor
        }
        CATransaction.commit()
    }
}
