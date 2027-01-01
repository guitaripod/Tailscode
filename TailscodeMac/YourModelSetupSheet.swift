import AppKit
import CodingAgentKitApple
import MidgarCore
import TailscodeCore

/// The setup Ironwit's offer opens, as a sheet: Find, Try, Use. Every page is `YourModelSetup`'s
/// state drawn again, so the sheet holds no decisions of its own; the buttons along the bottom
/// keep the way forward where a Mac puts it, the default one on Return.
@MainActor
final class YourModelSetupSheet: NSWindowController, NSTextFieldDelegate {
    private static var active: YourModelSetupSheet?
    private static let contentWidth: CGFloat = 520

    private let setup = YourModelSetup()
    private let column = NSStackView()
    private let buttons = NSStackView()
    private let addressField = NSTextField()
    private let modelField = NSTextField()
    private var profiles: [ConnectionProfile] = []
    private var drawn: YourModelSetup.State?
    private var listed: [YourModelCandidate] = []
    private var useActions: [(inout YourModelSetup.Uses, Bool) -> Void] = []
    private var onlyHosts: [String]?

    /// Opens the setup on `host`, or brings the one already up forward.
    static func present(on host: NSWindow?) {
        present(on: host, lookingOnlyAt: nil)
    }

    /// The setup looking on the given hosts alone (`setupat` in a debug drive), so a page the
    /// person's own machines never lead to, Get one among them, can be walked where they run.
    static func present(on host: NSWindow?, lookingOnlyAt hosts: [String]?) {
        if let active, let window = active.window {
            window.sheetParent?.makeKeyAndOrderFront(nil)
            window.makeKeyAndOrderFront(nil)
            return
        }
        guard let host = host ?? NSApp.keyWindow ?? NSApp.mainWindow else { return }
        let sheet = YourModelSetupSheet()
        sheet.onlyHosts = hosts
        active = sheet
        guard let window = sheet.window else { return }
        host.beginSheet(window) { _ in
            sheet.setup.cancelFetch()
            active = nil
        }
        MidgarSignals.noteScreen("model_setup", feature: true)
        sheet.look()
    }

    private init() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: Self.contentWidth, height: 320),
            styleMask: [.titled], backing: .buffered, defer: false)
        window.title = YourModelSetupWords.windowTitle
        window.isReleasedWhenClosed = false
        super.init(window: window)
        window.contentView = makeContent()
        addressField.delegate = self
        modelField.delegate = self
        setup.onChange = { [weak self] state in
            DispatchQueue.main.async { [weak self] in self?.draw(state) }
        }
        draw(setup.state)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    private func makeContent() -> NSView {
        column.orientation = .vertical
        column.alignment = .leading
        column.spacing = MacTheme.Spacing.m
        column.edgeInsets = NSEdgeInsets(top: 20, left: 20, bottom: 12, right: 20)
        column.translatesAutoresizingMaskIntoConstraints = false
        buttons.orientation = .horizontal
        buttons.spacing = MacTheme.Spacing.s
        buttons.edgeInsets = NSEdgeInsets(top: 0, left: 20, bottom: 16, right: 20)
        buttons.translatesAutoresizingMaskIntoConstraints = false
        let content = NSView()
        content.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(column)
        content.addSubview(buttons)
        NSLayoutConstraint.activate([
            column.topAnchor.constraint(equalTo: content.topAnchor),
            column.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            column.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            buttons.topAnchor.constraint(equalTo: column.bottomAnchor),
            buttons.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            buttons.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            buttons.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            content.widthAnchor.constraint(equalToConstant: Self.contentWidth),
        ])
        addressField.placeholderString = YourModelSetupWords.addressPlaceholder
        addressField.setAccessibilityLabel(YourModelSetupWords.addressLabel)
        addressField.target = self
        addressField.action = #selector(checkTapped)
        modelField.placeholderString = YourModelSetupWords.modelPlaceholder
        modelField.setAccessibilityLabel(YourModelSetupWords.modelLabel)
        for field in [addressField, modelField] { field.font = MacTheme.Ramp.font(.cardBody) }
        return content
    }

    private func look() {
        profiles = ServerDirectory.shared.servers
        if let onlyHosts {
            setup.look(onlyHosts.map { YourModelSurvey.Place(host: $0, machine: YourModelSurvey.machineName($0)) })
            return
        }
        setup.look(StudioPlatform.modelPlaces())
    }

    private func end() {
        guard let window else { return }
        window.sheetParent?.endSheet(window)
    }

    private func draw(_ state: YourModelSetup.State) {
        if let drawn, drawn.page == .manual, state.page == .manual, drawn.check == state.check {
            self.drawn = state
            return
        }
        drawn = state
        for view in column.arrangedSubviews + buttons.arrangedSubviews { view.removeFromSuperview() }
        useActions = []
        column.addArrangedSubview(stages(state.page))
        switch state.page {
        case .looking: drawLooking(state)
        case .pick: drawPick(state)
        case .getOne: drawGetOne(state)
        case .manual: drawManual(state)
        case .trying: drawTrying(state)
        case .done:
            MidgarSignals.noteScreen("model_setup_done")
            end()
            return
        }
        fitWindow()
    }

    /// The sheet grows and shrinks with its page, its top edge staying under the title bar.
    private func fitWindow() {
        guard let window, let content = window.contentView else { return }
        content.layoutSubtreeIfNeeded()
        let size = NSSize(width: Self.contentWidth, height: content.fittingSize.height)
        guard window.contentRect(forFrameRect: window.frame).size != size else { return }
        var frame = window.frameRect(forContentRect: NSRect(origin: .zero, size: size))
        frame.origin.x = window.frame.minX
        frame.origin.y = window.frame.maxY - frame.height
        window.setFrame(frame, display: true, animate: window.isVisible)
    }

    private func stages(_ page: YourModelSetup.Page) -> NSView {
        let current = YourModelSetupWords.stage(page)
        let line = NSMutableAttributedString()
        for (index, name) in YourModelSetupWords.stageNames.enumerated() {
            if index > 0 {
                line.append(NSAttributedString(string: "  ›  ", attributes: MacTheme.Ramp.attributes(.panelFootnote, color: MacTheme.Color.tertiaryLabel)))
            }
            let color = index == current ? MacTheme.Color.label : MacTheme.Color.tertiaryLabel
            let role: TypeRole = index == current ? .panelLabel : .panelFootnote
            line.append(NSAttributedString(string: "\(index + 1)  \(name)", attributes: MacTheme.Ramp.attributes(role, color: color)))
        }
        let label = NSTextField(labelWithAttributedString: line)
        label.setAccessibilityLabel(YourModelSetupWords.stageNames[current])
        return label
    }

    private func heading(_ title: String, _ body: String?) {
        let label = NSTextField(wrappingLabelWithString: title)
        label.font = MacTheme.Ramp.font(.headline)
        add(label)
        column.setCustomSpacing(MacTheme.Spacing.xs, after: label)
        if let body, !body.isEmpty { note(body) }
    }

    @discardableResult
    private func note(_ text: String, color: NSColor = MacTheme.Color.secondaryLabel) -> NSTextField {
        let label = NSTextField(wrappingLabelWithString: text)
        label.font = MacTheme.Ramp.font(.panelDetail)
        label.textColor = color
        add(label)
        return label
    }

    /// A view that spans the column, inset by its margins.
    private func add(_ view: NSView) {
        column.addArrangedSubview(view)
        view.widthAnchor.constraint(equalTo: column.widthAnchor, constant: -40).isActive = true
    }

    private func button(_ title: String, primary: Bool = false, _ action: Selector, tag: Int = 0) -> NSButton {
        let button = NSButton(title: title, target: self, action: action)
        button.bezelStyle = .rounded
        button.tag = tag
        if primary { button.keyEquivalent = "\r" }
        return button
    }

    private func footer(_ views: [NSView]) {
        buttons.addArrangedSubview(RowKit.spacer())
        for view in views { buttons.addArrangedSubview(view) }
    }

    private var cancelButton: NSButton {
        let cancel = button(YourModelSetupWords.cancel, #selector(cancelTapped))
        cancel.keyEquivalent = "\u{1b}"
        return cancel
    }

    /// A road out of the page: its title and what it does, with the button that takes it.
    private func road(_ title: String, _ body: String, _ action: NSButton) {
        let name = NSTextField(wrappingLabelWithString: title)
        name.font = MacTheme.Ramp.font(.panelLabel)
        let words = NSTextField(wrappingLabelWithString: body)
        words.font = MacTheme.Ramp.font(.panelFootnote)
        words.textColor = MacTheme.Color.secondaryLabel
        let text = NSStackView(views: [name, words])
        text.orientation = .vertical
        text.alignment = .leading
        text.spacing = 2
        text.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        action.setContentHuggingPriority(.required, for: .horizontal)
        let row = NSStackView(views: [text, action])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = MacTheme.Spacing.m
        add(row)
    }

    private func candidateTitle(_ candidate: YourModelCandidate) -> String {
        candidate.label + "  ·  " + YourModelWords.place(candidate)
    }

    private func drawLooking(_ state: YourModelSetup.State) {
        heading(YourModelSetupWords.lookingTitle, YourModelSetupWords.lookingBody(state.machines))
        let spinner = NSProgressIndicator()
        spinner.style = .spinning
        spinner.controlSize = .regular
        spinner.startAnimation(nil)
        column.addArrangedSubview(spinner)
        footer([cancelButton])
    }

    private func drawPick(_ state: YourModelSetup.State) {
        guard let chosen = state.chosen else { return }
        heading(
            YourModelSetupWords.pickTitle(tookDefault: state.tookDefault),
            state.tookDefault ? YourModelSetupWords.pickBody(chosen) : nil)
        let name = NSTextField(wrappingLabelWithString: chosen.label)
        name.font = MacTheme.Ramp.font(.cardTitle)
        add(name)
        column.setCustomSpacing(2, after: name)
        note(YourModelWords.detail(chosen) + "\n" + YourModelWords.place(chosen))
        if let caution = YourModelWords.caution(chosen) { note(caution) }
        if YourModelSetup.tooSmall(chosen) { note(YourModelSetupWords.tooSmall, color: MacTheme.Color.warning) }
        if state.fetchesInto != nil { fetchRow(state) }
        note(YourModelSetupWords.privacy(chosen))
        listed = state.ranked
        var others: [NSView] = []
        if state.ranked.count > 1 {
            others.append(
                inline(state.showsAll ? YourModelSetupWords.back : YourModelSetupWords.chooseAnother, #selector(listTapped)))
        }
        others.append(inline(YourModelSetupWords.typeAddress, #selector(manualTapped)))
        let row = NSStackView(views: others)
        row.orientation = .horizontal
        row.spacing = MacTheme.Spacing.s
        column.addArrangedSubview(row)
        if state.showsAll { radios(state.ranked, chosen: chosen.model, address: chosen.address) }
        footer([cancelButton, button(YourModelSetupWords.use(chosen), primary: true, #selector(useTapped))])
    }

    /// A way aside that stays on the page, so the bottom of the sheet holds only Cancel and the
    /// way forward in every language.
    private func inline(_ title: String, _ action: Selector) -> NSButton {
        let button = NSButton(title: title, target: self, action: action)
        button.bezelStyle = .accessoryBarAction
        button.controlSize = .small
        return button
    }

    /// One choice of many, the Mac's way: a radio button a model, its place under its name.
    private func radios(_ candidates: [YourModelCandidate], chosen model: String, address: String?) {
        let box = NSStackView()
        box.orientation = .vertical
        box.alignment = .leading
        box.spacing = MacTheme.Spacing.xs
        for (index, candidate) in candidates.prefix(12).enumerated() {
            let radio = NSButton(radioButtonWithTitle: candidateTitle(candidate), target: self, action: #selector(radioTapped))
            radio.tag = index
            radio.state = candidate.model == model && (address == nil || candidate.address == address) ? .on : .off
            radio.toolTip = YourModelWords.detail(candidate)
            box.addArrangedSubview(radio)
        }
        add(box)
    }

    private func fetchRow(_ state: YourModelSetup.State) {
        let action: NSButton
        var body = YourModelSetupWords.fetchBody
        switch state.fetch {
        case .idle:
            action = button(YourModelSetupWords.fetchAction, #selector(fetchTapped))
        case .fetching(_, let status):
            action = button(YourModelSetupWords.cancel, #selector(stopFetchTapped))
            body = status
        case .failed(let reason):
            action = button(YourModelSetupWords.tryAgain, #selector(fetchTapped))
            body = reason
        }
        road(YourModelSetupWords.fetchTitle, body, action)
        guard case .fetching(let fraction, _) = state.fetch else { return }
        let bar = NSProgressIndicator()
        bar.style = .bar
        bar.minValue = 0
        bar.maxValue = 1
        if let fraction {
            bar.isIndeterminate = false
            bar.doubleValue = fraction
        } else {
            bar.isIndeterminate = true
            bar.startAnimation(nil)
        }
        add(bar)
    }

    private func drawGetOne(_ state: YourModelSetup.State) {
        heading(YourModelSetupWords.noneTitle, YourModelSetupWords.noneBody(state))
        road(
            YourModelSetupWords.borrowTitle, YourModelSetupWords.borrowBody,
            button(YourModelSetupWords.lookAgain, #selector(lookTapped)))
        if state.fetchesInto != nil { fetchRow(state) }
        for (index, profile) in YourModelGetOne.askable(profiles).enumerated() {
            road(
                YourModelSetupWords.agentTitle + " · " + profile.name, YourModelSetupWords.agentBody(profile.name),
                button(YourModelSetupWords.agentAction, #selector(agentTapped), tag: index))
        }
        if state.ollamas.isEmpty {
            road(
                YourModelSetupWords.ollamaTitle, YourModelSetupWords.ollamaBody,
                button(YourModelSetupWords.ollamaAction, #selector(ollamaTapped)))
        }
        road(
            YourModelSetupWords.manualTitle, YourModelSetupWords.manualBody,
            button(YourModelSetupWords.typeAddress, #selector(manualTapped)))
        footer([cancelButton, button(YourModelSetupWords.lookAgain, primary: true, #selector(lookTapped))])
    }

    private func drawManual(_ state: YourModelSetup.State) {
        heading(YourModelSetupWords.manualTitle, YourModelSetupWords.manualBody)
        addressField.stringValue = state.address
        modelField.stringValue = state.model
        let check = button(YourModelSetupWords.check, #selector(checkTapped))
        let addressRow = NSStackView(views: [field(YourModelSetupWords.addressLabel, addressField), check])
        addressRow.orientation = .horizontal
        addressRow.alignment = .bottom
        addressRow.spacing = MacTheme.Spacing.s
        add(addressRow)
        add(field(YourModelSetupWords.modelLabel, modelField))
        switch state.check {
        case .idle:
            break
        case .checking:
            note(YourModelSetupWords.checking)
        case .refused(let reason):
            note(reason, color: MacTheme.Color.warning)
        case .listed(let found):
            note(YourModelSetupWords.listed(found.count))
            listed = found
            radios(found, chosen: state.model, address: nil)
        }
        footer([button(YourModelSetupWords.back, #selector(backTapped)), button(YourModelSetupWords.useThis, primary: true, #selector(useTypedTapped))])
        window?.makeFirstResponder(state.address.isEmpty ? addressField : modelField)
    }

    private func field(_ title: String, _ field: NSTextField) -> NSView {
        let caption = NSTextField(labelWithString: title.uppercased())
        caption.font = MacTheme.Ramp.font(.metricLabel)
        caption.textColor = MacTheme.Color.tertiaryLabel
        let stack = NSStackView(views: [caption, field])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = MacTheme.Spacing.xs
        field.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        return stack
    }

    private func drawTrying(_ state: YourModelSetup.State) {
        guard let chosen = state.chosen else { return }
        heading(YourModelSetupWords.tryingTitle, YourModelSetupWords.rulesSay + ": " + NeuralGistSample.rulesWords)
        let card = NSStackView()
        card.orientation = .vertical
        card.alignment = .leading
        card.spacing = MacTheme.Spacing.xs
        card.edgeInsets = NSEdgeInsets(top: 12, left: 14, bottom: 12, right: 14)
        card.wantsLayer = true
        card.layer?.cornerRadius = 10
        card.layer?.backgroundColor = MacTheme.Color.accent.withAlphaComponent(0.07).cgColor
        var ready = false
        switch state.trial {
        case .idle, .asking:
            let spinner = NSProgressIndicator()
            spinner.style = .spinning
            spinner.controlSize = .small
            spinner.startAnimation(nil)
            let words = NSTextField(labelWithString: YourModelSetupWords.asking(chosen.label, steps: NeuralGistSample.stepCount))
            words.font = MacTheme.Ramp.font(.panelDetail)
            words.textColor = MacTheme.Color.secondaryLabel
            let line = NSStackView(views: [spinner, words])
            line.orientation = .horizontal
            line.spacing = MacTheme.Spacing.s
            card.addArrangedSubview(line)
        case .told(let gist, let seconds):
            ready = true
            let title = NSTextField(wrappingLabelWithString: "\(NeuralGistWords.mark) \(gist.title)".uppercased())
            title.font = MacTheme.Ramp.font(.panelLabel)
            title.textColor = MacTheme.Color.accent
            let now = NSTextField(wrappingLabelWithString: gist.now)
            now.font = MacTheme.Ramp.font(.cardTitle)
            card.addArrangedSubview(title)
            card.addArrangedSubview(now)
            for stage in gist.stages {
                let says = NSTextField(wrappingLabelWithString: "✓  " + stage.says)
                says.font = MacTheme.Ramp.font(.panelDetail)
                says.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
                let range = NSTextField(labelWithString: NeuralGistWords.range(stage.from, stage.to))
                range.font = MacTheme.Ramp.font(.panelFootnote)
                range.textColor = MacTheme.Color.secondaryLabel
                range.setContentHuggingPriority(.required, for: .horizontal)
                let line = NSStackView(views: [says, range])
                line.orientation = .horizontal
                line.spacing = MacTheme.Spacing.s
                card.addArrangedSubview(line)
                line.widthAnchor.constraint(equalTo: card.widthAnchor, constant: -28).isActive = true
            }
            let took = NSTextField(
                labelWithString: YourModelSetupWords.told(seconds: seconds) + " · "
                    + NeuralGistWords.byline(writer: chosen.label, place: ""))
            took.font = MacTheme.Ramp.font(.panelFootnote)
            took.textColor = MacTheme.Color.secondaryLabel
            card.addArrangedSubview(took)
        case .failed:
            let failed = NSTextField(wrappingLabelWithString: YourModelSetupWords.failed(chosen.label))
            failed.font = MacTheme.Ramp.font(.panelDetail)
            failed.textColor = MacTheme.Color.warning
            card.addArrangedSubview(failed)
            failed.widthAnchor.constraint(equalTo: card.widthAnchor, constant: -28).isActive = true
            card.addArrangedSubview(button(YourModelSetupWords.tryAgain, #selector(tryAgainTapped)))
        }
        add(card)
        let usesTitle = NSTextField(labelWithString: YourModelSetupWords.usesTitle)
        usesTitle.font = MacTheme.Ramp.font(.panelLabel)
        add(usesTitle)
        column.setCustomSpacing(MacTheme.Spacing.xs, after: usesTitle)
        let uses = state.uses
        let rows: [(String, String, Bool, (inout YourModelSetup.Uses, Bool) -> Void)] = [
            (YourModelSetupWords.useInShort, YourModelSetupWords.useInShortBody, uses.inShort, { $0.inShort = $1 }),
            (
                CleanTellerWords.useTitle, CleanTellerWords.line(.yours(chosen.helper(chosenByHand: true)), recipe: .standard),
                uses.clean, { $0.clean = $1 }
            ),
            (YourModelSetupWords.useStudio, YourModelSetupWords.useStudioBody, uses.studio, { $0.studio = $1 }),
            (YourModelSetupWords.useShipped, YourModelSetupWords.useShippedBody, uses.shipped, { $0.shipped = $1 }),
        ]
        for (index, row) in rows.enumerated() {
            let box = NSButton(checkboxWithTitle: row.0, target: self, action: #selector(useToggled))
            box.state = row.2 ? .on : .off
            box.tag = index
            useActions.append(row.3)
            let detail = NSTextField(wrappingLabelWithString: row.1)
            detail.font = MacTheme.Ramp.font(.panelFootnote)
            detail.textColor = MacTheme.Color.secondaryLabel
            let stack = NSStackView(views: [box, detail])
            stack.orientation = .vertical
            stack.alignment = .leading
            stack.spacing = 0
            stack.edgeInsets = NSEdgeInsets(top: 0, left: 0, bottom: 0, right: 0)
            add(stack)
            detail.leadingAnchor.constraint(equalTo: stack.leadingAnchor, constant: 20).isActive = true
            detail.trailingAnchor.constraint(equalTo: stack.trailingAnchor).isActive = true
        }
        note(YourModelSetupWords.privacy(chosen))
        let finish = button(YourModelSetupWords.finish, primary: ready, #selector(finishTapped))
        if case .asking = state.trial { finish.isEnabled = false }
        footer([button(YourModelSetupWords.back, #selector(backTapped)), finish])
    }

    func controlTextDidChange(_ note: Notification) {
        guard let field = note.object as? NSTextField else { return }
        if field === addressField { setup.setAddress(field.stringValue) }
        if field === modelField { setup.setModel(field.stringValue) }
    }

    @objc private func cancelTapped() { end() }
    @objc private func lookTapped() { look() }
    @objc private func manualTapped() { setup.openManual() }
    @objc private func listTapped() { setup.showAll(!setup.state.showsAll) }
    @objc private func useTapped() { setup.useChosen() }
    @objc private func fetchTapped() { setup.fetchRecommended() }
    @objc private func stopFetchTapped() { setup.cancelFetch() }
    @objc private func backTapped() { setup.back() }
    @objc private func tryAgainTapped() { setup.tryAgain() }

    @objc private func checkTapped() {
        setup.setAddress(addressField.stringValue)
        setup.check()
    }

    @objc private func useTypedTapped() {
        setup.setAddress(addressField.stringValue)
        setup.setModel(modelField.stringValue)
        setup.useTyped()
    }

    @objc private func radioTapped(_ sender: NSButton) {
        guard listed.indices.contains(sender.tag) else { return }
        let candidate = listed[sender.tag]
        if setup.state.page == .manual {
            setup.setModel(candidate.model)
            modelField.stringValue = candidate.model
            drawn = nil
            draw(setup.state)
        } else {
            setup.choose(candidate)
        }
    }

    @objc private func useToggled(_ sender: NSButton) {
        guard useActions.indices.contains(sender.tag) else { return }
        var uses = setup.state.uses
        useActions[sender.tag](&uses, sender.state == .on)
        setup.setUses(uses)
    }

    @objc private func ollamaTapped() {
        guard let url = URL(string: YourModelSetupWords.ollamaPage) else { return }
        NSWorkspace.shared.open(url)
    }

    /// Opens a new chat on the server with the setup ask in its box, unsent.
    @objc private func agentTapped(_ sender: NSButton) {
        let askable = YourModelGetOne.askable(profiles)
        guard askable.indices.contains(sender.tag),
            let main = NSApp.windows.lazy.compactMap({ $0.windowController as? MainWindowController }).first
        else { return }
        let profile = askable[sender.tag]
        end()
        main.window?.makeKeyAndOrderFront(nil)
        main.presentNewChat(on: profile, carrying: CarryPlan(brief: nil, draft: YourModelGetOne.brief))
    }

    @objc private func finishTapped() {
        guard let filed = setup.finish() else { return }
        MidgarLog.info("your model: setup filed \(filed.model) default=\(setup.state.tookDefault)", category: .lifecycle)
    }
}
