import AppKit
import CodingAgentKit
import TailscodeCore

/// Typing `@` offers models (docs/model-swarm.md §3.1): `@` alone is the party as one row of its makers' creatures,
/// letters are the models they find, at most four, and under either stand the person's other chats
/// (docs/chat-links.md §3). A model whose server cannot take calls, or a
/// chat whose own server cannot lead, is a dimmed row that says why. Stepped with the arrows or
/// ^N/^P, taken with Tab, Return or a click, dismissed with Escape; the panel never takes focus.
@MainActor
final class PeerMentionPopover: NSView {
    var onPick: ((PeerCandidate) -> Void)?

    private let column = FillingStack()
    private(set) var answer = PeerMentionAnswer.empty
    private var cursor = 0

    init() {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        isHidden = true
        column.spacing = 2
        column.edgeInsets = NSEdgeInsets(
            top: MacTheme.Spacing.xs, left: MacTheme.Spacing.s, bottom: MacTheme.Spacing.s, right: MacTheme.Spacing.s)
        column.translatesAutoresizingMaskIntoConstraints = false
        let glass = MacTheme.glass(around: column, cornerRadius: MacTheme.Radius.card)
        addSubview(glass)
        NSLayoutConstraint.activate([
            glass.leadingAnchor.constraint(equalTo: leadingAnchor),
            glass.trailingAnchor.constraint(equalTo: trailingAnchor),
            glass.topAnchor.constraint(equalTo: topAnchor),
            glass.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
        NotificationCenter.default.addObserver(
            self, selector: #selector(repaint), name: MacTheme.Chrome.didRepaint, object: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    var isShowing: Bool { !isHidden }

    /// The rows the arrows walk: the party's slots or the models, and then the chats.
    private var choices: [PeerMentionRow] { answer.rows }

    /// The highlight stands on one of the party's slots, which are side by side.
    var isInParty: Bool { cursor < answer.party.count }

    /// The highlighted row, nil when it cannot be taken.
    var selected: PeerCandidate? {
        guard choices.indices.contains(cursor), choices[cursor].candidate.pickable else { return nil }
        return choices[cursor].candidate
    }

    /// Shows `answer`, keeping the highlight on the same model when it is still offered.
    func show(_ answer: PeerMentionAnswer) {
        let previous = choices.indices.contains(cursor) ? choices[cursor].candidate : nil
        self.answer = answer
        let fresh = choices
        cursor = previous.flatMap { kept in fresh.firstIndex { $0.candidate == kept } } ?? fresh.firstIndex { $0.candidate.pickable } ?? 0
        guard !fresh.isEmpty || answer.leadCannotLead else {
            hide()
            return
        }
        paint()
        isHidden = false
    }

    func move(by delta: Int) {
        let count = choices.count
        guard count > 0 else { return }
        cursor = ((cursor + delta) % count + count) % count
        paint()
    }

    /// A step up or down, where the party's slots are one row: from any of them ↓ goes to the first
    /// chat and ↑ to the last.
    func moveRow(by delta: Int) {
        guard isInParty, choices.count > answer.party.count else { return move(by: delta) }
        cursor = delta > 0 ? answer.party.count : choices.count - 1
        paint()
    }

    func hide() {
        guard !isHidden else { return }
        isHidden = true
        answer = .empty
        cursor = 0
    }

    @objc private func repaint() {
        guard !isHidden else { return }
        paint()
    }

    private func clearRows() {
        for view in column.arrangedSubviews {
            column.removeArrangedSubview(view)
            view.removeFromSuperview()
        }
    }

    private func paint() {
        clearRows()
        if !answer.party.isEmpty {
            column.addArrangedSubview(section(Localized.text("Party")))
            column.addArrangedSubview(partyRow())
        } else if answer.leadCannotLead || !answer.models.isEmpty {
            column.addArrangedSubview(section(Localized.text("Models")))
        }
        if answer.leadCannotLead {
            let row = modelRow(
                title: NSAttributedString(string: PeerReading.cannotLead), detail: nil, chip: nil, selected: false, tone: .dimmed)
            row.alphaValue = 0.35
            column.addArrangedSubview(row)
            return
        }
        paintRows(answer.models, from: answer.party.count)
        guard !answer.chats.isEmpty else { return }
        column.addArrangedSubview(section(Localized.text("Chats")))
        paintRows(answer.chats, from: answer.party.count + answer.models.count)
    }

    /// One row for each of `rows`, the first of them the list's `first`th.
    private func paintRows(_ rows: [PeerMentionRow], from first: Int) {
        for (offset, row) in rows.enumerated() {
            let index = first + offset
            let candidate = row.candidate
            let detail = candidate.note()
            let view = modelRow(
                title: highlighted(candidate.title, row.highlight), detail: detail,
                chip: candidate.chip, selected: index == cursor,
                tone: candidate.tone, working: candidate.standing?.working == true)
            if !candidate.pickable { view.alphaValue = 0.35 }
            let press = PressSurface(content: view)
            press.onPress = { [weak self] in self?.pick(candidate) }
            press.setAccessibilityLabel(candidate.title + ", " + detail)
            column.addArrangedSubview(press)
        }
    }

    private func pick(_ candidate: PeerCandidate) {
        guard candidate.pickable else {
            NSSound.beep()
            return
        }
        onPick?(candidate)
    }

    /// The second line's colour: the danger tone for a refused model, the warning one for a limit.
    private static func noteColor(_ tone: PeerCandidate.Tone) -> NSColor {
        switch tone {
        case .refused: return MacTheme.Color.danger
        case .warning: return MacTheme.Color.warning
        case .plain, .dimmed: return MacTheme.Color.onGlassSecondary
        }
    }

    private func section(_ title: String) -> NSView {
        let label = RowKit.label(
            title.uppercased(), font: NSFont.systemFont(ofSize: 11, weight: .semibold),
            color: MacTheme.Color.onGlassSecondary)
        return RowKit.inset(label, leading: MacTheme.Spacing.xs, top: 4)
    }

    /// The party's filled slots side by side: each its maker's creature, its name and the chord that drops it in.
    private func partyRow() -> NSView {
        let row = NSStackView()
        row.orientation = .horizontal
        row.distribution = .fillEqually
        row.spacing = 4
        row.translatesAutoresizingMaskIntoConstraints = false
        for (index, slot) in answer.party.enumerated() {
            let candidate = slot.candidate
            let mark = PeerInk.mark(
                model: candidate.chip.model, name: candidate.chip.name, side: 22, away: !candidate.ready)
            let name = RowKit.label(candidate.title, font: NSFont.systemFont(ofSize: 11, weight: .medium), color: MacTheme.Color.onGlass)
            name.lineBreakMode = .byTruncatingTail
            let chord = RowKit.label(
                "⌃⌥⇧\(candidate.slot ?? index + 1)", font: NSFont.systemFont(ofSize: 9.5),
                color: MacTheme.Color.onGlassSecondary)
            let stack = NSStackView(views: [mark, name, chord])
            stack.orientation = .vertical
            stack.alignment = .centerX
            stack.spacing = 2
            stack.edgeInsets = NSEdgeInsets(top: 6, left: 2, bottom: 6, right: 2)
            stack.wantsLayer = true
            stack.layer?.cornerRadius = 10
            if index == cursor {
                stack.layer?.backgroundColor = MacTheme.Color.accent.withAlphaComponent(0.22).cgColor
            }
            if !candidate.pickable { stack.alphaValue = 0.35 }
            let press = PressSurface(content: stack)
            press.onPress = { [weak self] in self?.pick(candidate) }
            press.toolTip = candidate.note()
            press.setAccessibilityLabel(candidate.title)
            row.addArrangedSubview(press)
        }
        return row
    }

    private func modelRow(
        title: NSAttributedString, detail: String?, chip: PeerChip?, selected: Bool, tone: PeerCandidate.Tone,
        working: Bool = false
    ) -> NSView {
        let name = NSTextField(labelWithAttributedString: title)
        name.lineBreakMode = .byTruncatingTail
        let lines = NSStackView(views: [name])
        lines.orientation = .vertical
        lines.alignment = .leading
        lines.spacing = 1
        if let detail {
            let second = RowKit.label(detail, font: MacTheme.Ramp.font(.panelFootnote), color: Self.noteColor(tone))
            second.lineBreakMode = .byTruncatingTail
            lines.addArrangedSubview(second)
        }
        var views: [NSView] = []
        if let chip {
            views.append(
                chip.chat == nil
                    ? PeerInk.mark(model: chip.model, name: chip.name, side: 20)
                    : ChatFaceView(model: chip.model, name: chip.faceName, side: 20, working: working))
        }
        views.append(lines)
        let row = NSStackView(views: views)
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 10
        row.edgeInsets = NSEdgeInsets(top: 5, left: MacTheme.Spacing.xs, bottom: 5, right: MacTheme.Spacing.xs)
        row.wantsLayer = true
        row.layer?.cornerRadius = 6
        if selected {
            row.layer?.backgroundColor = MacTheme.Color.accent.withAlphaComponent(0.22).cgColor
        }
        row.widthAnchor.constraint(lessThanOrEqualToConstant: 520).isActive = true
        return row
    }

    /// The letters that found the model, in the accent, so a row says why it is there.
    private func highlighted(_ title: String, _ offsets: [Int]) -> NSAttributedString {
        let text = NSMutableAttributedString(
            string: title, attributes: MacTheme.Ramp.attributes(.cardTitle, color: MacTheme.Color.onGlass))
        let letters = Array(title)
        for offset in offsets where letters.indices.contains(offset) {
            let location = String(letters[..<offset]).utf16.count
            let length = String(letters[offset]).utf16.count
            text.addAttribute(.foregroundColor, value: MacTheme.Color.accent, range: NSRange(location: location, length: length))
        }
        return text
    }
}
