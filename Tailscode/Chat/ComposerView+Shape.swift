import TailscodeCore
import UIKit

/// Where the parts of a message box stand in each of its two shapes (`PromptShape`): what holds in
/// one and not in the other. The buttons keep their places against the box's bottom corners in both,
/// so a box that opens grows upward from under the same thumb. What is said about the message stands over
/// the box and never in it, so a chat's box and Home's are the same one.
@MainActor
struct ComposerSeats {
    struct Parts {
        let bar: UIView
        let words: UITextView
        let placeholder: UIView
        let attach: UIView
        let mic: DictationButton
        let send: UIView
    }

    static let radius = CGFloat(PromptShape.least) / 2
    static let inset = CGFloat(PromptShape.buttonInset)
    static let attachSide: CGFloat = 32
    /// The air between the words of a page and the row of buttons under them.
    private static let over: CGFloat = 5
    /// The least a box is wide for its two keys to stand in it beside the sentence it says when
    /// empty. A narrower one has them in its menu.
    static let roomForDoors: CGFloat = 560

    private var line: [NSLayoutConstraint] = []
    private var page: [NSLayoutConstraint] = []
    private var besideAttach: NSLayoutConstraint?
    private var besideEdge: NSLayoutConstraint?
    private var top: NSLayoutConstraint?
    private var bottom: NSLayoutConstraint?

    /// The least the words' field is tall: one line at the size somebody reads at, with the point the field keeps
    /// over and under it. Any taller and the words and the caret, which stand at the field's top, are off the middle
    /// the placeholder and the buttons are centred on.
    static var oneLine: CGFloat { ceil(Theme.Ramp.font(.answer).lineHeight) + 2 }

    private static var air: CGFloat { CGFloat(PromptShape.air(line: Double(oneLine))) }

    mutating func make(_ parts: Parts) {
        let words = parts.words, bar = parts.bar, send = parts.send
        let top = words.topAnchor.constraint(equalTo: bar.topAnchor)
        let bottom = words.bottomAnchor.constraint(equalTo: bar.bottomAnchor)
        self.top = top
        self.bottom = bottom
        breathe()
        line = [
            bottom,
            words.trailingAnchor.constraint(equalTo: parts.mic.leadingAnchor, constant: -Theme.Spacing.xs),
            send.centerYAnchor.constraint(equalTo: words.centerYAnchor),
            parts.placeholder.centerYAnchor.constraint(equalTo: words.centerYAnchor),
        ]
        page = [
            words.leadingAnchor.constraint(equalTo: bar.leadingAnchor, constant: Theme.Spacing.l),
            words.trailingAnchor.constraint(equalTo: bar.trailingAnchor, constant: -Theme.Spacing.l),
            words.bottomAnchor.constraint(equalTo: send.topAnchor, constant: -Self.over),
            send.bottomAnchor.constraint(equalTo: bar.bottomAnchor, constant: -Self.inset),
            parts.placeholder.topAnchor.constraint(equalTo: words.topAnchor, constant: 1),
        ]
        besideAttach = words.leadingAnchor.constraint(equalTo: parts.attach.trailingAnchor, constant: Theme.Spacing.xs)
        besideEdge = words.leadingAnchor.constraint(equalTo: bar.leadingAnchor, constant: Theme.Spacing.l)
        NSLayoutConstraint.activate([
            top,
            parts.attach.leadingAnchor.constraint(equalTo: bar.leadingAnchor, constant: Theme.Spacing.s),
            parts.attach.centerYAnchor.constraint(equalTo: send.centerYAnchor),
            parts.attach.widthAnchor.constraint(equalToConstant: Self.attachSide),
            parts.attach.heightAnchor.constraint(equalToConstant: Self.attachSide),
            parts.mic.trailingAnchor.constraint(equalTo: send.leadingAnchor, constant: -Theme.Spacing.xs),
            parts.mic.centerYAnchor.constraint(equalTo: send.centerYAnchor),
            send.trailingAnchor.constraint(equalTo: bar.trailingAnchor, constant: -Self.inset),
            send.widthAnchor.constraint(equalToConstant: ComposerSendButton.side),
            send.heightAnchor.constraint(equalToConstant: ComposerSendButton.side),
        ])
    }

    /// One place decides what is live, so the box is never half of each shape.
    func take(_ shape: PromptShape, attach: Bool) {
        let beside = attach ? besideAttach : besideEdge
        let all = line + page + [besideAttach, besideEdge].compactMap { $0 }
        let wanted = shape == .page ? page : line + [beside].compactMap { $0 }
        NSLayoutConstraint.deactivate(all.filter { one in !wanted.contains { $0 === one } })
        NSLayoutConstraint.activate(wanted)
    }

    /// Takes the air of a line of another size.
    func breathe() {
        top?.constant = Self.air
        bottom?.constant = -Self.air
    }

    /// The room the words have on the line they share with the buttons, in a bar `wide`.
    static func room(across wide: CGFloat, attach: Bool, mic: DictationButton) -> CGFloat {
        let ahead = attach ? Theme.Spacing.s + attachSide + Theme.Spacing.xs : Theme.Spacing.l
        let after = 2 * Theme.Spacing.xs + mic.widthConstraint.constant + ComposerSendButton.side + inset
        return max(1, wide - ahead - after)
    }

    /// The room they have on a page of their own.
    static func page(across wide: CGFloat) -> CGFloat { max(1, wide - 2 * Theme.Spacing.l) }

    /// The shape `words` ask for of a box that has `room` for them on its line. They are laid out on one
    /// endless line to learn how much of it they take, which costs nothing for the few that could still fit.
    static func settled(_ shape: PromptShape, words: NSAttributedString, room: CGFloat, holdsRow: Bool) -> PromptShape {
        let breaks = words.length > PromptShape.mostOnALine || words.string.contains(where: \.isNewline)
        let width = breaks || words.length == 0 ? 0 : words.boundingRect(
            with: CGSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil
        ).width
        return shape.settled(width: Double(ceil(width)), room: Double(room) - 1, breaks: breaks, holdsRow: holdsRow)
    }
}

extension ComposerView {
    func applyLayout() {
        seats.take(shape, attach: showsAttach)
        refreshDoors()
        setNeedsLayout()
    }

    private var barWidth: CGFloat { bounds.width - 2 * Theme.Spacing.l }

    /// How wide the words are in the shape the box is in, read off the box itself: a shape is
    /// chosen, and its height measured, before anything has been laid out in it.
    var fieldWidth: CGFloat {
        guard bounds.width > 0 else { return textView.bounds.width }
        return shape == .line ? lineRoom : ComposerSeats.page(across: barWidth)
    }

    private var lineRoom: CGFloat {
        ComposerSeats.room(across: barWidth, attach: showsAttach, mic: dictation.button)
    }

    var settledShape: PromptShape {
        guard bounds.width > 0 else { return shape }
        return ComposerSeats.settled(shape, words: textView.textStorage, room: lineRoom, holdsRow: statusHoldsRow)
    }

    /// The two keys show only in an empty box that is wide enough for them.
    func refreshDoors() {
        let open =
            barWidth >= ComposerSeats.roomForDoors && textView.textStorage.length == 0 && !statusShown
            && !dictation.isOpen && predictionText == nil
        doors.show(command: open && offersCommandDoor, file: open && offersFileDoor)
    }

    /// What the two keys do, for the menu of a box that has no room for them.
    var doorActions: [UIMenuElement] {
        guard barWidth < ComposerSeats.roomForDoors else { return [] }
        var actions: [UIMenuElement] = []
        if offersCommandDoor {
            actions.append(
                UIAction(title: MentionWords.commandsDoor, image: UIImage(systemName: "slash.circle")) { [weak self] _ in
                    self?.openDoor("/")
                })
        }
        if offersFileDoor {
            actions.append(
                UIAction(title: MentionWords.door, image: UIImage(systemName: "at")) { [weak self] _ in
                    self?.openDoor("@")
                })
        }
        return actions
    }
}
