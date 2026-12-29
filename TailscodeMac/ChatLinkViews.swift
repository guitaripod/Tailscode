import AppKit
import CodingAgentKit
import MidgarCore
import TailscodeCore

/// A chat's face: the character of its model with a ring round it while the chat is at work.
@MainActor
final class ChatFaceView: NSView {
    private let ring = CALayer()

    /// - Parameter name: the model's word, which picks the face where its ID says nothing.
    /// - Parameter known: the face it wears elsewhere, where that says more than its ID.
    init(model: String, name: String, known: MarkLook? = nil, side: CGFloat, working: Bool) {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        wantsLayer = true
        let mark = PeerInk.mark(model: model, name: name, known: known, side: side)
        addSubview(mark)
        ring.borderWidth = 1.5
        ring.isHidden = !working
        layer?.addSublayer(ring)
        let outer = side + Self.air * 2
        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: outer), heightAnchor.constraint(equalToConstant: outer),
            mark.centerXAnchor.constraint(equalTo: centerXAnchor), mark.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
        setAccessibilityElement(false)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// The room between the face and its ring, kept when there is none so a face never moves.
    private static let air: CGFloat = 3.5

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        ring.frame = bounds
        ring.cornerRadius = bounds.height / 2
        CATransaction.commit()
        paint()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        paint()
    }

    private func paint() {
        effectiveAppearance.performAsCurrentDrawingAppearance { ring.borderColor = MacTheme.Color.accent.cgColor }
    }
}

/// The thread between a chat that asks and the chat it asks: a light runs along it while the question
/// is out, and it lies still once there is an answer or with Reduce Motion on.
@MainActor
final class ChatThreadView: NSView {
    static let length: CGFloat = 28
    private static let light: CGFloat = 6

    private let line = CALayer()
    private let spark = CALayer()
    private let runs: Bool

    init(runs: Bool) {
        self.runs = runs
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        wantsLayer = true
        layer?.masksToBounds = true
        layer?.addSublayer(line)
        layer?.addSublayer(spark)
        spark.bounds = CGRect(x: 0, y: 0, width: Self.light, height: Self.light)
        spark.cornerRadius = Self.light / 2
        spark.shadowRadius = 3.5
        spark.shadowOpacity = 0.9
        spark.shadowOffset = .zero
        spark.isHidden = true
        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: Self.length), heightAnchor.constraint(equalToConstant: 16),
        ])
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(motionChanged), name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification,
            object: nil)
        setAccessibilityElement(false)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        line.frame = CGRect(x: 0, y: bounds.midY - 0.75, width: bounds.width, height: 1.5)
        spark.position = CGPoint(x: -Self.light, y: bounds.midY)
        CATransaction.commit()
        paint()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        moveLight()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        paint()
    }

    @objc private func motionChanged() { moveLight() }

    private func paint() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        effectiveAppearance.performAsCurrentDrawingAppearance {
            line.backgroundColor = (runs ? MacTheme.Color.accent.withAlphaComponent(0.5) : MacTheme.Color.separator).cgColor
            spark.backgroundColor = MacTheme.Color.label.cgColor
            spark.shadowColor = MacTheme.Color.accent.cgColor
        }
        CATransaction.commit()
    }

    private func moveLight() {
        let moves = runs && window != nil && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        spark.isHidden = !moves
        guard moves else {
            spark.removeAnimation(forKey: "run")
            return
        }
        guard spark.animation(forKey: "run") == nil else { return }
        let run = CABasicAnimation(keyPath: "position.x")
        run.preferredFrameRateRange = MidgarFrameRate.ambient.range()
        run.fromValue = -Self.light
        run.toValue = Self.length + Self.light
        run.duration = 1.3
        run.repeatCount = .infinity
        run.isRemovedOnCompletion = false
        run.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        spark.add(run, forKey: "run")
    }
}

/// Two chats joined by a thread, at the head of a question's card: who asks, and who is asked.
@MainActor
final class ChatPairView: NSStackView {
    private static let side: CGFloat = 17

    init(_ run: PeerRun, lead: String, leadModel: String) {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        orientation = .horizontal
        alignment = .centerY
        spacing = 0
        let live = !run.state.isSettled
        addArrangedSubview(ChatFaceView(model: leadModel, name: lead, side: Self.side, working: false))
        addArrangedSubview(ChatThreadView(runs: live))
        addArrangedSubview(
            ChatFaceView(
                model: run.model, name: run.faceName, side: Self.side, working: live && run.state != .waitingForTurn))
        setContentHuggingPriority(.required, for: .horizontal)
        setContentCompressionResistancePriority(.required, for: .horizontal)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }
}

/// The line over a question another of the person's chats put to this one: who asks, from where, and
/// the way there.
@MainActor
enum ChatAskerLine {
    static func make(_ task: PeerTaskHeader) -> NSView {
        let words = PeerReading.asks(task)
        let session = task.session ?? ""
        let label = RowKit.label(words, font: MacTheme.Ramp.font(.seamFootnote), color: MacTheme.Color.secondaryLabel)
        label.lineBreakMode = .byTruncatingTail
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        var views: [NSView] = [PeerInk.mark(model: task.lead, name: task.leadName, side: 15), label]
        if !session.isEmpty {
            views.append(RowKit.label("›", font: MacTheme.Ramp.font(.seamFootnote), color: MacTheme.Color.tertiaryLabel))
        }
        let row = NSStackView(views: views)
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 7
        guard !session.isEmpty else { return row }
        let press = PressSurface(content: row)
        press.onPress = { ChatLinkDoor.open(session) }
        press.toolTip = task.chat
        press.setAccessibilityLabel(words)
        return press
    }
}
