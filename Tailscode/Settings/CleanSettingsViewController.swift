import MidgarCore
import TailscodeCore
import UIKit

/// Clean: one dial for how much reading a reply asks of the person, a preview that rewrites the
/// person's own last long reply as it moves with a meter of what is left to read, what is never
/// cut, their own rules, and the switches behind Fine-tune. Everything it changes is the one
/// recipe in Core (`CleanSetting`).
final class CleanSettingsViewController: UIViewController, UITextFieldDelegate {
    private let scroll = UIScrollView()
    private let stack = UIStackView()
    private let stopHeader = UIStackView()
    private let stopSymbol = UIImageView()
    private let stopName = UILabel()
    private let stopCaption = UILabel()
    private let stopExplanation = UILabel()
    private let dial = CleanStopDial()
    private let previewSource = UILabel()
    private let previewCredit = UIButton(configuration: .plain())
    private let previewText = CleanFadingLabel()
    private let previewQuestions = UIStackView()
    private let meter = CleanMeterView()
    private let keeps = StudioChipFlow()
    private let rules = UITextField()
    private let rulesCount = UILabel()
    private let shorter = UISwitch()
    private let tells = UISwitch()
    private let tidies = UISwitch()
    private let teller = UILabel()
    private let renameValue = UILabel()
    private let receiptCard = UIView()
    private let receiptWords = UILabel()
    private let receiptLine = UILabel()
    private var shownLevel: CleanLevel = CleanSetting.current.level
    private var shownText: String?
    private var settle: DispatchWorkItem?

    override func viewDidLoad() {
        super.viewDidLoad()
        title = CleanSetting.title
        explain(.clean)
        navigationItem.largeTitleDisplayMode = .never
        view.backgroundColor = Theme.Color.groupedBackground
        build()
        refresh(settled: true, animated: false)
        NotificationCenter.default.addObserver(
            self, selector: #selector(cleanChanged(_:)), name: CleanSetting.didChange, object: nil)
    }

    /// A model's version of the preview landed.
    @objc private func cleanChanged(_ note: Notification) {
        guard CleanChange.key(note) == "preview" else { return }
        refreshPreview(settled: false, animated: true)
    }

    private func build() {
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.alwaysBounceVertical = true
        scroll.keyboardDismissMode = .interactive
        scroll.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 0, leading: 20, bottom: 0, trailing: 20)
        view.addSubview(scroll)
        stack.axis = .vertical
        stack.spacing = 28
        stack.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(stack)
        let column = scroll.paddedReadableGuide(padding: 20, within: scroll.frameLayoutGuide)
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: view.topAnchor),
            scroll.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            scroll.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            stack.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor, constant: 12),
            stack.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor, constant: -40),
            stack.leadingAnchor.constraint(equalTo: column.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: column.trailingAnchor),
        ])
        stack.addArrangedSubview(buildStop())
        stack.addArrangedSubview(buildPreview())
        stack.addArrangedSubview(
            section(
                Localized.text("Always keep"), body: buildKeeps(),
                footer: Localized.text("Questions to you are never cut, at any stop.")))
        stack.addArrangedSubview(
            section(
                Localized.text("Your rules"), body: buildRules(),
                footer: Localized.text("The agent and the model that tidies both read this line.")))
        stack.addArrangedSubview(section(Localized.text("Fine-tune"), body: buildFineTune(), footer: nil))
        stack.addArrangedSubview(buildReceipt())
    }

    private func buildStop() -> UIView {
        stopSymbol.tintColor = Theme.Color.accent
        stopSymbol.contentMode = .scaleAspectFit
        stopSymbol.preferredSymbolConfiguration = UIImage.SymbolConfiguration(textStyle: .title1, scale: .medium)
        stopSymbol.setContentHuggingPriority(.required, for: .horizontal)
        stopName.font = Theme.Font.display(.largeTitle, weight: .bold)
        stopName.adjustsFontForContentSizeCategory = true
        stopName.adjustsFontSizeToFitWidth = true
        stopName.minimumScaleFactor = 0.7
        stopName.textColor = Theme.Color.label
        let nameRow = UIStackView(arrangedSubviews: [stopSymbol, stopName])
        nameRow.axis = .horizontal
        nameRow.alignment = .center
        nameRow.spacing = 10
        stopCaption.font = UIFontMetrics(forTextStyle: .title3).scaledFont(for: .systemFont(ofSize: 19, weight: .semibold))
        stopCaption.adjustsFontForContentSizeCategory = true
        stopCaption.textColor = Theme.Color.special
        stopCaption.numberOfLines = 0
        stopExplanation.font = Theme.Ramp.font(.panelDetail)
        stopExplanation.textColor = Theme.Color.secondaryLabel
        stopExplanation.numberOfLines = 0
        dial.addTarget(self, action: #selector(dialMoved), for: .valueChanged)
        dial.addTarget(self, action: #selector(dialSettled), for: .primaryActionTriggered)
        [nameRow, stopCaption].forEach(stopHeader.addArrangedSubview)
        stopHeader.axis = .vertical
        stopHeader.spacing = 4
        let column = UIStackView(arrangedSubviews: [stopHeader, dial, stopExplanation])
        column.axis = .vertical
        column.spacing = 18
        column.setCustomSpacing(14, after: dial)
        return column
    }

    private func buildPreview() -> UIView {
        let card = Self.card()
        previewSource.font = Theme.Ramp.font(.sectionLabel)
        previewSource.textColor = Theme.Color.tertiaryLabel
        previewSource.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        var credit = UIButton.Configuration.tinted()
        credit.cornerStyle = .capsule
        credit.buttonSize = .mini
        credit.baseForegroundColor = Theme.Color.special
        credit.baseBackgroundColor = Theme.Color.special
        credit.imagePadding = 4
        credit.image = UIImage(systemName: "sparkles")
        credit.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(textStyle: .caption2)
        previewCredit.configuration = credit
        previewCredit.isUserInteractionEnabled = false
        previewCredit.setContentHuggingPriority(.required, for: .horizontal)
        let head = UIStackView(arrangedSubviews: [previewSource, previewCredit])
        head.axis = .horizontal
        head.alignment = .center
        head.spacing = 8
        previewText.font = Theme.Ramp.font(.answer)
        previewText.adjustsFontForContentSizeCategory = true
        previewText.numberOfLines = 14
        previewText.lineBreakMode = .byTruncatingTail
        previewText.textColor = Theme.Color.label
        previewQuestions.axis = .vertical
        previewQuestions.spacing = 6
        let rule = UIView()
        rule.backgroundColor = Theme.Color.separator
        rule.heightAnchor.constraint(equalToConstant: 1 / max(UIScreen.main.scale, 1)).isActive = true
        let inner = UIStackView(arrangedSubviews: [head, previewText, previewQuestions, rule, meter])
        inner.axis = .vertical
        inner.spacing = 12
        inner.setCustomSpacing(16, after: previewQuestions)
        inner.setCustomSpacing(14, after: rule)
        Self.fill(card, with: inner, inset: 18)
        return card
    }

    private func buildKeeps() -> UIView {
        var chips: [UIView] = CleanKeep.allCases.map { keep in
            let button = UIButton(configuration: .gray())
            button.addAction(UIAction { [weak self] _ in self?.flip(keep) }, for: .touchUpInside)
            button.accessibilityIdentifier = keep.rawValue
            return button
        }
        var locked = UIButton.Configuration.gray()
        locked.cornerStyle = .capsule
        locked.title = Localized.text("Questions")
        locked.image = UIImage(systemName: "lock.fill")
        locked.baseForegroundColor = Theme.Color.secondaryLabel
        let lock = UIButton(configuration: Self.chip(locked, bold: false))
        lock.isUserInteractionEnabled = false
        lock.accessibilityLabel = Localized.text("Questions are always kept")
        chips.append(lock)
        keeps.set(chips)
        return keeps
    }

    /// A keep chip's shared cut: a capsule in the subheadline face, a small symbol before the
    /// name, and padding that keeps two rows of chips under the height of one list row each.
    private static func chip(_ base: UIButton.Configuration, bold: Bool) -> UIButton.Configuration {
        var config = base
        config.cornerStyle = .capsule
        config.contentInsets = NSDirectionalEdgeInsets(top: 8, leading: 13, bottom: 8, trailing: 14)
        config.imagePadding = 6
        config.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(
            font: UIFont.preferredFont(forTextStyle: .footnote), scale: .small
        ).applying(UIImage.SymbolConfiguration(weight: bold ? .bold : .medium))
        config.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
            var outgoing = incoming
            outgoing.font = UIFontMetrics(forTextStyle: .subheadline).scaledFont(
                for: .systemFont(ofSize: 15, weight: bold ? .semibold : .medium))
            return outgoing
        }
        return config
    }

    private func buildRules() -> UIView {
        let card = Self.card()
        let quote = UIImageView(image: UIImage(systemName: "text.quote"))
        quote.tintColor = Theme.Color.accent
        quote.preferredSymbolConfiguration = UIImage.SymbolConfiguration(textStyle: .body)
        quote.setContentHuggingPriority(.required, for: .horizontal)
        rules.placeholder = Localized.text("Lead with the verdict. Never recap.")
        rules.font = Theme.Ramp.font(.answer)
        rules.adjustsFontForContentSizeCategory = true
        rules.borderStyle = .none
        rules.returnKeyType = .done
        rules.clearButtonMode = .whileEditing
        rules.delegate = self
        rules.text = CleanSetting.current.rules
        rules.addTarget(self, action: #selector(rulesEdited), for: .editingDidEnd)
        rules.addTarget(self, action: #selector(rulesTyped), for: .editingChanged)
        rulesCount.font = UIFont.monospacedDigitSystemFont(
            ofSize: Theme.Font.capped(.caption2, maximum: 14).pointSize, weight: .regular)
        rulesCount.textColor = Theme.Color.tertiaryLabel
        rulesCount.setContentHuggingPriority(.required, for: .horizontal)
        let row = UIStackView(arrangedSubviews: [quote, rules, rulesCount])
        row.axis = .horizontal
        row.alignment = .center
        row.spacing = 10
        row.heightAnchor.constraint(greaterThanOrEqualToConstant: 30).isActive = true
        Self.fill(card, with: row, inset: 14)
        rulesTyped()
        return card
    }

    private func buildFineTune() -> UIView {
        let isPhone = traitCollection.userInterfaceIdiom == .phone
        teller.font = Theme.Ramp.font(.panelDetail)
        teller.textColor = Theme.Color.secondaryLabel
        teller.numberOfLines = 0
        let rows = [
            switchRow(
                shorter, tile: SettingsTile("iphone", .cyan),
                title: isPhone ? Localized.text("One stop shorter on iPhone") : Localized.text("One stop shorter on a phone"),
                detail: Self.detail(Localized.text("A small screen reads the next stop down."))
            ) { $0.smallerScreensShorter = $1 },
            switchRow(
                tells, tile: SettingsTile("text.bubble.fill", .indigo), title: Localized.text("Ask the agent to write less"),
                detail: Self.detail(Localized.text("Words nobody reads are never written, paid for or streamed."))
            ) { $0.tellsAgent = $1 },
            switchRow(
                tidies, tile: SettingsTile("sparkles", .purple), title: Localized.text("Tidy with a model"), detail: teller
            ) { $0.modelTidies = $1 },
            renameRow(),
        ]
        return Self.list(rows)
    }

    private func renameRow() -> UIView {
        let title = UILabel()
        title.text = Localized.text("Rename this stop")
        title.font = Theme.Ramp.font(.rowTitle)
        title.adjustsFontForContentSizeCategory = true
        renameValue.font = Theme.Ramp.font(.rowTitle)
        renameValue.textColor = Theme.Color.secondaryLabel
        renameValue.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        renameValue.textAlignment = .right
        let chevron = UIImageView(image: UIImage(systemName: "chevron.right"))
        chevron.tintColor = Theme.Color.tertiaryLabel
        chevron.preferredSymbolConfiguration = UIImage.SymbolConfiguration(textStyle: .footnote, scale: .small)
        chevron.setContentHuggingPriority(.required, for: .horizontal)
        let row = UIStackView(
            arrangedSubviews: [Self.tile(SettingsTile("character.cursor.ibeam", .gray), traits: traitCollection), title, renameValue, chevron])
        row.axis = .horizontal
        row.alignment = .center
        row.spacing = 12
        let button = UIControl()
        Self.fill(button, with: row, inset: 0)
        row.isUserInteractionEnabled = false
        button.addAction(UIAction { [weak self] _ in self?.renameStop() }, for: .touchUpInside)
        button.accessibilityTraits = .button
        button.isAccessibilityElement = true
        button.accessibilityLabel = title.text
        return button
    }

    private func switchRow(
        _ toggle: UISwitch, tile: SettingsTile, title: String, detail: UILabel,
        change: @escaping (inout CleanRecipe, Bool) -> Void
    ) -> UIView {
        let label = UILabel()
        label.text = title
        label.font = Theme.Ramp.font(.rowTitle)
        label.adjustsFontForContentSizeCategory = true
        label.numberOfLines = 0
        let words = UIStackView(arrangedSubviews: [label, detail])
        words.axis = .vertical
        words.spacing = 2
        toggle.onTintColor = Theme.Color.accent
        toggle.setContentHuggingPriority(.required, for: .horizontal)
        toggle.addAction(
            UIAction { [weak self] action in
                guard let on = (action.sender as? UISwitch)?.isOn else { return }
                Theme.Haptics.selection()
                CleanSetting.update { change(&$0, on) }
                self?.refresh(settled: true, animated: true)
            }, for: .valueChanged)
        toggle.accessibilityLabel = title
        let row = UIStackView(arrangedSubviews: [Self.tile(tile, traits: traitCollection), words, toggle])
        row.axis = .horizontal
        row.alignment = .center
        row.spacing = 12
        return row
    }

    private func buildReceipt() -> UIView {
        let card = receiptCard
        card.backgroundColor = Theme.Color.accent.withAlphaComponent(0.1)
        card.layer.cornerRadius = 18
        card.layer.cornerCurve = .continuous
        let symbol = UIImageView(image: UIImage(systemName: "hourglass"))
        symbol.tintColor = Theme.Color.accent
        symbol.preferredSymbolConfiguration = UIImage.SymbolConfiguration(textStyle: .title2, scale: .medium)
        symbol.setContentHuggingPriority(.required, for: .horizontal)
        receiptWords.font = UIFont.monospacedDigitSystemFont(
            ofSize: Theme.Font.capped(.title2, maximum: 30).pointSize, weight: .bold)
        receiptWords.textColor = Theme.Color.label
        receiptLine.font = Theme.Ramp.font(.panelDetail)
        receiptLine.textColor = Theme.Color.secondaryLabel
        receiptLine.numberOfLines = 0
        let words = UIStackView(arrangedSubviews: [receiptWords, receiptLine])
        words.axis = .vertical
        words.spacing = 2
        let row = UIStackView(arrangedSubviews: [symbol, words])
        row.axis = .horizontal
        row.alignment = .center
        row.spacing = 14
        Self.fill(card, with: row, inset: 18)
        card.isAccessibilityElement = true
        return card
    }

    private func section(_ title: String, body: UIView, footer: String?) -> UIView {
        let label = UILabel()
        label.text = title.uppercased()
        label.font = Theme.Ramp.font(.sectionLabel)
        label.textColor = Theme.Color.secondaryLabel
        label.accessibilityTraits = .header
        let column = UIStackView(arrangedSubviews: [Self.inset(label), body])
        column.axis = .vertical
        column.spacing = 8
        if let footer {
            let note = Self.detail(footer)
            note.textColor = Theme.Color.tertiaryLabel
            column.addArrangedSubview(Self.inset(note))
        }
        return column
    }

    @objc private func dialMoved() {
        shownLevel = dial.level
        CleanSetting.update { $0.level = dial.level }
        refresh(settled: false, animated: true)
    }

    @objc private func dialSettled() {
        shownLevel = dial.level
        CleanSetting.update { $0.level = dial.level }
        refresh(settled: true, animated: true)
    }

    private func flip(_ keep: CleanKeep) {
        Theme.Haptics.selection()
        CleanSetting.update { recipe in
            if recipe.keeps.contains(keep) { recipe.keeps.remove(keep) } else { recipe.keeps.insert(keep) }
        }
        refresh(settled: true, animated: true)
    }

    @objc private func rulesEdited() {
        let line = rules.text ?? ""
        CleanSetting.update { $0.rules = String(line.prefix(CleanRecipe.ruleLimit)) }
        refresh(settled: true, animated: true)
    }

    @objc private func rulesTyped() {
        let count = rules.text?.count ?? 0
        rulesCount.text = "\(count)/\(CleanRecipe.ruleLimit)"
        rulesCount.isHidden = count == 0
        rulesCount.textColor = count > CleanRecipe.ruleLimit - 20 ? Theme.Color.warning : Theme.Color.tertiaryLabel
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
                self?.refresh(settled: true, animated: true)
            })
        present(alert, animated: true)
    }

    private func refresh(settled: Bool, animated: Bool) {
        let recipe = CleanSetting.current
        let source = CleanPreviewSource.text
        let rungs = CleanLadder.rungs(source, recipe: recipe)
        var names: [CleanLevel: String] = [:]
        for level in CleanLevel.allCases { names[level] = recipe.name(of: level) }
        dial.show(
            shownLevel, names: names, shares: Dictionary(uniqueKeysWithValues: rungs.map { ($0.level, $0.kept) }),
            animated: animated && dial.isSettled)
        let changed = stopName.text != recipe.name(of: shownLevel)
        let apply = {
            self.stopSymbol.image = UIImage(systemName: self.shownLevel.symbol)
            self.stopName.text = recipe.name(of: self.shownLevel)
            self.stopCaption.text = self.shownLevel.caption
            self.stopExplanation.text = self.shownLevel.explanation
        }
        if animated && changed {
            for view in [stopHeader, stopExplanation] as [UIView] {
                UIView.transition(
                    with: view, duration: 0.2, options: [.transitionCrossDissolve, .allowUserInteraction], animations: apply)
            }
        } else {
            apply()
        }
        for case let button as UIButton in keeps.subviews where button.isUserInteractionEnabled {
            guard let keep = CleanKeep(rawValue: button.accessibilityIdentifier ?? "") else { continue }
            let on = recipe.keeps.contains(keep)
            var config: UIButton.Configuration = on ? .tinted() : .gray()
            config.cornerStyle = .capsule
            config.title = keep.title
            config.image = UIImage(systemName: on ? "checkmark" : keep.symbol)
            config.baseForegroundColor = on ? Theme.Color.accent : Theme.Color.label
            if on { config.baseBackgroundColor = Theme.Color.accent }
            button.configuration = Self.chip(config, bold: on)
            button.accessibilityTraits = on ? [.button, .selected] : .button
        }
        shorter.setOn(recipe.smallerScreensShorter, animated: animated)
        tells.setOn(recipe.tellsAgent, animated: animated)
        tidies.setOn(recipe.modelTidies, animated: animated)
        teller.text = CleanTellerWords.line(CleanDesk.shared.teller(for: recipe), recipe: recipe)
        renameValue.text = recipe.name(of: shownLevel)
        let saved = CleanReceipt.week()
        receiptCard.isHidden = saved == 0
        receiptWords.text = Localized.text(
            "%@ words", NumberFormatter.localizedString(from: NSNumber(value: saved), number: .decimal))
        receiptLine.text = Localized.text(
            "you didn’t have to read this week, about %ld minutes", CleanReceipt.weekMinutes())
        receiptCard.accessibilityLabel = CleanReceipt.line()
        refreshPreview(settled: false, animated: animated)
        settle?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.refreshPreview(settled: true, animated: true) }
        settle = work
        DispatchQueue.main.asyncAfter(deadline: .now() + (settled ? 0.25 : 0.7), execute: work)
    }

    private func refreshPreview(settled: Bool, animated: Bool) {
        let source = CleanPreviewSource.text
        previewSource.text = (CleanPreviewSource.isSample
            ? Localized.text("A sample reply") : Localized.text("Your last long reply")).uppercased()
        let shown = CleanTranscript.preview(source, level: shownLevel, settled: settled)
        if shown.text != shownText {
            shownText = shown.text
            let text = Self.markdown(shown.text)
            if animated {
                UIView.transition(
                    with: previewText, duration: 0.22, options: [.transitionCrossDissolve, .allowUserInteraction]
                ) {
                    self.previewText.attributedText = text
                }
            } else {
                previewText.attributedText = text
            }
        }
        previewQuestions.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for decision in shown.decisions { previewQuestions.addArrangedSubview(Self.question(decision.question)) }
        previewQuestions.isHidden = shown.decisions.isEmpty
        let before = CleanText.words(source)
        meter.show(before: shown.bar?.wordsBefore ?? before, after: shown.bar?.wordsAfter ?? before, animated: animated)
        var credit = previewCredit.configuration
        if let bar = shown.bar, bar.writing {
            credit?.title = Localized.text("tidying…")
            previewCredit.isHidden = false
            pulse(previewCredit, on: true)
        } else if let writer = shown.bar?.writer {
            credit?.title = writer
            previewCredit.isHidden = false
            pulse(previewCredit, on: false)
        } else {
            previewCredit.isHidden = true
            pulse(previewCredit, on: false)
        }
        previewCredit.configuration = credit
    }

    private func pulse(_ view: UIView, on: Bool) {
        guard on else {
            view.layer.removeAnimation(forKey: "pulse")
            return
        }
        guard view.layer.animation(forKey: "pulse") == nil, !UIAccessibility.isReduceMotionEnabled else { return }
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.preferredFrameRateRange = MidgarFrameRate.ambient.range()
        fade.fromValue = 1
        fade.toValue = 0.45
        fade.duration = 0.8
        fade.autoreverses = true
        fade.repeatCount = .infinity
        view.layer.add(fade, forKey: "pulse")
    }

    private static func question(_ text: String) -> UIView {
        let box = UIView()
        box.backgroundColor = Theme.Color.accent.withAlphaComponent(0.12)
        box.layer.cornerRadius = 12
        box.layer.cornerCurve = .continuous
        let arrow = UIImageView(image: UIImage(systemName: "arrow.turn.down.right"))
        arrow.tintColor = Theme.Color.accent
        arrow.preferredSymbolConfiguration = UIImage.SymbolConfiguration(textStyle: .footnote, scale: .small)
        arrow.setContentHuggingPriority(.required, for: .horizontal)
        let label = UILabel()
        label.text = text
        label.font = Theme.Ramp.font(.panelDetail)
        label.textColor = Theme.Color.label
        label.numberOfLines = 0
        let row = UIStackView(arrangedSubviews: [arrow, label])
        row.axis = .horizontal
        row.alignment = .firstBaseline
        row.spacing = 8
        fill(box, with: row, inset: 10)
        return box
    }

    private static func detail(_ text: String) -> UILabel {
        let label = UILabel()
        label.text = text
        label.font = Theme.Ramp.font(.panelDetail)
        label.adjustsFontForContentSizeCategory = true
        label.textColor = Theme.Color.secondaryLabel
        label.numberOfLines = 0
        return label
    }

    private static func tile(_ tile: SettingsTile, traits: UITraitCollection) -> UIView {
        let image = UIImageView(image: tile.image(for: traits))
        image.setContentHuggingPriority(.required, for: .horizontal)
        image.setContentCompressionResistancePriority(.required, for: .horizontal)
        return image
    }

    private static func card() -> UIView {
        let card = UIView()
        card.backgroundColor = Theme.Color.groupedSurface
        card.layer.cornerRadius = 22
        card.layer.cornerCurve = .continuous
        return card
    }

    /// Rows on one inset card, a hairline between each from the text edge to the card's.
    private static func list(_ rows: [UIView]) -> UIView {
        let card = card()
        let column = UIStackView()
        column.axis = .vertical
        for (index, row) in rows.enumerated() {
            let holder = UIView()
            fill(holder, with: row, insets: UIEdgeInsets(top: 12, left: 16, bottom: 12, right: 16))
            holder.heightAnchor.constraint(greaterThanOrEqualToConstant: 52).isActive = true
            column.addArrangedSubview(holder)
            guard index < rows.count - 1 else { continue }
            let rule = UIView()
            rule.backgroundColor = Theme.Color.separator
            let line = UIView()
            rule.translatesAutoresizingMaskIntoConstraints = false
            line.addSubview(rule)
            NSLayoutConstraint.activate([
                rule.topAnchor.constraint(equalTo: line.topAnchor),
                rule.bottomAnchor.constraint(equalTo: line.bottomAnchor),
                rule.leadingAnchor.constraint(equalTo: line.leadingAnchor, constant: 60),
                rule.trailingAnchor.constraint(equalTo: line.trailingAnchor),
                line.heightAnchor.constraint(equalToConstant: 1 / max(UIScreen.main.scale, 1)),
            ])
            column.addArrangedSubview(line)
        }
        fill(card, with: column, inset: 0)
        return card
    }

    private static func inset(_ view: UIView) -> UIView {
        let holder = UIView()
        fill(holder, with: view, insets: UIEdgeInsets(top: 0, left: 16, bottom: 0, right: 16))
        return holder
    }

    private static func fill(_ host: UIView, with child: UIView, inset: CGFloat) {
        fill(host, with: child, insets: UIEdgeInsets(top: inset, left: inset, bottom: inset, right: inset))
    }

    private static func fill(_ host: UIView, with child: UIView, insets: UIEdgeInsets) {
        child.translatesAutoresizingMaskIntoConstraints = false
        host.addSubview(child)
        NSLayoutConstraint.activate([
            child.topAnchor.constraint(equalTo: host.topAnchor, constant: insets.top),
            child.bottomAnchor.constraint(equalTo: host.bottomAnchor, constant: -insets.bottom),
            child.leadingAnchor.constraint(equalTo: host.leadingAnchor, constant: insets.left),
            child.trailingAnchor.constraint(equalTo: host.trailingAnchor, constant: -insets.right),
        ])
    }

    /// The preview in the transcript's face: one paragraph per line with air between them instead
    /// of blank lines, list items hung on a bullet, headings set bold, and inline emphasis and code.
    private static func markdown(_ text: String) -> NSAttributedString {
        let font = Theme.Ramp.font(.answer)
        let out = NSMutableAttributedString()
        let lines = text.components(separatedBy: "\n").filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        for (index, raw) in lines.enumerated() {
            let (body, marker, heading) = block(raw)
            let line = NSMutableAttributedString()
            if let marker {
                line.append(NSAttributedString(string: marker + "\t", attributes: [.font: font, .foregroundColor: Theme.Color.accent]))
            }
            line.append(inline(body, font: heading ? UIFont.systemFont(ofSize: font.pointSize, weight: .bold) : font))
            if index < lines.count - 1 { line.append(NSAttributedString(string: "\n")) }
            let next = index + 1 < lines.count ? block(lines[index + 1]) : nil
            let paragraph = NSMutableParagraphStyle()
            paragraph.lineSpacing = Theme.Ramp.lineSpacing(.answer)
            paragraph.paragraphSpacing = marker != nil && next?.1 != nil ? font.pointSize * 0.3 : font.pointSize * 0.7
            if marker != nil {
                let indent = font.pointSize * 1.25
                paragraph.headIndent = indent
                paragraph.tabStops = [NSTextTab(textAlignment: .natural, location: indent)]
                paragraph.defaultTabInterval = indent
            }
            line.addAttribute(.paragraphStyle, value: paragraph, range: NSRange(location: 0, length: line.length))
            out.append(line)
        }
        return out
    }

    /// A line's text without its block marker, the bullet or number it hangs on, and whether it
    /// is a heading.
    private static func block(_ line: String) -> (String, String?, Bool) {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        for bullet in ["- ", "* ", "• "] where trimmed.hasPrefix(bullet) {
            return (String(trimmed.dropFirst(bullet.count)), "•", false)
        }
        if let dot = trimmed.firstIndex(of: "."), trimmed[..<dot].allSatisfy(\.isNumber), !trimmed[..<dot].isEmpty,
            trimmed[trimmed.index(after: dot)...].hasPrefix(" ")
        {
            return (String(trimmed[trimmed.index(dot, offsetBy: 2)...]), String(trimmed[...dot]), false)
        }
        if trimmed.hasPrefix("#") {
            return (trimmed.drop { $0 == "#" }.trimmingCharacters(in: .whitespaces), nil, true)
        }
        return (trimmed, nil, false)
    }

    private static func inline(_ text: String, font: UIFont) -> NSAttributedString {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        guard var parsed = try? AttributedString(markdown: text, options: options) else {
            return NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: Theme.Color.label])
        }
        parsed.font = font
        parsed.foregroundColor = Theme.Color.label
        let out = NSMutableAttributedString(parsed)
        out.enumerateAttribute(.inlinePresentationIntent, in: NSRange(location: 0, length: out.length)) { value, range, _ in
            guard let raw = value as? UInt else { return }
            let intent = InlinePresentationIntent(rawValue: raw)
            if intent.contains(.code) {
                out.addAttributes(
                    [
                        .font: UIFont.monospacedSystemFont(ofSize: font.pointSize * 0.88, weight: .regular),
                        .foregroundColor: Theme.Color.accent,
                    ], range: range)
            } else if intent.contains(.stronglyEmphasized) {
                out.addAttribute(.font, value: UIFont.systemFont(ofSize: font.pointSize, weight: .semibold), range: range)
            }
        }
        return out
    }
}

/// A label that fades out over its last line when its text runs past the lines it shows, so a
/// cut preview reads as more to come rather than as stopping mid-sentence.
private final class CleanFadingLabel: UILabel {
    override var attributedText: NSAttributedString? {
        didSet { setNeedsLayout() }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width > 0, let text = attributedText, isCut(text) else {
            layer.mask = nil
            return
        }
        let mask = (layer.mask as? CAGradientLayer) ?? CAGradientLayer()
        let fade = min(0.5, 44 / max(bounds.height, 1))
        mask.colors = [UIColor.black.cgColor, UIColor.black.cgColor, UIColor.clear.cgColor]
        mask.locations = [0, NSNumber(value: 1 - fade), 1]
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        mask.frame = bounds
        CATransaction.commit()
        layer.mask = mask
    }

    private func isCut(_ text: NSAttributedString) -> Bool {
        let whole = text.boundingRect(
            with: CGSize(width: bounds.width, height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil
        ).height
        return whole > bounds.height + 2
    }
}
