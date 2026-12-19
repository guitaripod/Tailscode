import CodingAgentKit
import UIKit

/// A native answer card for a structured agent question (opencode's question
/// tool): header chip, question text, tappable options with descriptions,
/// multi-select and free-form support. Selection state lives in the view
/// controller so cell reconfiguration can't drop an in-progress choice.
///
/// It is kept as small as the ask allows, because it is the card a person sees most: the mark,
/// the topic and Skip share one line, options without a description stand side by side when
/// their words fit, and Answer sits beside the line an answer is typed on.
final class QuestionCell: UICollectionViewCell {
    static let reuseID = "QuestionCell"

    struct Selection {
        var picked: [Int: Set<Int>] = [:]
        var custom: [Int: String] = [:]

        func answers(for request: QuestionRequest) -> [[String]]? {
            var result: [[String]] = []
            for (index, item) in request.questions.enumerated() {
                var labels = (picked[index] ?? []).sorted().compactMap { optionIndex in
                    item.options.indices.contains(optionIndex)
                        ? item.options[optionIndex].label : nil
                }
                if let custom = custom[index], !custom.isEmpty { labels.append(custom) }
                guard !labels.isEmpty else { return nil }
                result.append(labels)
            }
            return result
        }
    }

    private static let inset = Theme.Spacing.m
    private static let optionGap: CGFloat = 6
    private static let markSide: CGFloat = 24

    private let glass = Theme.Glass.view()
    private var glassEffect: UIVisualEffect?
    private let stack = UIStackView()
    private let head = UIStackView()
    private let mark = UIImageView()
    private let topic = UILabel()
    private var request: QuestionRequest?
    private var selection = Selection()
    private var submitted = false
    private var onSubmit: (([[String]]) -> Void)?
    private var onSkip: (() -> Void)?
    private var onEditingBegan: (() -> Void)?
    private var onSelectionChanged: ((Selection) -> Void)?
    private var optionButtons: [String: UIButton] = [:]
    private var answerFields: [Int: AnswerField] = [:]
    private let submitButton = PrimaryButton(title: String(localized: "Answer"))
    private let skipButton = SlopButton(type: .system)
    private var glassTop: NSLayoutConstraint!

    override init(frame: CGRect) {
        super.init(frame: frame)
        glassEffect = glass.effect
        glass.translatesAutoresizingMaskIntoConstraints = false
        glass.layer.cornerRadius = Theme.Radius.card
        glass.layer.cornerCurve = .continuous
        glass.clipsToBounds = true
        glass.isUserInteractionEnabled = false
        contentView.addSubview(glass)

        stack.axis = .vertical
        stack.spacing = Self.optionGap
        stack.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(stack)

        buildHead()
        submitButton.configuration?.buttonSize = .medium
        submitButton.setContentHuggingPriority(.required, for: .horizontal)
        submitButton.setContentCompressionResistancePriority(.required, for: .horizontal)
        submitButton.addTarget(self, action: #selector(submitTapped), for: .touchUpInside)

        glassTop = glass.topAnchor.constraint(equalTo: contentView.topAnchor)
        NSLayoutConstraint.activate([
            glassTop,
            glass.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
            glass.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: Theme.Spacing.l),
            glass.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -Theme.Spacing.l),

            stack.topAnchor.constraint(equalTo: glass.topAnchor, constant: Self.inset - 2),
            stack.bottomAnchor.constraint(equalTo: glass.bottomAnchor, constant: -Self.inset),
            stack.leadingAnchor.constraint(equalTo: glass.leadingAnchor, constant: Self.inset),
            stack.trailingAnchor.constraint(equalTo: glass.trailingAnchor, constant: -Self.inset),
        ])
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    var gapAbove: CGFloat = 0 {
        didSet { glassTop.constant = gapAbove }
    }

    /// The card's first line, kept across every redraw so the mark the card blooms out of is the
    /// same view from the first frame to the last: a tinted question mark, what the question is
    /// about (or who is asking, when the agent named no topic), and Skip at the far end.
    private func buildHead() {
        mark.contentMode = .center
        mark.tintColor = Theme.Color.accent
        mark.backgroundColor = Theme.Color.accent.withAlphaComponent(0.15)
        mark.layer.cornerRadius = Self.markSide / 2
        mark.layer.cornerCurve = .continuous
        mark.isAccessibilityElement = true
        mark.accessibilityLabel = String(localized: "The agent has a question")
        mark.translatesAutoresizingMaskIntoConstraints = false
        mark.widthAnchor.constraint(equalToConstant: Self.markSide).isActive = true
        mark.heightAnchor.constraint(equalToConstant: Self.markSide).isActive = true

        topic.numberOfLines = 1
        topic.lineBreakMode = .byTruncatingTail
        topic.adjustsFontForContentSizeCategory = true
        topic.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        skipButton.setTitle(String(localized: "Skip"), for: .normal)
        skipButton.titleLabel?.font = Theme.Ramp.font(.control)
        skipButton.titleLabel?.adjustsFontForContentSizeCategory = true
        skipButton.setTitleColor(Theme.Color.secondaryLabel, for: .normal)
        skipButton.addTarget(self, action: #selector(skipTapped), for: .touchUpInside)
        skipButton.setContentHuggingPriority(.required, for: .horizontal)
        skipButton.setContentCompressionResistancePriority(.required, for: .horizontal)

        [mark, topic, UIView(), skipButton].forEach(head.addArrangedSubview)
        head.axis = .horizontal
        head.spacing = Theme.Spacing.s
        head.alignment = .center
        stack.addArrangedSubview(head)
    }

    /// The head wears the first question's topic in the accent, set as a label rather than a
    /// heading; with no topic it says who is asking, quietly.
    private func dressHead(for request: QuestionRequest) {
        mark.image = UIImage(
            systemName: submitted ? "checkmark" : "questionmark",
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 11, weight: .bold))
        skipButton.isHidden = submitted
        let header = request.questions.first?.header ?? ""
        topic.attributedText =
            header.isEmpty
            ? NSAttributedString(
                string: String(localized: "The agent has a question"),
                attributes: Theme.Ramp.attributes(.panelFootnote, color: Theme.Color.secondaryLabel))
            : NSAttributedString(
                string: header.uppercased(),
                attributes: Theme.Ramp.attributes(.sectionLabel, color: Theme.Color.accent))
        topic.isAccessibilityElement = !header.isEmpty
    }

    func configure(
        request: QuestionRequest,
        selection: Selection,
        submitted: Bool = false,
        onSelectionChanged: @escaping (Selection) -> Void,
        onSubmit: @escaping ([[String]]) -> Void,
        onEditingBegan: @escaping () -> Void,
        onSkip: @escaping () -> Void
    ) {
        if self.request?.id != request.id { discardRows() }
        self.submitted = submitted
        stack.alpha = submitted ? 0.6 : 1
        stack.isUserInteractionEnabled = !submitted
        self.request = request
        self.selection = selection
        self.onSelectionChanged = onSelectionChanged
        self.onSubmit = onSubmit
        self.onEditingBegan = onEditingBegan
        self.onSkip = onSkip
        rebuild()
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        endEditing(true)
        AskArrival.settle(self)
        request = nil
        discardRows()
    }

    /// The rows a rebuild keeps hold of: the option buttons it restyles in place, and the fields
    /// whose text — and whose keyboard — must survive a card being drawn again around them. They
    /// belong to one ask only, so a cell handed a different question starts from nothing.
    private func discardRows() {
        answerFields.values.forEach { $0.removeFromSuperview() }
        answerFields.removeAll()
        optionButtons.removeAll()
    }

    private var isSingleTapFastPath: Bool {
        guard let request else { return false }
        return request.questions.count == 1
            && !(request.questions.first?.multiple ?? false)
    }

    private func rebuild() {
        let editing = answerFields.first { $0.value.isFirstResponder }?.key
        stack.arrangedSubviews.filter { $0 !== head }.forEach { $0.removeFromSuperview() }
        optionButtons.removeAll()
        guard let request else { return }
        dressHead(for: request)
        stack.setCustomSpacing(Theme.Spacing.xs + 2, after: head)

        let answers = !isSingleTapFastPath
        for (questionIndex, item) in request.questions.enumerated() {
            if questionIndex > 0, !item.header.isEmpty {
                let chip = Self.headerChip(item.header)
                stack.addArrangedSubview(chip)
                stack.setCustomSpacing(Theme.Spacing.xs + 2, after: chip)
            }
            let question = UILabel()
            question.text = item.question
            question.font = Theme.Ramp.font(.cardTitle)
            question.adjustsFontForContentSizeCategory = true
            question.numberOfLines = 0
            stack.addArrangedSubview(question)
            stack.setCustomSpacing(Theme.Spacing.s, after: question)

            let tiles = item.options.enumerated().map { optionIndex, option in
                optionRow(
                    option: option,
                    selected: selection.picked[questionIndex]?.contains(optionIndex) ?? false,
                    questionIndex: questionIndex, optionIndex: optionIndex,
                    multiple: item.multiple)
            }
            if sideBySide(item) {
                let row = UIStackView(arrangedSubviews: tiles)
                row.axis = .horizontal
                row.spacing = Self.optionGap
                row.distribution = .fillEqually
                stack.addArrangedSubview(row)
            } else {
                tiles.forEach(stack.addArrangedSubview)
            }
            let last = questionIndex == request.questions.count - 1
            if item.custom || item.options.isEmpty {
                let field = answerField(questionIndex: questionIndex, item: item)
                stack.addArrangedSubview(answers && last ? Self.pair(field, submitButton) : field)
            } else if answers && last {
                stack.addArrangedSubview(Self.pair(UIView(), submitButton))
            }
            if !last {
                stack.setCustomSpacing(Theme.Spacing.l, after: stack.arrangedSubviews.last!)
            }
        }
        if answers {
            submitButton.setTitle(String(localized: "Answer"))
            submitButton.isEnabled = selection.answers(for: request) != nil
        }
        if let editing, !submitted { answerFields[editing]?.becomeFirstResponder() }
    }

    private static func pair(_ lead: UIView, _ trail: UIView) -> UIView {
        let row = UIStackView(arrangedSubviews: [lead, trail])
        row.axis = .horizontal
        row.spacing = Theme.Spacing.s
        row.alignment = .fill
        return row
    }

    /// Options with nothing under their words stand in one row when every one of them fits its
    /// share of the card at the reader's type size; anything with a description, or more than
    /// three, keeps a line of its own.
    private func sideBySide(_ item: QuestionRequest.Item) -> Bool {
        let count = item.options.count
        guard (2...3).contains(count), item.options.allSatisfy({ $0.description.isEmpty }) else {
            return false
        }
        let width = contentView.bounds.width - 2 * (Theme.Spacing.l + Self.inset)
        guard width > 0 else { return false }
        let column = (width - Self.optionGap * CGFloat(count - 1)) / CGFloat(count)
        let chrome = Self.tileInsets.leading + Self.tileInsets.trailing + Self.markPoint + 6 + Theme.Spacing.s
        let font = Self.tileTitleFont
        return item.options.allSatisfy { option in
            (option.label as NSString).size(withAttributes: [.font: font]).width + chrome <= column
        }
    }

    private func optionRow(
        option: QuestionRequest.Option, selected: Bool,
        questionIndex: Int, optionIndex: Int, multiple: Bool
    ) -> UIButton {
        let button = UIButton(type: .custom)
        button.contentHorizontalAlignment = .leading
        button.addAction(
            UIAction { [weak self] _ in
                self?.optionTapped(questionIndex: questionIndex, optionIndex: optionIndex, multiple: multiple)
            }, for: .touchUpInside)
        optionButtons["\(questionIndex):\(optionIndex)"] = button
        button.heightAnchor.constraint(greaterThanOrEqualToConstant: TouchSlop.hit).isActive = true
        button.configurationUpdateHandler = { button in
            let scale: CGFloat = button.isHighlighted ? 0.97 : 1
            UIView.animate(
                springDuration: 0.22, bounce: 0.3, initialSpringVelocity: 0, delay: 0,
                options: [.allowUserInteraction, .beginFromCurrentState]
            ) {
                button.transform = CGAffineTransform(scaleX: scale, y: scale)
            }
        }
        style(button, as: option, selected: selected, multiple: multiple)
        return button
    }

    /// An option wears its state rather than being rebuilt into it: a card with a half-typed
    /// answer in it is redrawn every time a box is ticked, and redrawing a field is how a keyboard
    /// gets closed under somebody's thumb.
    private func style(
        _ button: UIButton, as option: QuestionRequest.Option, selected: Bool, multiple: Bool
    ) {
        button.configuration = Self.tile(
            option.label, detail: option.description, selected: selected, multiple: multiple)
        button.accessibilityTraits = selected ? [.button, .selected] : .button
    }

    private static let tileInsets = NSDirectionalEdgeInsets(top: 8, leading: 10, bottom: 8, trailing: 12)
    private static let markPoint: CGFloat = 17

    private static var tileTitleFont: UIFont {
        UIFontMetrics(forTextStyle: .body).scaledFont(for: .systemFont(ofSize: 15, weight: .semibold))
    }

    /// One answer as a tile: the mark that says how many it takes, the answer in words and what
    /// it means under them; chosen, the accent edges it and washes behind it.
    static func tile(_ label: String, detail: String, selected: Bool, multiple: Bool) -> UIButton.Configuration {
        var config = UIButton.Configuration.plain()
        config.background.backgroundColor =
            selected
            ? Theme.Color.accent.withAlphaComponent(0.12)
            : Theme.Color.secondaryBackground
        config.background.cornerRadius = Theme.Radius.card - 3
        config.background.strokeColor = Theme.Color.accent
        config.background.strokeWidth = selected ? 1.5 : 0
        config.contentInsets = tileInsets
        var titleAttr = AttributedString(label)
        titleAttr.font = tileTitleFont
        titleAttr.foregroundColor = Theme.Color.label
        config.attributedTitle = titleAttr
        if !detail.isEmpty {
            var subAttr = AttributedString(detail)
            subAttr.font = Theme.Ramp.font(.panelDetail)
            subAttr.foregroundColor = Theme.Color.secondaryLabel
            config.attributedSubtitle = subAttr
            config.titlePadding = 1
        }
        let mark =
            selected
            ? (multiple ? "checkmark.square.fill" : "checkmark.circle.fill")
            : (multiple ? "square" : "circle")
        config.image = UIImage(
            systemName: mark,
            withConfiguration: UIImage.SymbolConfiguration(pointSize: markPoint, weight: selected ? .semibold : .regular))
        config.imagePadding = Theme.Spacing.s
        let tint = selected ? Theme.Color.accent : Theme.Color.tertiaryLabel
        config.imageColorTransformer = UIConfigurationColorTransformer { _ in tint }
        return config
    }

    /// The topic of a second or later question as a small capsule, so it reads as a label and not
    /// as a heading.
    static func headerChip(_ text: String) -> UIView {
        let label = UILabel()
        label.attributedText = NSAttributedString(
            string: text.uppercased(),
            attributes: Theme.Ramp.attributes(.sectionLabel, color: Theme.Color.accent))
        let chip = UIView()
        chip.backgroundColor = Theme.Color.accent.withAlphaComponent(0.12)
        chip.layer.cornerRadius = 10
        chip.layer.cornerCurve = .continuous
        label.translatesAutoresizingMaskIntoConstraints = false
        chip.addSubview(label)
        NSLayoutConstraint.activate([
            label.topAnchor.constraint(equalTo: chip.topAnchor, constant: 3),
            label.bottomAnchor.constraint(equalTo: chip.bottomAnchor, constant: -3),
            label.leadingAnchor.constraint(equalTo: chip.leadingAnchor, constant: 8),
            label.trailingAnchor.constraint(equalTo: chip.trailingAnchor, constant: -8),
        ])
        let holder = UIStackView(arrangedSubviews: [chip, UIView()])
        holder.axis = .horizontal
        return holder
    }

    /// The answer nobody listed. Every ask takes one — the reply travels back as an ordinary
    /// message — so the card always offers a line to type it on rather than hiding it behind a
    /// sheet: an option you have to go looking for is an option that reads as absent, and the
    /// answer the agent needs is often the one it did not think to offer.
    ///
    /// The field is kept across rebuilds so that ticking a box beside it neither empties it nor
    /// closes the keyboard, and what is typed is reported like any other selection — which is
    /// what puts it in the draft store, keystroke by keystroke, so a half-written answer outlives
    /// the app being closed on the question it answers.
    private func answerField(questionIndex: Int, item: QuestionRequest.Item) -> UIView {
        let field = answerFields[questionIndex] ?? makeAnswerField(questionIndex: questionIndex, item: item)
        answerFields[questionIndex] = field
        if !field.isFirstResponder { field.text = selection.custom[questionIndex] ?? "" }
        field.isEnabled = !submitted
        return field
    }

    private func makeAnswerField(questionIndex: Int, item: QuestionRequest.Item) -> AnswerField {
        let field = AnswerField()
        let fastPath = isSingleTapFastPath
        field.placeholder = String(localized: "Type your answer")
        field.accessibilityLabel = item.question
        field.font = Theme.Ramp.font(.answer)
        field.adjustsFontForContentSizeCategory = true
        field.textColor = Theme.Color.label
        field.backgroundColor = Theme.Color.secondaryBackground
        field.layer.cornerRadius = Theme.Radius.card - 3
        field.layer.cornerCurve = .continuous
        field.layer.borderColor = Theme.Color.accent.cgColor
        field.addAction(
            UIAction { [weak field] _ in
                field?.layer.borderWidth = 1.5
                field?.layer.borderColor = Theme.Color.accent.cgColor
            }, for: .editingDidBegin)
        field.addAction(
            UIAction { [weak field] _ in
                field?.layer.borderWidth = 0
            }, for: [.editingDidEnd, .editingDidEndOnExit])
        field.clearButtonMode = .whileEditing
        field.returnKeyType = fastPath ? .send : .done
        field.enablesReturnKeyAutomatically = true
        field.heightAnchor.constraint(greaterThanOrEqualToConstant: TouchSlop.hit).isActive = true
        field.addAction(
            UIAction { [weak self] _ in
                self?.answerTyped(questionIndex: questionIndex, multiple: item.multiple)
            }, for: .editingChanged)
        field.addAction(
            UIAction { [weak self] _ in self?.onEditingBegan?() }, for: .editingDidBegin)
        field.addAction(
            UIAction { [weak self] _ in self?.answerEntered(questionIndex: questionIndex) },
            for: .primaryActionTriggered)
        return field
    }

    /// A typed answer and a ticked option are the same answer to a question that takes one, so
    /// typing takes the ticks off. On a question that takes several, both stand.
    private func answerTyped(questionIndex: Int, multiple: Bool) {
        guard let request, !submitted else { return }
        let text =
            answerFields[questionIndex]?.text?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        selection.custom[questionIndex] = text.isEmpty ? nil : text
        if !multiple, !text.isEmpty, selection.picked[questionIndex]?.isEmpty == false {
            selection.picked[questionIndex] = []
            restyle(questionIndex)
        }
        onSelectionChanged?(selection)
        submitButton.isEnabled = selection.answers(for: request) != nil
    }

    /// Return sends where a tap on an option would have: one question, one answer, nothing else
    /// to fill in. Anywhere else it just puts the keyboard away, because the ask is not finished.
    private func answerEntered(questionIndex: Int) {
        guard let request, !submitted,
            let text = answerFields[questionIndex]?.text?
                .trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty
        else { return }
        selection.custom[questionIndex] = text
        guard isSingleTapFastPath else {
            onSelectionChanged?(selection)
            answerFields[questionIndex]?.resignFirstResponder()
            return
        }
        selection.picked[questionIndex] = []
        onSelectionChanged?(selection)
        guard let answers = selection.answers(for: request) else { return }
        Theme.Haptics.send()
        markSubmitted()
        rebuild()
        onSubmit?(answers)
    }

    private func restyle(_ questionIndex: Int) {
        guard let item = request?.questions[safe: questionIndex] else { return }
        for (optionIndex, option) in item.options.enumerated() {
            guard let button = optionButtons["\(questionIndex):\(optionIndex)"] else { continue }
            UIView.transition(with: button, duration: 0.18, options: [.transitionCrossDissolve, .allowUserInteraction]) {
                self.style(
                    button, as: option,
                    selected: self.selection.picked[questionIndex]?.contains(optionIndex) ?? false,
                    multiple: item.multiple)
            }
        }
    }

    /// Answering resolves the pending question server-side exactly once, so
    /// the card stops accepting taps until it is configured with a new request.
    private func markSubmitted() {
        submitted = true
        stack.isUserInteractionEnabled = false
        endEditing(true)
        if let request { dressHead(for: request) }
        UIView.animate(withDuration: 0.25) { self.stack.alpha = 0.6 }
    }

    private func optionTapped(questionIndex: Int, optionIndex: Int, multiple: Bool) {
        Theme.Haptics.selection()
        guard let request, !submitted else { return }
        var picked = selection.picked[questionIndex] ?? []
        if multiple {
            if picked.contains(optionIndex) { picked.remove(optionIndex) } else { picked.insert(optionIndex) }
        } else {
            picked = [optionIndex]
        }
        selection.picked[questionIndex] = picked
        if isSingleTapFastPath { selection.custom[questionIndex] = nil }
        onSelectionChanged?(selection)
        if isSingleTapFastPath, let answers = selection.answers(for: request) {
            markSubmitted()
            rebuild()
            onSubmit?(answers)
            return
        }
        restyle(questionIndex)
        submitButton.isEnabled = selection.answers(for: request) != nil
    }

    @objc private func submitTapped() {
        guard let request, !submitted, let answers = selection.answers(for: request) else { return }
        Theme.Haptics.send()
        markSubmitted()
        onSubmit?(answers)
    }

    @objc private func skipTapped() {
        guard !submitted else { return }
        Theme.Haptics.warning()
        markSubmitted()
        onSkip?()
    }
}

extension QuestionCell: AskArrivalCell {
    var arrivalCast: AskArrival.Cast? {
        guard request != nil else { return nil }
        let lines = stack.arrangedSubviews.filter { $0 !== head && !$0.isHidden }
        return AskArrival.Cast(
            shell: glass, effect: glassEffect, mark: mark, rows: [topic, skipButton] + lines,
            tint: Theme.Color.accent)
    }
}

/// The line an answer of your own is written on: the same ground and the same corner as the
/// options above it, inset far enough that the text starts where their labels do.
private final class AnswerField: UITextField {
    private static let padding = UIEdgeInsets(top: 10, left: 12, bottom: 10, right: 12)
    private static let clearWidth: CGFloat = 28

    override func textRect(forBounds bounds: CGRect) -> CGRect { inset(bounds) }
    override func placeholderRect(forBounds bounds: CGRect) -> CGRect { inset(bounds) }
    override func editingRect(forBounds bounds: CGRect) -> CGRect {
        var rect = inset(bounds)
        if clearButtonMode != .never { rect.size.width -= Self.clearWidth }
        return rect
    }

    override func clearButtonRect(forBounds bounds: CGRect) -> CGRect {
        super.clearButtonRect(forBounds: bounds).offsetBy(dx: -Self.padding.right + 4, dy: 0)
    }

    private func inset(_ bounds: CGRect) -> CGRect { bounds.inset(by: Self.padding) }
}
