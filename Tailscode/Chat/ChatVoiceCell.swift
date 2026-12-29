import CodingAgentKit
import TailscodeCore
import UIKit

/// The line over a model's words in a conversation more than one model speaks in (docs/guests.md):
/// its living face with a small mark of what it is doing cut into the corner, its name, and, when it
/// answers another model, that model's face at the other end of a thread the light runs along while
/// it speaks. A press on a guest's line puts the next words to it.
final class ChatVoiceCell: UICollectionViewCell {
    static let reuseID = "ChatVoiceCell"

    private static let side: CGFloat = 38

    private let control = UIControl()
    private let face = AgentFaceView(size: .list(ChatVoiceCell.side))
    private let mark = VoiceMarkView()
    private let thread = ChatThreadView()
    private let other = ChatFaceView()
    private let label = UILabel()
    private var topConstraint: NSLayoutConstraint!
    private var onPress: (() -> Void)?

    var gapAbove: CGFloat = 0 {
        didSet { topConstraint.constant = gapAbove }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        label.numberOfLines = 2
        label.adjustsFontForContentSizeCategory = true
        mark.translatesAutoresizingMaskIntoConstraints = false
        face.addSubview(mark)
        let row = UIStackView(arrangedSubviews: [face, thread, other, label])
        row.axis = .horizontal
        row.alignment = .center
        row.spacing = Theme.Spacing.xs
        row.setCustomSpacing(Theme.Spacing.s, after: face)
        row.setCustomSpacing(Theme.Spacing.s, after: other)
        row.isUserInteractionEnabled = false
        row.translatesAutoresizingMaskIntoConstraints = false
        control.translatesAutoresizingMaskIntoConstraints = false
        control.addSubview(row)
        control.addTarget(self, action: #selector(pressed), for: .touchUpInside)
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
            mark.trailingAnchor.constraint(equalTo: face.trailingAnchor, constant: 3),
            mark.bottomAnchor.constraint(equalTo: face.bottomAnchor, constant: 2),
        ])
        control.isAccessibilityElement = true
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func prepareForReuse() {
        super.prepareForReuse()
        face.prepareForReuse()
        onPress = nil
    }

    /// - Parameter chat: the conversation, so two chats' faces never move in step.
    /// - Parameter onPress: nil for the chat's own model, which the box already speaks to.
    func configure(
        _ voice: ChatVoice, own type: AgentType, server: String?, chat: String, onPress: (() -> Void)?
    ) {
        self.onPress = onPress
        face.show(
            voice.party.crest(own: type), icon: voice.act.pose, seed: chat + (voice.party.guest?.handle ?? ""))
        mark.show(voice.act)
        let answers = voice.answers
        thread.isHidden = answers == nil
        other.isHidden = answers == nil
        thread.run(answers != nil && voice.act.isLive)
        if let answers { other.show(model: answers.model, name: answers.name, known: answers.look(own: type), working: false) }
        let words = NSMutableAttributedString(
            string: voice.name, attributes: Theme.Ramp.attributes(.rowTitleStrong, color: Theme.Color.label))
        let rest = [voice.toWords, voice.detail(chatServer: server)].compactMap { $0 }.joined(separator: " · ")
        if !rest.isEmpty {
            words.append(
                NSAttributedString(
                    string: "  " + rest,
                    attributes: Theme.Ramp.attributes(.panelDetail, color: Theme.Color.secondaryLabel)))
        }
        label.attributedText = words
        control.isEnabled = onPress != nil
        control.accessibilityLabel = voice.spoken
        control.accessibilityTraits = onPress == nil ? .staticText : .button
        control.accessibilityHint = onPress == nil ? nil : voice.pressWords
    }

    @objc private func pressed() {
        Theme.Haptics.selection()
        onPress?()
    }
}

extension ChatVoiceCell: RowGapCell {}

/// The small mark cut into a speaking face's corner: a pencil, a glass, a bubble. It breathes while
/// the model works and rests as what the turn came to.
final class VoiceMarkView: UIView {
    private static let side: CGFloat = 19

    private let ground = UIView()
    private let badge = ActivityBadgeView(pointSize: 9)

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        layer.cornerRadius = Self.side / 2
        ground.layer.cornerRadius = (Self.side - 4) / 2
        for view in [ground, badge] as [UIView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: Self.side), heightAnchor.constraint(equalToConstant: Self.side),
            ground.topAnchor.constraint(equalTo: topAnchor, constant: 2),
            ground.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 2),
            ground.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -2),
            ground.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -2),
            badge.centerXAnchor.constraint(equalTo: centerXAnchor),
            badge.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    func show(_ act: VoiceAct) {
        backgroundColor = Theme.Color.background
        let tone = act.icon.tone
        ground.backgroundColor = tone == .quiet ? Theme.Color.secondaryBackground : tone.color
        badge.overrideColor = tone == .quiet ? Theme.Color.secondaryLabel : Theme.Color.onAccent
        badge.show(act.icon, spoken: nil)
    }
}
