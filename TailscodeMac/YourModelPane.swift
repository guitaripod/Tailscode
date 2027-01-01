import AppKit
import CodingAgentKitApple
import MidgarCore
import ObjectiveC
import TailscodeCore

/// The Your model page of Settings: the language model the person runs, found without typing,
/// proved by asking it two sentences with the time to the first word and the rate shown, and put
/// to work. The models found are one pop-up grouped by machine, as a Mac lists a choice. Nothing is
/// loaded on the page's own account: a model llama-swap would have to load waits for a press.
@MainActor
final class YourModelPane: NSObject {
    private static var key: UInt8 = 0

    private let nameLabel = NSTextField(labelWithString: "")
    private let placeLabel = MacDialogs.detailLabel(YourModelWords.explainer, wraps: true)
    private let spinner = NSProgressIndicator()
    private let proofLabel = NSTextField(labelWithString: "")
    private let quoteLabel = MacDialogs.detailLabel("", wraps: true)
    private let proveButton = NSButton(title: YourModelWords.proveAgain, target: nil, action: nil)
    private let lookButton = NSButton(title: YourModelWords.lookAgain, target: nil, action: nil)
    private let suggestTitle = SettingsRow.heading("")
    private let suggestButton = NSButton(title: "", target: nil, action: nil)
    private lazy var suggestRow = SettingsRow.make(
        title: suggestTitle, detail: MacDialogs.detailLabel(YourModelWords.suggestBody, wraps: true), trailing: [suggestButton])
    private let privacyLabel = MacDialogs.detailLabel("", wraps: true)
    private let modelsPopUp = NSPopUpButton(frame: .zero, pullsDown: false)
    private let modelsCount = SettingsRow.heading("")
    private lazy var studioToggle = SettingsRow.toggle(
        YourModelWords.studioTitle, target: self, action: #selector(studioChanged))
    private lazy var shortToggle = SettingsRow.toggle(
        NeuralGistWords.settingTitle, target: self, action: #selector(shortChanged))
    private lazy var shippedToggle = SettingsRow.toggle(
        ShippedWords.useTitle, target: self, action: #selector(shippedChanged))
    private lazy var cleanToggle = SettingsRow.toggle(
        CleanTellerWords.useTitle, target: self, action: #selector(cleanChanged))
    private let cleanDetail = MacDialogs.detailLabel(CleanTellerWords.line(), wraps: true)
    private let shortSampleLabel = MacDialogs.detailLabel("", wraps: true)
    private var shortTask: Task<Void, Never>?
    private let sampleLabel = MacDialogs.detailLabel("", wraps: true)
    private let agentsTitle = SettingsRow.heading("")
    private let agentsDetail = MacDialogs.detailLabel(YourModelWords.agentsNone, wraps: true)
    private let carryButton = NSButton(title: YourModelWords.carry, target: nil, action: nil)
    private let getOneColumn = FillingStack()

    private var servers: [YourModelServer] = []
    private var profiles: [ConnectionProfile] = []
    private var listed: [YourModelCandidate?] = []
    private var suggested: YourModelCandidate?
    private var looking = false
    private var proof: Task<Void, Never>?
    private var generation = 0
    private var sampleTask: Task<Void, Never>?
    private var watch: YourModelWatch?
    private var shown: String?
    private var staged: Staged?

    /// The model the page is about.
    private var filed: ImageGenHelper? { staged?.filed ?? YourModelStore.current() }

    /// What a check has the page say in place of asking the machines.
    struct Staged {
        let filed: ImageGenHelper
        let servers: [YourModelServer]
        let line: String
        let quote: String
    }

    /// Fills `column` with the page and ties this pane's life to it.
    /// - Returns: what lands `staged` on the page the way an answer from the machines does, once it stands.
    @discardableResult
    static func fill(_ column: NSStackView, staged: Staged? = nil) -> @MainActor () -> Void {
        let pane = YourModelPane()
        objc_setAssociatedObject(column, &key, pane, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        pane.build(into: column)
        for label in column.arrangedSubviews where label is NSTextField && label.identifier != MacSettingsFold.headerID {
            label.identifier = SettingsColumnsView.stretchID
        }
        if let staged { return { [weak pane] in pane?.land(staged) } }
        if let filed = YourModelStore.current() { pane.showFiled(filed, candidate: nil) }
        pane.follow()
        pane.look()
        return {}
    }

    private func land(_ staged: Staged) {
        self.staged = staged
        servers = staged.servers
        showFiled(staged.filed, candidate: YourModelPick.find(staged.filed, in: servers))
        proofLabel.isHidden = false
        proveButton.isHidden = false
        finish(line: staged.line, quote: staged.quote, generation: generation)
        renderModels()
        renderAgents()
        suggested = servers.flatMap(\.models).last
        showSuggestion()
        for (label, text) in [(sampleLabel, YourModelWords.itWrites), (shortSampleLabel, YourModelWords.itSays)] {
            label.isHidden = false
            label.stringValue = text + ": " + staged.quote
        }
    }

    private func build(into column: NSStackView) {
        column.addArrangedSubview(MacDialogs.sectionHeader(YourModelWords.title))
        nameLabel.font = MacTheme.Ramp.font(.panelTitle)
        nameLabel.lineBreakMode = .byTruncatingTail
        spinner.style = .spinning
        spinner.controlSize = .small
        spinner.isDisplayedWhenStopped = false
        nameLabel.isHidden = true
        column.addArrangedSubview(nameLabel)
        column.addArrangedSubview(placeLabel)
        proofLabel.font = MacTheme.Ramp.font(.panelLabel)
        proofLabel.isHidden = true
        quoteLabel.isHidden = true
        column.addArrangedSubview(proofLabel)
        column.addArrangedSubview(quoteLabel)
        target(proveButton, #selector(proveAgain))
        target(lookButton, #selector(lookAgain))
        for button in [proveButton, lookButton, suggestButton, carryButton] { button.bezelStyle = .rounded }
        proveButton.isHidden = true
        let buttons = NSStackView(views: [proveButton, lookButton, spinner])
        buttons.orientation = .horizontal
        buttons.spacing = MacTheme.Spacing.s
        column.addArrangedSubview(buttons)

        target(suggestButton, #selector(useSuggested))
        suggestButton.keyEquivalent = "\r"
        suggestButton.lineBreakMode = .byTruncatingTail
        suggestButton.widthAnchor.constraint(lessThanOrEqualToConstant: SettingsRow.widestPopUp).isActive = true
        suggestRow.isHidden = true
        column.addArrangedSubview(suggestRow)

        let lock = NSImageView(image: NSImage(systemSymbolName: "lock.fill", accessibilityDescription: nil) ?? NSImage())
        lock.contentTintColor = .tertiaryLabelColor
        lock.setContentHuggingPriority(.required, for: .horizontal)
        let privacy = NSStackView(views: [lock, privacyLabel])
        privacy.orientation = .horizontal
        privacy.alignment = .firstBaseline
        privacy.distribution = .fill
        privacy.spacing = MacTheme.Spacing.xs
        privacy.isHidden = true
        column.addArrangedSubview(privacy)

        column.addArrangedSubview(spacer(MacTheme.Spacing.m))
        column.addArrangedSubview(MacDialogs.sectionHeader(YourModelWords.others))
        modelsPopUp.target = self
        modelsPopUp.action = #selector(pickedModel)
        modelsPopUp.autoenablesItems = false
        modelsPopUp.setAccessibilityLabel(YourModelWords.others)
        modelsPopUp.isHidden = true
        modelsPopUp.widthAnchor.constraint(lessThanOrEqualToConstant: 320).isActive = true
        column.addArrangedSubview(SettingsRow.make(title: modelsCount, detail: nil, trailing: [modelsPopUp]))

        column.addArrangedSubview(spacer(MacTheme.Spacing.m))
        column.addArrangedSubview(MacDialogs.sectionHeader(YourModelWords.usesTitle))
        studioToggle.state = (YourModelStore.current()?.enabled ?? true) ? .on : .off
        column.addArrangedSubview(
            SettingsRow.make(title: YourModelWords.studioTitle, detail: YourModelWords.studioSubtitle, trailing: [studioToggle]))
        addSample(
            YourModelWords.youType + ": " + YourModelWords.sampleBrief, shownBy: #selector(showSample), in: sampleLabel, to: column)

        shortToggle.state = NeuralGistSetting.isOn ? .on : .off
        column.addArrangedSubview(
            SettingsRow.make(title: NeuralGistWords.settingTitle, detail: Self.shortSubtitle, trailing: [shortToggle]))
        addSample(
            YourModelWords.rulesSay + ": " + NeuralGistSample.rulesWords, shownBy: #selector(showShortSample),
            in: shortSampleLabel, to: column)

        showClean()
        column.addArrangedSubview(
            SettingsRow.make(title: SettingsRow.heading(CleanTellerWords.useTitle), detail: cleanDetail, trailing: [cleanToggle]))

        shippedToggle.state = ShippedSetting.isOn ? .on : .off
        column.addArrangedSubview(
            SettingsRow.make(title: ShippedWords.useTitle, detail: ShippedWords.useSubtitle, trailing: [shippedToggle]))

        column.addArrangedSubview(spacer(MacTheme.Spacing.m))
        column.addArrangedSubview(MacDialogs.sectionHeader(YourModelWords.agentsTitle))
        target(carryButton, #selector(carry))
        carryButton.isHidden = true
        agentsTitle.isHidden = true
        column.addArrangedSubview(SettingsRow.make(title: agentsTitle, detail: agentsDetail, trailing: [carryButton]))

        getOneColumn.spacing = MacTheme.Spacing.s
        getOneColumn.isHidden = true
        column.addArrangedSubview(getOneColumn)
    }

    /// What the model is given and a button that has it answer, with the answer under the two once there is one.
    private func addSample(_ asked: String, shownBy action: Selector, in answer: NSTextField, to column: NSStackView) {
        let show = NSButton(title: YourModelWords.showMe, target: self, action: action)
        show.bezelStyle = .rounded
        show.controlSize = .small
        let row = SettingsRow.make(title: MacDialogs.detailLabel(asked, wraps: true), detail: answer, trailing: [show])
        row.alignment = .top
        answer.isHidden = true
        if let above = column.arrangedSubviews.last { column.setCustomSpacing(MacTheme.Spacing.xs, after: above) }
        column.addArrangedSubview(row)
        column.setCustomSpacing(MacTheme.Spacing.l, after: row)
    }

    private func look() {
        guard !looking else { return }
        looking = true
        spinner.startAnimation(nil)
        lookButton.isEnabled = false
        let profiles = ServerDirectory.shared.servers
        let places = StudioPlatform.modelPlaces()
        if servers.isEmpty { modelsCount.stringValue = YourModelWords.lookingOn(places.map(\.machine)) }
        Task { [weak self] in
            let servers = await YourModelSurvey.survey(places)
            self?.landed(servers, profiles: profiles)
        }
    }

    private func landed(_ servers: [YourModelServer], profiles: [ConnectionProfile]) {
        looking = false
        spinner.stopAnimation(nil)
        lookButton.isEnabled = true
        self.servers = servers
        self.profiles = profiles
        if let filed = YourModelStore.adopt(servers) {
            if filed.identity != shown { hideSamples() }
            shown = filed.identity
            let candidate = YourModelPick.find(filed, in: servers)
            showFiled(filed, candidate: candidate)
            proveIfFree(candidate)
        } else {
            nameLabel.isHidden = false
            nameLabel.stringValue = YourModelWords.noneTitle
            placeLabel.stringValue = YourModelWords.noneBody
        }
        renderModels()
        renderAgents()
        renderSuggestion()
        renderGetOne()
        MidgarLog.info("your model survey servers=\(servers.count) filed=\(YourModelStore.current()?.model ?? "none")", category: .ui)
    }

    private func choose(_ candidate: YourModelCandidate) {
        YourModelStore.choose(candidate, byHand: true)
        filingChanged()
    }

    /// Another model was filed, here or by another surface, or the Studio's leave to use it changed.
    private func filingChanged() {
        guard let filed = YourModelStore.current() else { return }
        let candidate = YourModelPick.find(filed, in: servers)
        showFiled(filed, candidate: candidate)
        guard filed.identity != shown else { return }
        shown = filed.identity
        renderModels()
        renderAgents()
        renderSuggestion()
        hideSamples()
        proveIfFree(candidate)
    }

    private func follow() {
        watch = YourModelWatch { [weak self] in Task { @MainActor [weak self] in self?.filingChanged() } }
    }

    /// What one model wrote is not shown as another's.
    private func hideSamples() {
        sampleTask?.cancel()
        shortTask?.cancel()
        sampleLabel.isHidden = true
        shortSampleLabel.isHidden = true
    }

    private func showFiled(_ filed: ImageGenHelper, candidate: YourModelCandidate?) {
        nameLabel.isHidden = false
        nameLabel.stringValue = filed.label ?? filed.model
        var lines = [candidate.map(YourModelWords.place) ?? YourModelWords.place(filed)]
        if let candidate {
            if let state = YourModelWords.state(candidate) { lines[0] += " · " + state }
            if filed.chosenByHand != true { lines.append(YourModelWords.defaultReason(candidate)) }
        }
        placeLabel.stringValue = lines.joined(separator: "\n")
        privacyLabel.stringValue = YourModelWords.privacy(filed)
        privacyLabel.superview?.isHidden = false
        studioToggle.state = filed.enabled ? .on : .off
        showClean()
    }

    private func proveIfFree(_ candidate: YourModelCandidate?) {
        if YourModelPick.asksOnItsOwn(candidate) {
            prove()
            return
        }
        proof?.cancel()
        generation += 1
        proveButton.isEnabled = true
        quoteLabel.isHidden = false
        proofLabel.isHidden = false
        proofLabel.stringValue = candidate == nil ? YourModelWords.notFoundTitle : YourModelWords.notLoadedTitle
        quoteLabel.stringValue = candidate.flatMap(YourModelWords.caution) ?? YourModelWords.notFoundBody
        proveButton.title = candidate == nil ? YourModelWords.proveAgain : YourModelWords.loadAndAsk
        proveButton.isHidden = false
    }

    private func prove() {
        guard let filed = YourModelStore.current() else { return }
        proof?.cancel()
        generation += 1
        let mine = generation
        proveButton.isHidden = false
        proveButton.isEnabled = false
        proveButton.title = YourModelWords.proveAgain
        proofLabel.isHidden = false
        proofLabel.stringValue = YourModelWords.proving(filed.label ?? filed.model)
        quoteLabel.isHidden = true
        proof = Task { [weak self] in
            do {
                let proof = try await YourModelProving.prove(filed) { [weak self] text in
                    Task { @MainActor [weak self] in
                        guard let self, self.generation == mine else { return }
                        self.quoteLabel.isHidden = false
                        self.quoteLabel.stringValue = "“" + text + "”"
                    }
                }
                self?.finish(line: proof.line, quote: "“" + proof.text + "”", generation: mine)
                MidgarLog.info("your model proof first=\(proof.firstWord) rate=\(proof.perSecond ?? -1)", category: .ui)
            } catch {
                let reason = (error as? ImageGenEnhancer.Failure)?.reason ?? error.localizedDescription
                self?.finish(line: YourModelWords.provingFailed(reason), quote: nil, generation: mine)
            }
        }
    }

    private func finish(line: String, quote: String?, generation mine: Int) {
        guard generation == mine else { return }
        proveButton.isEnabled = true
        proofLabel.stringValue = line
        if let quote {
            quoteLabel.isHidden = false
            quoteLabel.stringValue = quote
        }
    }

    private func renderModels() {
        modelsPopUp.removeAllItems()
        listed = []
        let total = servers.flatMap(\.models).count
        modelsCount.stringValue = total == 0 ? YourModelWords.noneTitle : YourModelWords.found(models: total, servers: servers.count)
        modelsPopUp.isHidden = total == 0
        let menu = modelsPopUp.menu ?? NSMenu()
        var selected: NSMenuItem?
        for server in servers {
            let heading = NSMenuItem(title: server.heading, action: nil, keyEquivalent: "")
            heading.isEnabled = false
            menu.addItem(heading)
            listed.append(nil)
            for row in server.rows(filed: filed) {
                let candidate = row.candidate
                let item = NSMenuItem(title: row.title, action: nil, keyEquivalent: "")
                item.indentationLevel = 1
                item.toolTip = row.detail
                if let state = YourModelWords.state(candidate) { item.title += "  —  " + state }
                menu.addItem(item)
                listed.append(candidate)
                if row.isFiled { selected = item }
            }
        }
        if let filed, selected == nil {
            let away = NSMenuItem(title: filed.label ?? filed.model, action: nil, keyEquivalent: "")
            away.isEnabled = false
            menu.insertItem(away, at: 0)
            listed.insert(nil, at: 0)
            selected = away
        }
        if let selected { modelsPopUp.select(selected) }
    }

    private func renderAgents() {
        guard let filed else {
            agentsTitle.isHidden = true
            agentsDetail.stringValue = YourModelWords.agentsNone
            carryButton.isHidden = true
            return
        }
        agentsTitle.isHidden = false
        agentsTitle.stringValue = filed.label ?? filed.model
        let offers = YourModelAgents.offers(of: filed.model, profiles: profiles)
        guard let first = offers.first else {
            agentsDetail.stringValue = YourModelWords.agentsNone
            carryButton.isHidden = true
            return
        }
        agentsDetail.stringValue = YourModelWords.agentsOffer(offers.map(\.said))
        let carried = YourModelAgents.isCarried(first)
        carryButton.title = carried ? YourModelWords.carried : YourModelWords.carry
        carryButton.isEnabled = !carried
        carryButton.isHidden = false
    }

    private func renderSuggestion() {
        suggested = YourModelPick.suggestion(for: YourModelStore.current(), in: servers)
        showSuggestion()
    }

    private func showSuggestion() {
        suggestRow.isHidden = suggested == nil
        guard let suggested else { return }
        suggestTitle.stringValue = YourModelWords.suggestTitle(suggested)
        suggestButton.title = YourModelWords.suggestAction(suggested)
    }

    private func renderGetOne() {
        getOneColumn.arrangedSubviews.forEach { $0.removeFromSuperview() }
        let none = servers.isEmpty && YourModelStore.current() == nil
        getOneColumn.isHidden = !none
        guard none else { return }
        getOneColumn.addArrangedSubview(spacer(MacTheme.Spacing.m))
        getOneColumn.addArrangedSubview(MacDialogs.sectionHeader(YourModelWords.getOneTitle))
        getOneColumn.addArrangedSubview(MacDialogs.detailLabel(YourModelWords.noneBody, wraps: true))
        for (index, profile) in YourModelGetOne.askable(profiles).enumerated() {
            let button = NSButton(title: YourModelWords.getOneAction, target: self, action: #selector(askAgent))
            button.bezelStyle = .rounded
            button.tag = index
            getOneColumn.addArrangedSubview(
                SettingsRow.make(title: profile.name, detail: YourModelWords.getOneBody(profile.name), trailing: [button]))
        }
    }

    @objc private func proveAgain() { prove() }
    @objc private func lookAgain() { look() }

    @objc private func useSuggested() {
        guard let suggested else { return }
        choose(suggested)
    }

    @objc private func pickedModel() {
        let index = modelsPopUp.indexOfSelectedItem
        guard listed.indices.contains(index), let candidate = listed[index] else { return }
        choose(candidate)
    }

    @objc private func studioChanged() {
        YourModelStore.setStudio(studioToggle.state == .on)
    }

    @objc private func shortChanged() {
        NeuralGistSetting.set(shortToggle.state == .on)
    }

    @objc private func cleanChanged() {
        CleanSetting.update { $0.modelTidies = cleanToggle.state == .on }
        showClean()
    }

    private func showClean() {
        cleanToggle.state = CleanSetting.current.modelTidies ? .on : .off
        cleanDetail.stringValue = CleanTellerWords.line()
    }

    @objc private func shippedChanged() {
        ShippedSetting.set(shippedToggle.state == .on)
    }

    /// What the switch does, and, with no model of the person's own filed, who tells turns instead.
    private static var shortSubtitle: String {
        guard YourModelStore.current() == nil, let device = NeuralGistDesk.shared.deviceModel else {
            return NeuralGistWords.settingSubtitle
        }
        return NeuralGistWords.settingSubtitle + " "
            + NeuralGistWords.deviceTells(NeuralGistWords.byline(writer: device.name, place: device.place))
    }

    @objc private func showShortSample() {
        let filed = YourModelStore.current()
        let device = filed == nil ? NeuralGistDesk.shared.deviceModel : nil
        guard filed != nil || device != nil else { return }
        shortTask?.cancel()
        shortSampleLabel.isHidden = false
        shortSampleLabel.stringValue = YourModelWords.itSays + ": …"
        shortTask = Task { [weak self] in
            let gist: NeuralGist? =
                if let filed { await NeuralGistSample.write(helper: filed) } else if let device {
                    await NeuralGistSample.write(device: device)
                } else { nil }
            guard !Task.isCancelled else { return }
            self?.shortSampleLabel.stringValue =
                gist.map { YourModelWords.itSays + ": " + NeuralGistSample.line($0) } ?? NeuralGistSample.failed
        }
    }

    @objc private func carry() {
        guard let filed = YourModelStore.current(),
            let offer = YourModelAgents.offers(of: filed.model, profiles: profiles).first
        else { return }
        if YourModelAgents.carry(offer, name: filed.label) == .full {
            agentsDetail.stringValue = YourModelWords.partyFull
            return
        }
        renderAgents()
    }

    /// Opens a new chat on the server with the setup ask in its box, unsent.
    @objc private func askAgent(_ sender: NSButton) {
        let askable = YourModelGetOne.askable(profiles)
        guard askable.indices.contains(sender.tag),
            let main = NSApp.windows.lazy.compactMap({ $0.windowController as? MainWindowController }).first
        else { return }
        sender.window?.close()
        main.window?.makeKeyAndOrderFront(nil)
        main.presentNewChat(on: askable[sender.tag], carrying: CarryPlan(brief: nil, draft: YourModelGetOne.brief))
    }

    @objc private func showSample() {
        guard let filed = YourModelStore.current() else { return }
        sampleTask?.cancel()
        sampleLabel.isHidden = false
        sampleLabel.stringValue = YourModelWords.itWrites + ": …"
        let enhancer = ImageGenEnhancer(helper: filed)
        let ask = ImageGenRewriteAsk(brief: YourModelWords.sampleBrief, context: ImageGenRewriteContext())
        sampleTask = Task { [weak self] in
            do {
                let read = try await enhancer.stream(ask) { [weak self] text in
                    Task { @MainActor [weak self] in
                        self?.sampleLabel.stringValue = YourModelWords.itWrites + ": " + YourModelWords.excerpt(text)
                    }
                }
                self?.sampleLabel.stringValue = YourModelWords.itWrites + ": " + YourModelWords.excerpt(read.prompt)
            } catch {
                guard !Task.isCancelled else { return }
                self?.sampleLabel.stringValue = YourModelWords.provingFailed(
                    (error as? ImageGenEnhancer.Failure)?.reason ?? error.localizedDescription)
            }
        }
    }

    private func target(_ button: NSButton, _ action: Selector) {
        button.target = self
        button.action = action
    }

    private func spacer(_ height: CGFloat) -> NSView {
        let view = NSView()
        view.heightAnchor.constraint(equalToConstant: height).isActive = true
        return view
    }
}
