import TailscodeCore
import UIKit

/// Clean: one slider for how much reading a reply asks of the person, a preview that rewrites the
/// person's own last long reply as it moves, what is never cut, their own rules, and the three
/// switches behind Fine-tune. Everything it changes is the one recipe in Core (`CleanSetting`).
final class CleanSettingsViewController: UIViewController, UITextFieldDelegate {
    private let scroll = UIScrollView()
    private let stack = UIStackView()
    private let previewCard = UIView()
    private let previewBar = UILabel()
    private let previewText = UILabel()
    private let previewQuestions = UILabel()
    private let previewSource = UILabel()
    private let stopName = UILabel()
    private let stopCaption = UILabel()
    private let stopExplanation = UILabel()
    private let slider = UISlider()
    private let ticks = UIStackView()
    private let keeps = UIStackView()
    private let rules = UITextField()
    private let shorter = UISwitch()
    private let tells = UISwitch()
    private let tidies = UISwitch()
    private let teller = UILabel()
    private let receipt = UILabel()
    private var shownLevel: CleanLevel = CleanSetting.current.level
    private var settle: DispatchWorkItem?

    override func viewDidLoad() {
        super.viewDidLoad()
        title = CleanSetting.title
        view.backgroundColor = Theme.Color.groupedBackground
        build()
        refresh(settled: true)
        NotificationCenter.default.addObserver(
            self, selector: #selector(cleanChanged(_:)), name: CleanSetting.didChange, object: nil)
    }

    /// A model's version of the preview landed.
    @objc private func cleanChanged(_ note: Notification) {
        guard CleanChange.key(note) == "preview" else { return }
        refreshPreview(settled: false)
    }

    private func build() {
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.alwaysBounceVertical = true
        scroll.keyboardDismissMode = .interactive
        view.addSubview(scroll)
        stack.axis = .vertical
        stack.spacing = 22
        stack.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(stack)
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: view.topAnchor),
            scroll.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            scroll.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            stack.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor, constant: 16),
            stack.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor, constant: -32),
            stack.leadingAnchor.constraint(equalTo: scroll.readableContentGuide.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: scroll.readableContentGuide.trailingAnchor),
        ])
        stack.addArrangedSubview(buildPreview())
        stack.addArrangedSubview(buildSlider())
        stack.addArrangedSubview(section(Localized.text("Always keep"), body: buildKeeps()))
        stack.addArrangedSubview(section(Localized.text("Your rules"), body: buildRules()))
        stack.addArrangedSubview(section(Localized.text("Fine-tune"), body: buildFineTune()))
        receipt.font = Theme.Ramp.font(.rowDetail)
        receipt.textColor = Theme.Color.secondaryLabel
        receipt.numberOfLines = 0
        stack.addArrangedSubview(receipt)
    }

    private func buildPreview() -> UIView {
        previewCard.backgroundColor = Theme.Color.secondaryBackground
        previewCard.layer.cornerRadius = 22
        previewCard.layer.cornerCurve = .continuous
        let inner = UIStackView(arrangedSubviews: [previewSource, previewText, previewQuestions, previewBar])
        inner.axis = .vertical
        inner.spacing = 10
        inner.translatesAutoresizingMaskIntoConstraints = false
        previewCard.addSubview(inner)
        NSLayoutConstraint.activate([
            inner.topAnchor.constraint(equalTo: previewCard.topAnchor, constant: 16),
            inner.bottomAnchor.constraint(equalTo: previewCard.bottomAnchor, constant: -16),
            inner.leadingAnchor.constraint(equalTo: previewCard.leadingAnchor, constant: 16),
            inner.trailingAnchor.constraint(equalTo: previewCard.trailingAnchor, constant: -16),
        ])
        previewSource.font = Theme.Ramp.font(.sectionLabel)
        previewSource.textColor = Theme.Color.tertiaryLabel
        previewText.font = Theme.Ramp.font(.answer)
        previewText.adjustsFontForContentSizeCategory = true
        previewText.numberOfLines = 18
        previewText.lineBreakMode = .byTruncatingTail
        previewText.textColor = Theme.Color.label
        previewQuestions.font = Theme.Ramp.font(.rowDetail)
        previewQuestions.textColor = Theme.Color.accent
        previewQuestions.numberOfLines = 0
        previewBar.font = Theme.Ramp.font(.rowMeta)
        previewBar.numberOfLines = 0
        return previewCard
    }

    private func buildSlider() -> UIView {
        stopName.font = UIFontMetrics(forTextStyle: .largeTitle).scaledFont(for: .systemFont(ofSize: 30, weight: .bold))
        stopName.adjustsFontForContentSizeCategory = true
        stopName.textColor = Theme.Color.label
        stopCaption.font = UIFontMetrics(forTextStyle: .title3).scaledFont(for: .systemFont(ofSize: 19, weight: .semibold))
        stopCaption.adjustsFontForContentSizeCategory = true
        stopCaption.textColor = Theme.Color.special
        stopExplanation.font = Theme.Ramp.font(.rowDetail)
        stopExplanation.textColor = Theme.Color.secondaryLabel
        stopExplanation.numberOfLines = 0
        slider.minimumValue = 0
        slider.maximumValue = Float(CleanLevel.allCases.count - 1)
        slider.value = Float(shownLevel.rawValue)
        slider.minimumTrackTintColor = Theme.Color.accent
        slider.accessibilityLabel = CleanSetting.title
        slider.addTarget(self, action: #selector(slid), for: .valueChanged)
        slider.addTarget(self, action: #selector(released), for: [.touchUpInside, .touchUpOutside, .touchCancel])
        ticks.axis = .horizontal
        ticks.distribution = .equalSpacing
        for level in CleanLevel.allCases {
            let tick = UIButton(type: .system)
            var config = UIButton.Configuration.plain()
            config.contentInsets = .zero
            config.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
                var outgoing = incoming
                outgoing.font = Theme.Ramp.font(.rowMeta)
                return outgoing
            }
            tick.configuration = config
            tick.tag = level.rawValue
            tick.addAction(UIAction { [weak self] _ in self?.choose(level, settled: true) }, for: .touchUpInside)
            ticks.addArrangedSubview(tick)
        }
        let words = UIStackView(arrangedSubviews: [stopName, stopCaption, stopExplanation])
        words.axis = .vertical
        words.spacing = 4
        let all = UIStackView(arrangedSubviews: [words, slider, ticks])
        all.axis = .vertical
        all.spacing = 12
        all.setCustomSpacing(4, after: slider)
        return all
    }

    private func buildKeeps() -> UIView {
        keeps.axis = .vertical
        keeps.spacing = 8
        let row1 = UIStackView()
        let row2 = UIStackView()
        for row in [row1, row2] {
            row.axis = .horizontal
            row.spacing = 8
            keeps.addArrangedSubview(row)
        }
        for (index, keep) in CleanKeep.allCases.enumerated() {
            let button = UIButton(configuration: .plain())
            button.tag = index
            button.addAction(UIAction { [weak self] _ in self?.flip(keep) }, for: .touchUpInside)
            (index < 3 ? row1 : row2).addArrangedSubview(button)
        }
        var locked = UIButton.Configuration.gray()
        locked.cornerStyle = .capsule
        locked.title = Localized.text("Questions")
        locked.image = UIImage(systemName: "lock.fill")
        locked.imagePadding = 4
        locked.baseForegroundColor = Theme.Color.secondaryLabel
        let lock = UIButton(configuration: locked)
        lock.isUserInteractionEnabled = false
        lock.accessibilityLabel = Localized.text("Questions are always kept")
        row2.addArrangedSubview(lock)
        row1.addArrangedSubview(UIView())
        row2.addArrangedSubview(UIView())
        return keeps
    }

    private func buildRules() -> UIView {
        rules.placeholder = Localized.text("Lead with the verdict. Never recap.")
        rules.font = Theme.Ramp.font(.answer)
        rules.borderStyle = .roundedRect
        rules.returnKeyType = .done
        rules.clearButtonMode = .whileEditing
        rules.delegate = self
        rules.text = CleanSetting.current.rules
        rules.addTarget(self, action: #selector(rulesEdited), for: .editingDidEnd)
        let hint = UILabel()
        hint.text = Localized.text("The agent and the model that tidies both read this line.")
        hint.font = Theme.Ramp.font(.rowDetail)
        hint.textColor = Theme.Color.secondaryLabel
        hint.numberOfLines = 0
        let column = UIStackView(arrangedSubviews: [rules, hint])
        column.axis = .vertical
        column.spacing = 6
        return column
    }

    private func buildFineTune() -> UIView {
        let isPhone = traitCollection.userInterfaceIdiom == .phone
        let rows = [
            switchRow(
                shorter, title: isPhone ? Localized.text("One stop shorter on iPhone") : Localized.text("One stop shorter on a phone"),
                detail: Localized.text("A small screen reads the next stop down.")) { $0.smallerScreensShorter = $1 },
            switchRow(
                tells, title: Localized.text("Ask the agent to write less"),
                detail: Localized.text("Words nobody reads are never written, paid for or streamed.")) { $0.tellsAgent = $1 },
            switchRow(
                tidies, title: Localized.text("Tidy with a model"),
                detail: nil) { $0.modelTidies = $1 },
        ]
        teller.font = Theme.Ramp.font(.rowDetail)
        teller.textColor = Theme.Color.secondaryLabel
        teller.numberOfLines = 0
        var rename = UIButton.Configuration.plain()
        rename.title = Localized.text("Rename this stop")
        rename.contentInsets = .zero
        let renameButton = UIButton(configuration: rename)
        renameButton.contentHorizontalAlignment = .leading
        renameButton.addAction(UIAction { [weak self] _ in self?.renameStop() }, for: .touchUpInside)
        let column = UIStackView(arrangedSubviews: rows + [teller, renameButton])
        column.axis = .vertical
        column.spacing = 14
        return column
    }

    private func switchRow(
        _ toggle: UISwitch, title: String, detail: String?, change: @escaping (inout CleanRecipe, Bool) -> Void
    ) -> UIView {
        let label = UILabel()
        label.text = title
        label.font = Theme.Ramp.font(.rowTitle)
        label.numberOfLines = 0
        let words = UIStackView(arrangedSubviews: [label])
        words.axis = .vertical
        words.spacing = 2
        if let detail {
            let sub = UILabel()
            sub.text = detail
            sub.font = Theme.Ramp.font(.rowDetail)
            sub.textColor = Theme.Color.secondaryLabel
            sub.numberOfLines = 0
            words.addArrangedSubview(sub)
        }
        toggle.onTintColor = Theme.Color.accent
        toggle.addAction(
            UIAction { [weak self] action in
                guard let on = (action.sender as? UISwitch)?.isOn else { return }
                CleanSetting.update { change(&$0, on) }
                self?.refresh(settled: true)
            }, for: .valueChanged)
        toggle.accessibilityLabel = title
        let row = UIStackView(arrangedSubviews: [words, toggle])
        row.axis = .horizontal
        row.alignment = .center
        row.spacing = 12
        return row
    }

    private func section(_ title: String, body: UIView) -> UIView {
        let label = UILabel()
        label.text = title.uppercased()
        label.font = Theme.Ramp.font(.sectionLabel)
        label.textColor = Theme.Color.secondaryLabel
        label.accessibilityTraits = .header
        let column = UIStackView(arrangedSubviews: [label, body])
        column.axis = .vertical
        column.spacing = 8
        return column
    }

    @objc private func slid() {
        let level = CleanLevel(rawValue: Int(slider.value.rounded())) ?? .edited
        guard level != shownLevel else { return }
        UISelectionFeedbackGenerator().selectionChanged()
        choose(level, settled: false)
    }

    @objc private func released() {
        slider.setValue(Float(shownLevel.rawValue), animated: true)
        choose(shownLevel, settled: true)
    }

    private func choose(_ level: CleanLevel, settled: Bool) {
        shownLevel = level
        slider.setValue(Float(level.rawValue), animated: settled)
        CleanSetting.update { $0.level = level }
        refresh(settled: settled)
    }

    private func flip(_ keep: CleanKeep) {
        UISelectionFeedbackGenerator().selectionChanged()
        CleanSetting.update { recipe in
            if recipe.keeps.contains(keep) { recipe.keeps.remove(keep) } else { recipe.keeps.insert(keep) }
        }
        refresh(settled: true)
    }

    @objc private func rulesEdited() {
        let line = rules.text ?? ""
        CleanSetting.update { $0.rules = String(line.prefix(CleanRecipe.ruleLimit)) }
        refresh(settled: true)
    }

    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        textField.resignFirstResponder()
        return true
    }

    func textField(_ textField: UITextField, shouldChangeCharactersIn range: NSRange, replacementString string: String) -> Bool {
        let now = (textField.text ?? "") as NSString
        return now.replacingCharacters(in: range, with: string).count <= CleanRecipe.ruleLimit
    }

    private func renameStop() {
        let level = shownLevel
        let alert = UIAlertController(
            title: Localized.text("Rename this stop"), message: level.title, preferredStyle: .alert)
        alert.addTextField { field in
            field.text = CleanSetting.current.names[level.id]
            field.placeholder = level.title
            field.autocapitalizationType = .words
        }
        alert.addAction(UIAlertAction(title: Localized.text("Cancel"), style: .cancel))
        alert.addAction(
            UIAlertAction(title: Localized.text("Save"), style: .default) { [weak self, weak alert] _ in
                let name = alert?.textFields?.first?.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                CleanSetting.update { $0.names[level.id] = name.isEmpty ? nil : String(name.prefix(24)) }
                self?.refresh(settled: true)
            })
        present(alert, animated: true)
    }

    private func refresh(settled: Bool) {
        let recipe = CleanSetting.current
        stopName.text = recipe.name(of: shownLevel)
        stopCaption.text = shownLevel.caption
        stopExplanation.text = shownLevel.explanation
        for case let tick as UIButton in ticks.arrangedSubviews {
            guard let level = CleanLevel(rawValue: tick.tag) else { continue }
            tick.configuration?.title = recipe.name(of: level)
            tick.tintColor = level == shownLevel ? Theme.Color.accent : Theme.Color.tertiaryLabel
            tick.accessibilityTraits = level == shownLevel ? [.button, .selected] : .button
        }
        for row in keeps.arrangedSubviews.compactMap({ $0 as? UIStackView }) {
            for case let button as UIButton in row.arrangedSubviews where button.isUserInteractionEnabled {
                let keep = CleanKeep.allCases[button.tag]
                let on = recipe.keeps.contains(keep)
                var config: UIButton.Configuration = on ? .filled() : .gray()
                config.cornerStyle = .capsule
                config.title = keep.title
                if on {
                    config.baseBackgroundColor = Theme.Color.accent
                    config.baseForegroundColor = Theme.Color.onAccent
                }
                button.configuration = config
                button.accessibilityTraits = on ? [.button, .selected] : .button
            }
        }
        shorter.isOn = recipe.smallerScreensShorter
        tells.isOn = recipe.tellsAgent
        tidies.isOn = recipe.modelTidies
        teller.text = CleanTellerWords.line(CleanDesk.shared.teller(for: recipe), recipe: recipe)
        receipt.text = CleanReceipt.line()
        receipt.isHidden = receipt.text == nil
        refreshPreview(settled: false)
        settle?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.refreshPreview(settled: true) }
        settle = work
        DispatchQueue.main.asyncAfter(deadline: .now() + (settled ? 0.25 : 0.7), execute: work)
    }

    private func refreshPreview(settled: Bool) {
        let source = CleanPreviewSource.text
        previewSource.text = (CleanPreviewSource.isSample
            ? Localized.text("A sample reply") : Localized.text("Your last long reply")).uppercased()
        let shown = CleanTranscript.preview(source, level: shownLevel, settled: settled)
        previewText.attributedText = Self.markdown(shown.text)
        let questions = shown.decisions.map { "\u{2192} " + $0.question }
        previewQuestions.text = questions.joined(separator: "\n")
        previewQuestions.isHidden = questions.isEmpty
        if let bar = shown.bar {
            let seconds = { (words: Int) in Int((Double(words) / CleanReceipt.readingWordsPerMinute * 60).rounded()) }
            let time = Localized.text("%@ → %@ to read", Self.duration(seconds(bar.wordsBefore)), Self.duration(seconds(bar.wordsAfter)))
            previewBar.text = bar.writing ? "\(bar.line) · \(time) · " + Localized.text("tidying…") : "\(bar.line) · \(time)"
            previewBar.textColor = bar.writer == nil ? Theme.Color.tertiaryLabel : Theme.Color.special
            previewBar.isHidden = false
        } else {
            previewBar.text = Localized.text("%ld words, as written", CleanText.words(source))
            previewBar.textColor = Theme.Color.tertiaryLabel
        }
    }

    private static func duration(_ seconds: Int) -> String {
        seconds < 60 ? Localized.text("%ld s", seconds) : Localized.text("%ld min %ld s", seconds / 60, seconds % 60)
    }

    private static func markdown(_ text: String) -> NSAttributedString {
        let font = Theme.Ramp.font(.answer)
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        guard var parsed = try? AttributedString(markdown: text, options: options) else {
            return NSAttributedString(string: text, attributes: [.font: font])
        }
        parsed.font = font
        parsed.foregroundColor = Theme.Color.label
        let out = NSMutableAttributedString(parsed)
        out.enumerateAttribute(.inlinePresentationIntent, in: NSRange(location: 0, length: out.length)) { value, range, _ in
            guard let raw = value as? UInt, InlinePresentationIntent(rawValue: raw).contains(.stronglyEmphasized) else {
                return
            }
            out.addAttribute(.font, value: UIFont.systemFont(ofSize: font.pointSize, weight: .semibold), range: range)
        }
        return out
    }
}
