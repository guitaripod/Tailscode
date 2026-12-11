import AppKit
import ObjectiveC
import TailscodeCore

/// The Clean page of Settings: one dial for how much reading a reply asks, a preview that rewrites
/// the person's own last long reply as it moves with a meter of what is left to read, what is
/// never cut, their own rules, and the switches behind them. Everything it changes is the one
/// recipe in Core (`CleanSetting`).
@MainActor
final class CleanPane: NSObject, NSTextFieldDelegate {
    private static var key: UInt8 = 0

    private let stopSymbol = NSImageView()
    private let stopName = NSTextField(labelWithString: "")
    private let stopCaption = NSTextField(labelWithString: "")
    private let stopExplanation = MacDialogs.detailLabel("", wraps: true)
    private let dial = CleanStopDial()
    private let previewSource = MacDialogs.detailLabel("", wraps: false)
    private let previewCredit = NSTextField(labelWithString: "")
    private let previewText = NSTextField(wrappingLabelWithString: "")
    private let previewQuestions = NSStackView()
    private let meter = CleanMeterView()
    private var keepChips: [CleanChip] = []
    private let rules = NSTextField(string: "")
    private let rulesCount = NSTextField(labelWithString: "")
    private let shorter = NSSwitch()
    private let tells = NSSwitch()
    private let tidies = NSSwitch()
    private let teller = MacDialogs.detailLabel("", wraps: true)
    private let renameValue = NSTextField(labelWithString: "")
    private let receipt = CleanCard(fill: MacTheme.Color.accent.withAlphaComponent(0.1), radius: 14, margins: NSSize(width: 16, height: 14))
    private let receiptWords = NSTextField(labelWithString: "")
    private let receiptLine = MacDialogs.detailLabel("", wraps: true)
    private var shownLevel = CleanSetting.current.level
    private var shownText: String?
    private var settle: DispatchWorkItem?

    /// Fills `column` with the page and ties this pane's life to it.
    static func fill(_ column: NSStackView) {
        let pane = CleanPane()
        objc_setAssociatedObject(column, &key, pane, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        pane.build(into: column)
        pane.refresh(settled: true, animated: false)
    }

    private func build(into column: NSStackView) {
        let wide = { (view: NSView) in
            column.addArrangedSubview(view)
            view.widthAnchor.constraint(equalTo: column.widthAnchor, constant: -48).isActive = true
        }
        column.addArrangedSubview(MacDialogs.sectionHeader(CleanSetting.title))
        wide(MacDialogs.detailLabel(CleanSetting.explanation, wraps: true))
        column.setCustomSpacing(18, after: column.arrangedSubviews.last ?? column)
        wide(buildStop())
        wide(dial)
        wide(stopExplanation)
        column.setCustomSpacing(16, after: stopExplanation)
        wide(buildPreview())
        column.setCustomSpacing(22, after: column.arrangedSubviews.last ?? column)
        column.addArrangedSubview(MacDialogs.sectionHeader(Localized.text("Always keep")))
        wide(buildKeeps())
        wide(Self.note(Localized.text("Questions to you are never cut, at any stop.")))
        column.setCustomSpacing(22, after: column.arrangedSubviews.last ?? column)
        column.addArrangedSubview(MacDialogs.sectionHeader(Localized.text("Your rules")))
        wide(buildRules())
        wide(Self.note(Localized.text("The agent and the model that tidies both read this line.")))
        column.setCustomSpacing(22, after: column.arrangedSubviews.last ?? column)
        column.addArrangedSubview(MacDialogs.sectionHeader(Localized.text("Fine-tune")))
        wide(buildFineTune())
        column.setCustomSpacing(22, after: column.arrangedSubviews.last ?? column)
        wide(buildReceipt())
        dial.onMove = { [weak self] level in self?.choose(level, settled: false) }
        dial.onSettle = { [weak self] level in self?.choose(level, settled: true) }
        NotificationCenter.default.addObserver(
            self, selector: #selector(cleanChanged(_:)), name: CleanSetting.didChange, object: nil)
    }

    /// A model's version of the preview landed.
    @objc private func cleanChanged(_ note: Notification) {
        guard CleanChange.key(note) == "preview" else { return }
        refreshPreview(settled: false, animated: true)
    }

    private func buildStop() -> NSView {
        stopSymbol.symbolConfiguration = .init(pointSize: 22, weight: .semibold)
        stopSymbol.contentTintColor = MacTheme.Color.accent
        stopSymbol.setContentHuggingPriority(.required, for: .horizontal)
        stopName.font = .systemFont(ofSize: 26, weight: .bold)
        stopName.lineBreakMode = .byTruncatingTail
        stopCaption.font = .systemFont(ofSize: 15, weight: .semibold)
        stopCaption.textColor = MacTheme.Color.mark
        let name = NSStackView(views: [stopSymbol, stopName])
        name.orientation = .horizontal
        name.alignment = .centerY
        name.spacing = 8
        let column = NSStackView(views: [name, stopCaption])
        column.orientation = .vertical
        column.alignment = .leading
        column.spacing = 2
        return column
    }

    private func buildPreview() -> NSView {
        let box = Self.card(fill: MacTheme.Color.canvasRaised, radius: 16, margins: NSSize(width: 18, height: 16))
        previewSource.font = MacTheme.Ramp.font(.sectionLabel)
        previewSource.textColor = MacTheme.Color.tertiaryLabel
        previewCredit.font = .systemFont(ofSize: 11, weight: .semibold)
        previewCredit.textColor = MacTheme.Color.mark
        let head = NSStackView(views: [previewSource, RowKit.spacer(), previewCredit])
        head.orientation = .horizontal
        previewText.maximumNumberOfLines = 14
        previewText.lineBreakMode = .byTruncatingTail
        previewText.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        previewQuestions.orientation = .vertical
        previewQuestions.alignment = .leading
        previewQuestions.spacing = 6
        let rule = RowKit.hairline()
        let inner = NSStackView(views: [head, previewText, previewQuestions, rule, meter])
        inner.orientation = .vertical
        inner.alignment = .leading
        inner.spacing = 12
        inner.setCustomSpacing(14, after: previewQuestions)
        for view in [head, previewText, previewQuestions, rule, meter] as [NSView] {
            view.widthAnchor.constraint(equalTo: inner.widthAnchor).isActive = true
        }
        box.hold(inner)
        return box
    }

    private func buildKeeps() -> NSView {
        let row = CleanChipFlow()
        for keep in CleanKeep.allCases {
            let chip = CleanChip(title: keep.title, symbol: keep.symbol) { [weak self] in self?.flip(keep) }
            keepChips.append(chip)
            row.addSubview(chip)
        }
        let questions = CleanChip(title: Localized.text("Questions"), symbol: "lock.fill", action: nil)
        questions.setAccessibilityLabel(Localized.text("Questions are always kept"))
        questions.toolTip = Localized.text("Questions are always kept")
        questions.show(on: false, locked: true)
        row.addSubview(questions)
        return row
    }

    private func buildRules() -> NSView {
        let box = Self.card(fill: MacTheme.Color.canvasRaised, radius: 12, margins: NSSize(width: 12, height: 10))
        let quote = NSImageView(image: NSImage(systemSymbolName: "text.quote", accessibilityDescription: nil) ?? NSImage())
        quote.contentTintColor = MacTheme.Color.accent
        quote.setContentHuggingPriority(.required, for: .horizontal)
        rules.placeholderString = Localized.text("Lead with the verdict. Never recap.")
        rules.stringValue = CleanSetting.current.rules
        rules.isBordered = false
        rules.drawsBackground = false
        rules.focusRingType = .none
        rules.font = .systemFont(ofSize: 14)
        rules.delegate = self
        rulesCount.font = .monospacedDigitSystemFont(ofSize: 11, weight: .regular)
        rulesCount.textColor = MacTheme.Color.tertiaryLabel
        rulesCount.setContentHuggingPriority(.required, for: .horizontal)
        let row = NSStackView(views: [quote, rules, rulesCount])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 8
        box.hold(row)
        countRules()
        return box
    }

    private func buildFineTune() -> NSView {
        let box = Self.card(fill: MacTheme.Color.canvasRaised, radius: 14, margins: NSSize(width: 14, height: 6))
        let rows: [NSView] = [
            switchRow(
                tells, symbol: "text.bubble.fill", hue: MacTheme.Color.info, title: Localized.text("Ask the agent to write less"),
                detail: MacDialogs.detailLabel(Localized.text("Words nobody reads are never written, paid for or streamed."), wraps: true)),
            switchRow(
                tidies, symbol: "sparkles", hue: MacTheme.Color.mark, title: Localized.text("Tidy with a model"), detail: teller),
            switchRow(
                shorter, symbol: "iphone", hue: NSColor.systemTeal, title: Localized.text("One stop shorter on a phone"),
                detail: MacDialogs.detailLabel(Localized.text("A small screen reads the next stop down."), wraps: true)),
            renameRow(),
        ]
        let column = NSStackView()
        column.orientation = .vertical
        column.alignment = .leading
        column.spacing = 0
        for (index, row) in rows.enumerated() {
            column.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: column.widthAnchor).isActive = true
            guard index < rows.count - 1 else { continue }
            let rule = RowKit.inset(RowKit.hairline(), leading: 38)
            column.addArrangedSubview(rule)
            rule.widthAnchor.constraint(equalTo: column.widthAnchor).isActive = true
        }
        box.hold(column)
        return box
    }

    private func switchRow(_ toggle: NSSwitch, symbol: String, hue: NSColor, title: String, detail: NSTextField) -> NSView {
        let label = NSTextField(labelWithString: title)
        label.font = .systemFont(ofSize: 13, weight: .medium)
        let words = NSStackView(views: [label, detail])
        words.orientation = .vertical
        words.alignment = .leading
        words.spacing = 1
        detail.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        toggle.target = self
        toggle.action = #selector(switchFlipped(_:))
        toggle.controlSize = .small
        toggle.setAccessibilityLabel(title)
        let row = NSStackView(views: [Self.tile(symbol, hue: hue), words, RowKit.spacer(), toggle])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 10
        row.edgeInsets = NSEdgeInsets(top: 9, left: 0, bottom: 9, right: 0)
        return row
    }

    private func renameRow() -> NSView {
        let label = NSTextField(labelWithString: Localized.text("Rename this stop"))
        label.font = .systemFont(ofSize: 13, weight: .medium)
        renameValue.textColor = MacTheme.Color.secondaryLabel
        renameValue.lineBreakMode = .byTruncatingTail
        let button = NSButton(title: Localized.text("Rename…"), target: self, action: #selector(renameStop))
        button.bezelStyle = .rounded
        button.controlSize = .small
        let row = NSStackView(
            views: [Self.tile("character.cursor.ibeam", hue: NSColor.systemGray), label, renameValue, RowKit.spacer(), button])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 10
        row.edgeInsets = NSEdgeInsets(top: 9, left: 0, bottom: 9, right: 0)
        return row
    }

    private func buildReceipt() -> NSView {
        let symbol = NSImageView(image: NSImage(systemSymbolName: "hourglass", accessibilityDescription: nil) ?? NSImage())
        symbol.symbolConfiguration = .init(pointSize: 22, weight: .medium)
        symbol.contentTintColor = MacTheme.Color.accent
        symbol.setContentHuggingPriority(.required, for: .horizontal)
        receiptWords.font = .monospacedDigitSystemFont(ofSize: 20, weight: .bold)
        let words = NSStackView(views: [receiptWords, receiptLine])
        words.orientation = .vertical
        words.alignment = .leading
        words.spacing = 1
        let row = NSStackView(views: [symbol, words])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 12
        receipt.hold(row)
        return receipt
    }

    private func choose(_ level: CleanLevel, settled: Bool) {
        shownLevel = level
        CleanSetting.update { $0.level = level }
        refresh(settled: settled, animated: true)
    }

    private func flip(_ keep: CleanKeep) {
        CleanSetting.update { recipe in
            if recipe.keeps.contains(keep) { recipe.keeps.remove(keep) } else { recipe.keeps.insert(keep) }
        }
        refresh(settled: true, animated: true)
    }

    @objc private func switchFlipped(_ sender: NSSwitch) {
        let on = sender.state == .on
        CleanSetting.update { recipe in
            switch sender {
            case self.tells: recipe.tellsAgent = on
            case self.tidies: recipe.modelTidies = on
            default: recipe.smallerScreensShorter = on
            }
        }
        refresh(settled: true, animated: true)
    }

    func controlTextDidChange(_ note: Notification) {
        if rules.stringValue.count > CleanRecipe.ruleLimit {
            rules.stringValue = String(rules.stringValue.prefix(CleanRecipe.ruleLimit))
        }
        countRules()
    }

    func controlTextDidEndEditing(_ note: Notification) {
        let line = String(rules.stringValue.prefix(CleanRecipe.ruleLimit))
        CleanSetting.update { $0.rules = line }
        refresh(settled: true, animated: true)
    }

    private func countRules() {
        let count = rules.stringValue.count
        rulesCount.stringValue = "\(count)/\(CleanRecipe.ruleLimit)"
        rulesCount.isHidden = count == 0
        rulesCount.textColor = count > CleanRecipe.ruleLimit - 20 ? MacTheme.Color.warning : MacTheme.Color.tertiaryLabel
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
        refresh(settled: true, animated: true)
    }

    private func refresh(settled: Bool, animated: Bool) {
        let recipe = CleanSetting.current
        let rungs = CleanLadder.rungs(CleanPreviewSource.text, recipe: recipe)
        var names: [CleanLevel: String] = [:]
        for level in CleanLevel.allCases { names[level] = recipe.name(of: level) }
        dial.show(
            shownLevel, names: names, shares: Dictionary(uniqueKeysWithValues: rungs.map { ($0.level, $0.kept) }),
            animated: animated)
        stopSymbol.image = NSImage(systemSymbolName: shownLevel.symbol, accessibilityDescription: nil)
        stopName.stringValue = recipe.name(of: shownLevel)
        stopCaption.stringValue = shownLevel.caption
        stopExplanation.stringValue = shownLevel.explanation
        for (index, chip) in keepChips.enumerated() {
            chip.show(on: recipe.keeps.contains(CleanKeep.allCases[index]), locked: false)
        }
        tells.state = recipe.tellsAgent ? .on : .off
        tidies.state = recipe.modelTidies ? .on : .off
        shorter.state = recipe.smallerScreensShorter ? .on : .off
        teller.stringValue = CleanTellerWords.line(CleanDesk.shared.teller(for: recipe), recipe: recipe)
        renameValue.stringValue = recipe.name(of: shownLevel)
        let saved = CleanReceipt.week()
        receipt.isHidden = saved == 0
        receiptWords.stringValue = Localized.text(
            "%@ words", NumberFormatter.localizedString(from: NSNumber(value: saved), number: .decimal))
        receiptLine.stringValue = Localized.text(
            "you didn’t have to read this week, about %ld minutes", CleanReceipt.weekMinutes())
        refreshPreview(settled: false, animated: animated)
        settle?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.refreshPreview(settled: true, animated: true) }
        settle = work
        DispatchQueue.main.asyncAfter(deadline: .now() + (settled ? 0.25 : 0.7), execute: work)
    }

    private func refreshPreview(settled: Bool, animated: Bool) {
        let source = CleanPreviewSource.text
        previewSource.stringValue =
            (CleanPreviewSource.isSample ? Localized.text("A sample reply") : Localized.text("Your last long reply"))
            .uppercased()
        let shown = CleanTranscript.preview(source, level: shownLevel, settled: settled)
        if shown.text != shownText {
            shownText = shown.text
            previewText.attributedStringValue = MacMarkdown.render(shown.text)
            if animated, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
                previewText.alphaValue = 0.35
                NSAnimationContext.runAnimationGroup { context in
                    context.duration = 0.22
                    previewText.animator().alphaValue = 1
                }
            }
        }
        previewQuestions.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for decision in shown.decisions {
            let question = Self.question(decision.question)
            previewQuestions.addArrangedSubview(question)
            question.widthAnchor.constraint(equalTo: previewQuestions.widthAnchor).isActive = true
        }
        previewQuestions.isHidden = shown.decisions.isEmpty
        let before = CleanText.words(source)
        meter.show(before: shown.bar?.wordsBefore ?? before, after: shown.bar?.wordsAfter ?? before, animated: animated)
        if let bar = shown.bar, bar.writing {
            previewCredit.stringValue = "✦ " + Localized.text("tidying…")
        } else if let writer = shown.bar?.writer {
            previewCredit.stringValue = "✦ " + writer
        } else {
            previewCredit.stringValue = ""
        }
    }

    private static func question(_ text: String) -> NSView {
        let box = card(fill: MacTheme.Color.accent.withAlphaComponent(0.12), radius: 10, margins: NSSize(width: 10, height: 7))
        let arrow = NSImageView(image: NSImage(systemSymbolName: "arrow.turn.down.right", accessibilityDescription: nil) ?? NSImage())
        arrow.contentTintColor = MacTheme.Color.accent
        arrow.setContentHuggingPriority(.required, for: .horizontal)
        let label = NSTextField(wrappingLabelWithString: text)
        label.font = MacTheme.Ramp.font(.rowNote)
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let row = NSStackView(views: [arrow, label])
        row.orientation = .horizontal
        row.alignment = .firstBaseline
        row.spacing = 6
        box.hold(row)
        return box
    }

    private static func note(_ text: String) -> NSTextField {
        let label = MacDialogs.detailLabel(text, wraps: true)
        label.textColor = MacTheme.Color.tertiaryLabel
        return label
    }

    private static func tile(_ symbol: String, hue: NSColor) -> NSView {
        let tile = NSBox()
        tile.boxType = .custom
        tile.borderWidth = 0
        tile.cornerRadius = 6
        tile.fillColor = hue
        tile.contentViewMargins = .zero
        let image = NSImageView(image: NSImage(systemSymbolName: symbol, accessibilityDescription: nil) ?? NSImage())
        image.symbolConfiguration = .init(pointSize: 12, weight: .semibold)
        image.contentTintColor = .white
        tile.contentView = image
        tile.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            tile.widthAnchor.constraint(equalToConstant: 26),
            tile.heightAnchor.constraint(equalToConstant: 26),
        ])
        return tile
    }

    private static func card(fill: NSColor, radius: CGFloat, margins: NSSize) -> CleanCard {
        CleanCard(fill: fill, radius: radius, margins: margins)
    }
}

/// The keep chips set like words in a paragraph: as many to a line as fit, the rest on the next,
/// so a language with longer names wraps instead of clipping the last chips off the pane.
@MainActor
final class CleanChipFlow: NSView {
    private let gap: CGFloat = 8
    private var laidOutHeight: CGFloat = 0

    override var isFlipped: Bool { true }

    override var intrinsicContentSize: NSSize {
        NSSize(width: NSView.noIntrinsicMetric, height: laidOutHeight)
    }

    override func didAddSubview(_ subview: NSView) {
        super.didAddSubview(subview)
        subview.translatesAutoresizingMaskIntoConstraints = true
        needsLayout = true
    }

    override func layout() {
        super.layout()
        var x: CGFloat = 0
        var y: CGFloat = 0
        var line: CGFloat = 0
        for chip in subviews {
            let size = chip.fittingSize
            if x > 0, x + size.width > bounds.width {
                x = 0
                y += line + gap
                line = 0
            }
            chip.frame = NSRect(x: x, y: y, width: size.width, height: size.height)
            x += size.width + gap
            line = max(line, size.height)
        }
        let height = y + line
        guard height != laidOutHeight else { return }
        laidOutHeight = height
        invalidateIntrinsicContentSize()
    }
}

/// A rounded fill that is exactly as tall as what it holds plus its margins: an `NSBox` sizes its
/// content by autoresizing, so a stack of wrapping text inside one never told the page how tall
/// it was and the card collapsed under what came after it.
@MainActor
final class CleanCard: NSView {
    private let fill: NSColor
    private let margins: NSSize

    init(fill: NSColor, radius: CGFloat, margins: NSSize) {
        self.fill = fill
        self.margins = margins
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = radius
        layer?.cornerCurve = .continuous
        translatesAutoresizingMaskIntoConstraints = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = fill.cgColor
        }
    }

    func hold(_ content: NSView) {
        subviews.forEach { $0.removeFromSuperview() }
        content.translatesAutoresizingMaskIntoConstraints = false
        addSubview(content)
        NSLayoutConstraint.activate([
            content.topAnchor.constraint(equalTo: topAnchor, constant: margins.height),
            content.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -margins.height),
            content.leadingAnchor.constraint(equalTo: leadingAnchor, constant: margins.width),
            content.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -margins.width),
        ])
    }
}

/// A capsule a kept kind is switched on and off with: tinted with the accent and ticked when on,
/// a quiet fill with the kind's symbol when off, and a lock when it cannot be turned off.
@MainActor
final class CleanChip: NSButton {
    private let run: (() -> Void)?
    private let symbolName: String
    private let name: String

    init(title: String, symbol: String, action: (() -> Void)?) {
        run = action
        symbolName = symbol
        name = title
        super.init(frame: .zero)
        self.title = title
        setAccessibilityLabel(title)
        isBordered = false
        wantsLayer = true
        layer?.cornerCurve = .continuous
        imagePosition = .imageLeading
        imageHugsTitle = true
        font = .systemFont(ofSize: 12, weight: .medium)
        target = self
        self.action = #selector(pressed)
        setButtonType(.momentaryChange)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var intrinsicContentSize: NSSize {
        let base = super.intrinsicContentSize
        return NSSize(width: base.width + 26, height: 28)
    }

    override func layout() {
        super.layout()
        layer?.cornerRadius = bounds.height / 2
    }

    func show(on: Bool, locked: Bool) {
        let symbol = locked ? "lock.fill" : (on ? "checkmark" : symbolName)
        image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 10, weight: .semibold))
        let tint = locked ? MacTheme.Color.secondaryLabel : (on ? MacTheme.Color.accent : MacTheme.Color.label)
        contentTintColor = tint
        attributedTitle = NSAttributedString(
            string: " " + name, attributes: [.foregroundColor: tint, .font: font ?? .systemFont(ofSize: 12)])
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = (on ? MacTheme.Color.accent.withAlphaComponent(0.16)
                : MacTheme.Color.label.withAlphaComponent(0.07)).cgColor
        }
        setAccessibilityValue(on || locked ? Localized.text("On") : Localized.text("Off"))
        isEnabled = !locked
        invalidateIntrinsicContentSize()
        superview?.needsLayout = true
    }

    @objc private func pressed() { run?() }
}
