import CodingAgentKit
import MidgarCore
import TailscodeCore
import UIKit

/// A chat's face: its model's character, or a ball in the model's hue where nobody can place the
/// maker, with a ring round it while the chat is at work.
final class ChatFaceView: UIView {
    static let side: CGFloat = 26
    /// The room round the character that its ring takes.
    static let air: CGFloat = 4

    private let picture = UIImageView()
    private let ball = PeerBallView()
    private var worn: (look: MarkLook?, working: Bool)?
    /// A run that works rises and falls once every two seconds, and one that is over is still.
    var breathes = false {
        didSet {
            guard breathes != oldValue else { return }
            breathe()
        }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        layer.cornerRadius = Self.side / 2
        layer.borderWidth = 1.5
        picture.contentMode = .center
        for view in [ball, picture] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
            NSLayoutConstraint.activate([
                view.centerXAnchor.constraint(equalTo: centerXAnchor),
                view.centerYAnchor.constraint(equalTo: centerYAnchor),
                view.widthAnchor.constraint(equalToConstant: Self.side - Self.air * 2),
                view.heightAnchor.constraint(equalToConstant: Self.side - Self.air * 2),
            ])
        }
        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: Self.side), heightAnchor.constraint(equalToConstant: Self.side),
        ])
        registerForTraitChanges([UITraitUserInterfaceStyle.self, ThemeIdentityTrait.self]) { (view: ChatFaceView, _) in
            view.paintRing()
        }
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// - Parameter name: the model's word, which picks the face where its ID says nothing.
    /// - Parameter known: the face it wears elsewhere, where that says more than its ID.
    func show(model: String, name: String, known: MarkLook? = nil, working: Bool) {
        let look = known ?? MarkLook.maker(id: model, name: name)
        picture.isHidden = look == nil
        ball.isHidden = look != nil
        if let look {
            picture.image = BrandMarkImage.image(look, side: Self.side - Self.air * 2)
            picture.tintColor = Theme.Color.brandMark(look.mark)
        } else {
            ball.hue = Theme.Color.modelIdentity(ModelChip(name: name, family: ModelTint.family(model), effort: nil))
        }
        worn = (look, working)
        paintRing()
    }

    /// An animation ends with the window it ran in, so a face that comes back starts it again.
    override func didMoveToWindow() {
        super.didMoveToWindow()
        breathe()
    }

    private func breathe() {
        layer.removeAnimation(forKey: "breathe")
        guard breathes, window != nil, !UIAccessibility.isReduceMotionEnabled else { return }
        let pulse = CABasicAnimation(keyPath: "transform.scale")
        pulse.preferredFrameRateRange = MidgarFrameRate.ambient.range()
        pulse.fromValue = 0.86
        pulse.toValue = 1.0
        pulse.duration = 1
        pulse.autoreverses = true
        pulse.repeatCount = .infinity
        pulse.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        layer.add(pulse, forKey: "breathe")
    }

    private func paintRing() {
        layer.borderColor = (worn?.working == true ? Theme.Color.accent : .clear).resolvedColor(with: traitCollection).cgColor
    }
}

/// The thread between a chat that asks and the chat it asks: a light runs along it while the
/// question is out, and it lies still once there is an answer or with Reduce Motion on.
final class ChatThreadView: UIView {
    static let length: CGFloat = 26
    private static let light: CGFloat = 7

    private let line = CALayer()
    private let spark = CALayer()
    private(set) var runs = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        clipsToBounds = true
        layer.addSublayer(line)
        layer.addSublayer(spark)
        spark.bounds = CGRect(x: 0, y: 0, width: Self.light, height: Self.light)
        spark.cornerRadius = Self.light / 2
        spark.shadowRadius = 4
        spark.shadowOpacity = 0.9
        spark.shadowOffset = .zero
        spark.isHidden = true
        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: Self.length), heightAnchor.constraint(equalToConstant: 18),
        ])
        registerForTraitChanges([UITraitUserInterfaceStyle.self, ThemeIdentityTrait.self]) { (view: ChatThreadView, _) in
            view.paint()
        }
        NotificationCenter.default.addObserver(
            self, selector: #selector(motionChanged), name: UIAccessibility.reduceMotionStatusDidChangeNotification,
            object: nil)
        paint()
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    func run(_ live: Bool) {
        guard live != runs else { return }
        runs = live
        paint()
        light()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        line.frame = CGRect(x: 0, y: bounds.midY - 0.75, width: bounds.width, height: 1.5)
        spark.position = CGPoint(x: -Self.light, y: bounds.midY)
        CATransaction.commit()
        light()
    }

    @objc private func motionChanged() { light() }

    private func paint() {
        let ink = (runs ? Theme.Color.accent.withAlphaComponent(0.5) : Theme.Color.separator).resolvedColor(with: traitCollection)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        line.backgroundColor = ink.cgColor
        spark.backgroundColor = Theme.Color.label.resolvedColor(with: traitCollection).cgColor
        spark.shadowColor = Theme.Color.accent.resolvedColor(with: traitCollection).cgColor
        CATransaction.commit()
    }

    private func light() {
        let moves = runs && !UIAccessibility.isReduceMotionEnabled && bounds.width > 0
        spark.isHidden = !moves
        guard moves else {
            spark.removeAnimation(forKey: "run")
            return
        }
        guard spark.animation(forKey: "run") == nil else { return }
        let run = CABasicAnimation(keyPath: "position.x")
        run.preferredFrameRateRange = MidgarFrameRate.ambient.range()
        run.fromValue = -Self.light
        run.toValue = bounds.width + Self.light
        run.duration = 1.3
        run.repeatCount = .infinity
        run.isRemovedOnCompletion = false
        run.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        spark.add(run, forKey: "run")
    }
}

/// Two chats joined by a thread, at the head of a question's card: who asks, and who is asked.
final class ChatPairView: UIStackView {
    private let asker = ChatFaceView()
    private let thread = ChatThreadView()
    private let asked = ChatFaceView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        axis = .horizontal
        alignment = .center
        isUserInteractionEnabled = false
        for view in [asker, thread, asked] as [UIView] { addArrangedSubview(view) }
        setContentHuggingPriority(.required, for: .horizontal)
        setContentCompressionResistancePriority(.required, for: .horizontal)
    }

    @available(*, unavailable) required init(coder: NSCoder) { fatalError() }

    func show(_ run: PeerRun, lead: String, leadModel: String) {
        let live = !run.state.isSettled
        asker.show(model: leadModel, name: lead, working: false)
        asked.show(model: run.model, name: run.faceName, working: live && run.state != .waitingForTurn)
        thread.run(live)
    }
}

/// The line over a question another of the person's chats put to this one: who asks, from where,
/// and the way there.
final class ChatAskerCell: UICollectionViewCell {
    static let reuseID = "ChatAskerCell"

    private let control = UIControl()
    private let face = ChatFaceView()
    private let label = UILabel()
    private let chevron = UIImageView()
    private var topConstraint: NSLayoutConstraint!
    private var onTap: (() -> Void)?

    var gapAbove: CGFloat = 0 {
        didSet { topConstraint.constant = gapAbove }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        label.numberOfLines = 2
        label.font = Theme.Ramp.font(.panelDetail)
        label.textColor = Theme.Color.secondaryLabel
        label.adjustsFontForContentSizeCategory = true
        chevron.image = UIImage(
            systemName: "chevron.right", withConfiguration: UIImage.SymbolConfiguration(pointSize: 9, weight: .bold))
        chevron.tintColor = Theme.Color.tertiaryLabel
        chevron.setContentHuggingPriority(.required, for: .horizontal)
        chevron.setContentCompressionResistancePriority(.required, for: .horizontal)
        let row = UIStackView(arrangedSubviews: [face, label, chevron])
        row.axis = .horizontal
        row.alignment = .center
        row.spacing = Theme.Spacing.s
        row.isUserInteractionEnabled = false
        row.translatesAutoresizingMaskIntoConstraints = false
        control.translatesAutoresizingMaskIntoConstraints = false
        control.addSubview(row)
        control.addTarget(self, action: #selector(tapped), for: .touchUpInside)
        contentView.addSubview(control)
        topConstraint = control.topAnchor.constraint(equalTo: contentView.topAnchor)
        NSLayoutConstraint.activate([
            topConstraint,
            control.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: Theme.Spacing.l),
            control.trailingAnchor.constraint(lessThanOrEqualTo: contentView.trailingAnchor, constant: -Theme.Spacing.l),
            control.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
            control.heightAnchor.constraint(greaterThanOrEqualToConstant: 44),
            row.topAnchor.constraint(equalTo: control.topAnchor),
            row.bottomAnchor.constraint(equalTo: control.bottomAnchor),
            row.leadingAnchor.constraint(equalTo: control.leadingAnchor),
            row.trailingAnchor.constraint(equalTo: control.trailingAnchor),
        ])
        control.isAccessibilityElement = true
        control.accessibilityTraits = .button
        control.accessibilityHint = String(localized: "Opens the chat that asked")
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    func configure(_ task: PeerTaskHeader, onTap: @escaping () -> Void) {
        self.onTap = onTap
        let words = PeerReading.asks(task)
        face.show(model: task.lead, name: task.leadName, working: false)
        label.text = words
        control.accessibilityLabel = words
        control.isEnabled = task.session?.isEmpty == false
        chevron.isHidden = !control.isEnabled
    }

    @objc private func tapped() {
        Theme.Haptics.tap()
        onTap?()
    }
}

extension ChatAskerCell: RowGapCell {}

extension TextBubbleCell {
    /// Every place a chat's chip stood in the person's words, as the way to that chat.
    func wearChatLinks(_ chats: [PeerSpan]) {
        guard !chats.isEmpty, let words = textView.attributedText?.mutableCopy() as? NSMutableAttributedString else { return }
        let base = Theme.Ramp.font(.prompt)
        let strong = base.fontDescriptor.withSymbolicTraits(.traitBold).map { UIFont(descriptor: $0, size: 0) } ?? base
        var from = 0
        for span in chats {
            guard let chat = span.chat, let address = SceneRouting.sessionURL(chat.sessionID) else { continue }
            let found = (words.string as NSString).range(
                of: span.shown, range: NSRange(location: from, length: words.length - from))
            guard found.location != NSNotFound else { continue }
            words.addAttributes([.link: address, .font: strong], range: found)
            from = NSMaxRange(found)
        }
        textView.attributedText = words
        promptFitKey = promptFitKey.map {
            PromptFit(
                text: $0.text, fold: ($0.fold ?? "") + "\u{1F}\(chats.count)", font: $0.font, padding: $0.padding,
                width: $0.width)
        }
        textView.linkTextAttributes = [
            .foregroundColor: Theme.Color.onAccent,
            .underlineStyle: NSUnderlineStyle.single.rawValue,
            .underlineColor: Theme.Color.onAccent.withAlphaComponent(0.4),
        ]
    }
}
