import AppKit
import ObjectiveC
import TailscodeCore

/// The Clean page of Settings: one slider for how much reading a reply asks, a preview that
/// rewrites the person's own last long reply as it moves, what is never cut, their own rules, and
/// the switches behind them. Everything it changes is the one recipe in Core (`CleanSetting`).
@MainActor
final class CleanPane: NSObject, NSTextFieldDelegate {
    private static var key: UInt8 = 0

    private let previewSource = MacDialogs.detailLabel("", wraps: false)
    private let previewText = NSTextField(wrappingLabelWithString: "")
    private let previewQuestions = NSTextField(wrappingLabelWithString: "")
    private let previewBar = NSTextField(labelWithString: "")
    private let previewBox = NSBox()
    private let stopName = NSTextField(labelWithString: "")
    private let stopCaption = NSTextField(labelWithString: "")
    private let stopExplanation = MacDialogs.detailLabel("", wraps: true)
    private let slider = NSSlider(value: 1, minValue: 0, maxValue: 4, target: nil, action: nil)
    private let ticks = NSStackView()
    private var keepBoxes: [NSButton] = []
    private let rules = NSTextField(string: "")
    private let shorter = NSButton(checkboxWithTitle: Localized.text("One stop shorter on a phone"), target: nil, action: nil)
    private let tells = NSButton(checkboxWithTitle: Localized.text("Ask the agent to write less"), target: nil, action: nil)
    private let tidies = NSButton(checkboxWithTitle: Localized.text("Tidy with a model"), target: nil, action: nil)
    private let teller = MacDialogs.detailLabel("", wraps: true)
    private let receipt = MacDialogs.detailLabel("", wraps: true)
    private var shownLevel = CleanSetting.current.level
    private var settle: DispatchWorkItem?

    /// Fills `column` with the page and ties this pane's life to it.
    static func fill(_ column: NSStackView) {
        let pane = CleanPane()
        objc_setAssociatedObject(column, &key, pane, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        pane.build(into: column)
        for view in column.arrangedSubviews where view is NSTextField || view is NSBox || view is NSSlider {
            view.widthAnchor.constraint(equalTo: column.widthAnchor, constant: -48).isActive = true
        }
        pane.refresh(settled: true)
    }

    private func build(into column: NSStackView) {
        column.addArrangedSubview(MacDialogs.sectionHeader(CleanSetting.title))
        column.addArrangedSubview(MacDialogs.detailLabel(CleanSetting.explanation, wraps: true))
        column.addArrangedSubview(buildPreview())
        stopName.font = .systemFont(ofSize: 22, weight: .bold)
        stopCaption.font = .systemFont(ofSize: 15, weight: .semibold)
        stopCaption.textColor = MacTheme.Color.mark
        column.addArrangedSubview(stopName)
        column.addArrangedSubview(stopCaption)
        column.addArrangedSubview(stopExplanation)
        slider.numberOfTickMarks = CleanLevel.allCases.count
        slider.allowsTickMarkValuesOnly = true
        slider.target = self
        slider.action = #selector(slid)
        slider.isContinuous = true
        slider.setAccessibilityLabel(CleanSetting.title)
        column.addArrangedSubview(slider)
        ticks.orientation = .horizontal
        ticks.distribution = .equalSpacing
        for level in CleanLevel.allCases {
            let tick = RowKit.linkButton(level.title) { [weak self] in self?.choose(level, settled: true) }
            tick.tag = level.rawValue
            ticks.addArrangedSubview(tick)
        }
        column.addArrangedSubview(ticks)
        ticks.widthAnchor.constraint(equalTo: column.widthAnchor, constant: -48).isActive = true

        column.addArrangedSubview(MacDialogs.sectionHeader(Localized.text("Always keep")))
        let keeps = NSStackView()
        keeps.orientation = .horizontal
        keeps.spacing = MacTheme.Spacing.m
        for (index, keep) in CleanKeep.allCases.enumerated() {
            let box = NSButton(checkboxWithTitle: keep.title, target: self, action: #selector(keepFlipped(_:)))
            box.tag = index
            keepBoxes.append(box)
            keeps.addArrangedSubview(box)
        }
        let questions = NSButton(checkboxWithTitle: Localized.text("Questions"), target: nil, action: nil)
        questions.state = .on
        questions.isEnabled = false
        questions.toolTip = Localized.text("Questions are always kept")
        keeps.addArrangedSubview(questions)
        column.addArrangedSubview(keeps)

        column.addArrangedSubview(MacDialogs.sectionHeader(Localized.text("Your rules")))
        rules.placeholderString = Localized.text("Lead with the verdict. Never recap.")
        rules.stringValue = CleanSetting.current.rules
        rules.delegate = self
        column.addArrangedSubview(rules)
        column.addArrangedSubview(
            MacDialogs.detailLabel(Localized.text("The agent and the model that tidies both read this line."), wraps: true))

        column.addArrangedSubview(MacDialogs.sectionHeader(Localized.text("Fine-tune")))
        for box in [tells, tidies, shorter] {
            box.target = self
            box.action = #selector(switchFlipped(_:))
            column.addArrangedSubview(box)
        }
        tells.toolTip = Localized.text("Words nobody reads are never written, paid for or streamed.")
        shorter.toolTip = Localized.text("A small screen reads the next stop down.")
        column.addArrangedSubview(teller)
        let rename = NSButton(title: Localized.text("Rename this stop"), target: self, action: #selector(renameStop))
        rename.bezelStyle = .rounded
        column.addArrangedSubview(rename)
        column.addArrangedSubview(receipt)

        NotificationCenter.default.addObserver(
            self, selector: #selector(cleanChanged(_:)), name: CleanSetting.didChange, object: nil)
    }

    /// A model's version of the preview landed.
    @objc private func cleanChanged(_ note: Notification) {
        guard CleanChange.key(note) == "preview" else { return }
        refreshPreview(settled: false)
    }

    private func buildPreview() -> NSView {
        previewBox.boxType = .custom
        previewBox.cornerRadius = 14
        previewBox.borderWidth = 0
        previewBox.fillColor = MacTheme.Color.canvasRaised
        previewBox.contentViewMargins = NSSize(width: 16, height: 14)
        previewSource.font = MacTheme.Ramp.font(.sectionLabel)
        previewText.maximumNumberOfLines = 16
        previewText.lineBreakMode = .byTruncatingTail
        previewText.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        previewQuestions.font = MacTheme.Ramp.font(.rowNote)
        previewQuestions.textColor = MacTheme.Color.accent
        previewBar.font = MacTheme.Ramp.font(.rowMeta)
        previewBar.lineBreakMode = .byTruncatingTail
        let inner = NSStackView(views: [previewSource, previewText, previewQuestions, previewBar])
        inner.orientation = .vertical
        inner.alignment = .leading
        inner.spacing = MacTheme.Spacing.s
        for label in [previewText, previewQuestions] {
            label.widthAnchor.constraint(equalTo: inner.widthAnchor).isActive = true
        }
        previewBox.contentView = inner
        return previewBox
    }

    @objc private func slid() {
        let level = CleanLevel(rawValue: Int(slider.doubleValue.rounded())) ?? .edited
        let ended = NSApp.currentEvent?.type == .leftMouseUp
        guard level != shownLevel || ended else { return }
        if level != shownLevel { NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now) }
        choose(level, settled: ended)
    }

    private func choose(_ level: CleanLevel, settled: Bool) {
        shownLevel = level
        slider.doubleValue = Double(level.rawValue)
        CleanSetting.update { $0.level = level }
        refresh(settled: settled)
    }

    @objc private func keepFlipped(_ sender: NSButton) {
        let keep = CleanKeep.allCases[sender.tag]
        CleanSetting.update { recipe in
            if sender.state == .on { recipe.keeps.insert(keep) } else { recipe.keeps.remove(keep) }
        }
        refresh(settled: true)
    }

    @objc private func switchFlipped(_ sender: NSButton) {
        let on = sender.state == .on
        CleanSetting.update { recipe in
            switch sender {
            case self.tells: recipe.tellsAgent = on
            case self.tidies: recipe.modelTidies = on
            default: recipe.smallerScreensShorter = on
            }
        }
        refresh(settled: true)
    }

    func controlTextDidChange(_ note: Notification) {
        if rules.stringValue.count > CleanRecipe.ruleLimit {
            rules.stringValue = String(rules.stringValue.prefix(CleanRecipe.ruleLimit))
        }
    }

    func controlTextDidEndEditing(_ note: Notification) {
        let line = String(rules.stringValue.prefix(CleanRecipe.ruleLimit))
        CleanSetting.update { $0.rules = line }
        refresh(settled: true)
    }

    @objc private func renameStop() {
        let level = shownLevel
        let alert = NSAlert()
        alert.messageText = Localized.text("Rename this stop")
        alert.informativeText = level.title
        let field = NSTextField(string: CleanSetting.current.names[level.id] ?? "")
        field.placeholderString = level.title
        field.frame = NSRect(x: 0, y: 0, width: 240, height: 24)
        alert.accessoryView = field
        alert.addButton(withTitle: Localized.text("Save"))
        alert.addButton(withTitle: Localized.text("Cancel"))
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let name = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        CleanSetting.update { $0.names[level.id] = name.isEmpty ? nil : String(name.prefix(24)) }
        refresh(settled: true)
    }

    private func refresh(settled: Bool) {
        let recipe = CleanSetting.current
        slider.doubleValue = Double(shownLevel.rawValue)
        stopName.stringValue = recipe.name(of: shownLevel)
        stopCaption.stringValue = shownLevel.caption
        stopExplanation.stringValue = shownLevel.explanation
        for case let tick as NSButton in ticks.arrangedSubviews {
            guard let level = CleanLevel(rawValue: tick.tag) else { continue }
            tick.title = recipe.name(of: level)
            tick.contentTintColor = level == shownLevel ? MacTheme.Color.accent : MacTheme.Color.tertiaryLabel
        }
        for (index, box) in keepBoxes.enumerated() {
            box.state = recipe.keeps.contains(CleanKeep.allCases[index]) ? .on : .off
        }
        tells.state = recipe.tellsAgent ? .on : .off
        tidies.state = recipe.modelTidies ? .on : .off
        shorter.state = recipe.smallerScreensShorter ? .on : .off
        teller.stringValue = CleanTellerWords.line(CleanDesk.shared.teller(for: recipe), recipe: recipe)
        receipt.stringValue = CleanReceipt.line() ?? ""
        receipt.isHidden = receipt.stringValue.isEmpty
        refreshPreview(settled: false)
        settle?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.refreshPreview(settled: true) }
        settle = work
        DispatchQueue.main.asyncAfter(deadline: .now() + (settled ? 0.25 : 0.7), execute: work)
    }

    private func refreshPreview(settled: Bool) {
        let source = CleanPreviewSource.text
        previewSource.stringValue =
            (CleanPreviewSource.isSample ? Localized.text("A sample reply") : Localized.text("Your last long reply"))
            .uppercased()
        let shown = CleanTranscript.preview(source, level: shownLevel, settled: settled)
        previewText.attributedStringValue = MacMarkdown.render(shown.text)
        let questions = shown.decisions.map { "\u{2192} " + $0.question }
        previewQuestions.stringValue = questions.joined(separator: "\n")
        previewQuestions.isHidden = questions.isEmpty
        if let bar = shown.bar {
            previewBar.stringValue = bar.writing ? "\(bar.line) · " + Localized.text("tidying…") : bar.line
            previewBar.textColor = bar.writer == nil ? MacTheme.Color.tertiaryLabel : MacTheme.Color.mark
        } else {
            previewBar.stringValue = Localized.text("%ld words, as written", CleanText.words(source))
            previewBar.textColor = MacTheme.Color.tertiaryLabel
        }
    }
}
