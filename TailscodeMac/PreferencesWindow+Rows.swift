import AppKit
import CodingAgentKit
import CodingAgentKitApple
import TailscodeCore
import UserNotifications

extension PreferencesWindow {
    static func themeTitle(_ id: String) -> String {
        guard id != ThemeSelection.systemID else {
            return Localized.text("System — macOS's own colours, under Liquid Glass")
        }
        let theme = AppTheme.named(id)
        return "\(theme.name) — \(theme.blurb)"
    }

    /// The theme as a pop-up of two shelves: the places under their own heading, then everything
    /// else, with the reason the first two stand apart said under the row. The headings and the
    /// line between them take places in the menu, so a choice is read from its item, never from
    /// where it stands.
    func themeRow() -> NSView {
        let row = popUpRow(
            title: Localized.text("Theme"), subtitle: Self.themeSubtitle, options: [], selected: 0,
            action: #selector(themeChanged))
        guard let popUp = Self.popUp(in: row) else { return row }
        popUp.menu = Self.themeMenu()
        let worn = ThemeSelection.usesSystemPalette ? ThemeSelection.systemID : ThemeSelection.theme.id
        popUp.selectItem(at: popUp.indexOfItem(withRepresentedObject: worn))
        return row
    }

    static var themeSubtitle: String {
        let shelf = ThemeShelf.places
        let names = shelf.themes.map(\.name).joined(separator: " · ")
        return "\(names). \(shelf.reason ?? "")"
    }

    static func themeMenu() -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        let leading = ThemeShelf.places.themes.count
        for (index, id) in themeIDs.enumerated() {
            if index == 0 { menu.addItem(.sectionHeader(title: ThemeShelf.places.title)) }
            if index == leading {
                menu.addItem(.separator())
                menu.addItem(.sectionHeader(title: ThemeShelf.palettes.title))
            }
            let item = NSMenuItem(title: themeTitle(id), action: nil, keyEquivalent: "")
            item.representedObject = id
            menu.addItem(item)
        }
        return menu
    }

    @objc func themeChanged(_ sender: NSPopUpButton) {
        guard let id = sender.selectedItem?.representedObject as? String else { return }
        ThemeSelection.setThemeID(id)
        MacTheme.Chrome.apply()
    }

    @objc func appearanceChanged(_ sender: NSPopUpButton) {
        ThemeSelection.setAppearance(ThemeAppearance.allCases[sender.indexOfSelectedItem])
        MacTheme.Chrome.apply()
    }

    @objc func chatDensityChanged(_ sender: NSPopUpButton) {
        ChatDensitySetting.set(ChatDensity.allCases[sender.indexOfSelectedItem])
    }

    @objc func activityStyleChanged(_ sender: NSPopUpButton) {
        ActivityStyleSetting.set(ActivityStyle.allCases[sender.indexOfSelectedItem])
    }

    @objc func gistChanged(_ sender: NSButton) { NeuralGistSetting.set(sender.state == .on) }

    @objc func listStartChanged(_ sender: NSPopUpButton) {
        NeuralListStart.set(NeuralListStart.Choice.allCases[sender.indexOfSelectedItem])
    }

    @objc func usageMeterThemeChanged(_ sender: NSPopUpButton) {
        let themes = UsageMeterTheme.all
        let index = sender.indexOfSelectedItem
        guard themes.indices.contains(index) else { return }
        let picked = themes[index]
        guard picked != QuotaBoardStore.current.meterTheme else { return }
        QuotaBoardStore.update { $0.meterTheme = picked }
    }

    @objc func usageMeterMutedChanged(_ sender: NSButton) {
        let on = sender.state == .on
        guard on != QuotaBoardStore.current.calmColors else { return }
        QuotaBoardStore.update { $0.calmColors = on }
    }

    /// Automatic follows the first preferred language; the engine's own list fills in once it
    /// has been read, which is an asynchronous question the window does not wait on.
    func dictationLanguageRow() -> NSView {
        let current = DictationPreferences.language.map { SpeechPack.language(of: $0) ?? $0 }
        let row = popUpRow(
            title: DictationReading.languageTitle, subtitle: DictationReading.languageFooter(surface: .pointer),
            options: [DictationReading.automatic] + [current.map(DictationReading.languageName)].compactMap { $0 },
            selected: current == nil ? 0 : 1, action: #selector(dictationLanguageChanged))
        guard let popUp = Self.popUp(in: row) else { return row }
        Task { @MainActor in
            let identifiers = await MacDictationEngines.shared.recognizer.languages()
            let named = identifiers.map { ($0, DictationReading.languageName($0)) }
                .sorted { $0.1.localizedCaseInsensitiveCompare($1.1) == .orderedAscending }
            popUp.removeAllItems()
            popUp.addItem(withTitle: DictationReading.automatic)
            for (identifier, name) in named {
                popUp.addItem(withTitle: name)
                popUp.lastItem?.representedObject = identifier
            }
            if let current, let index = named.firstIndex(where: { $0.0 == current }) {
                popUp.selectItem(at: index + 1)
            } else {
                popUp.selectItem(at: 0)
            }
        }
        return row
    }

    private static func popUp(in view: NSView) -> NSPopUpButton? {
        if let popUp = view as? NSPopUpButton { return popUp }
        for child in view.subviews {
            if let found = popUp(in: child) { return found }
        }
        return nil
    }

    @objc func dictationLanguageChanged(_ sender: NSPopUpButton) {
        DictationPreferences.language = sender.selectedItem?.representedObject as? String
        MacDictationEngines.shared.moved()
    }

    /// The button names the ears a take uses now. The sheet behind it is the only place a server is
    /// proven, so the name changes only once one has answered — and the pane is rebuilt from this
    /// same store the next time Settings opens.
    func dictationEarsRow() -> NSView {
        let button = NSButton(
            title: DictationEarsWords.value(DictationPreferences.server), target: self,
            action: #selector(openDictationEars(_:)))
        return buttonRow(
            title: DictationEarsWords.title,
            subtitle: DictationEarsWords.footer(device: "Mac"),
            button: button)
    }

    @objc func openDictationEars(_ sender: NSButton) {
        guard let window else { return }
        DictationEarsSheet.present(on: window) { [weak sender] server in
            sender?.title = DictationEarsWords.value(server)
        }
    }

    @objc func dictationLiveWordsChanged(_ sender: NSButton) {
        DictationPreferences.showsWordsLive = sender.state == .on
    }

    @objc func dictationChatWordsChanged(_ sender: NSButton) {
        DictationPreferences.usesChatWords = sender.state == .on
    }

    func popUpRow(
        title: String, subtitle: String, options: [String], selected: Int, action: Selector
    ) -> NSView {
        let label = NSTextField(labelWithString: title)
        label.font = MacTheme.Ramp.font(.panelLabel)
        let popUp = NSPopUpButton()
        popUp.addItems(withTitles: options)
        popUp.selectItem(at: min(selected, max(0, options.count - 1)))
        popUp.target = self
        popUp.action = action
        popUp.setAccessibilityLabel(title)
        popUp.setContentHuggingPriority(.required, for: .horizontal)
        popUp.setContentCompressionResistancePriority(MacTheme.Layout.belowWindowSize, for: .horizontal)
        let filler = NSView()
        filler.setContentHuggingPriority(.init(1), for: .horizontal)
        let row = NSStackView(views: [label, filler, popUp])
        row.orientation = .horizontal
        row.spacing = MacTheme.Spacing.s
        let detail = MacDialogs.detailLabel(subtitle, wraps: true)
        let column = NSStackView(views: [row, indented(detail, by: 0)])
        column.orientation = .vertical
        column.alignment = .leading
        column.spacing = 2
        row.widthAnchor.constraint(equalTo: column.widthAnchor).isActive = true
        return column
    }

    func switchRow(
        title: String, subtitle: String, value: Bool, action: Selector
    ) -> NSView {
        let toggle = NSButton(checkboxWithTitle: title, target: self, action: action)
        toggle.state = value ? .on : .off
        return switchRow(toggle, subtitle: subtitle)
    }

    /// The row of a switch the window keeps hold of, because something else moves it too.
    func switchRow(_ toggle: NSButton, subtitle: String) -> NSView {
        toggle.font = MacTheme.Ramp.font(.panelLabel)
        let detail = MacDialogs.detailLabel(subtitle, wraps: true)
        let column = NSStackView(views: [toggle, indented(detail)])
        column.orientation = .vertical
        column.alignment = .leading
        column.spacing = 2
        return column
    }

    func stepperRow(
        title: String, subtitle: String, value: Int, lower: Int, upper: Int, step: Int,
        valueLabel: NSTextField, action: Selector
    ) -> NSView {
        let label = NSTextField(labelWithString: title)
        label.font = MacTheme.Ramp.font(.panelLabel)
        valueLabel.stringValue = "\(value)"
        valueLabel.font = MacTheme.Ramp.font(.metricValue)
        valueLabel.alignment = .right
        floorWidth(valueLabel, 44)
        let stepper = NSStepper()
        stepper.minValue = Double(lower)
        stepper.maxValue = Double(upper)
        stepper.increment = Double(step)
        stepper.integerValue = value
        stepper.autorepeat = true
        stepper.valueWraps = false
        stepper.target = self
        stepper.action = action
        stepper.setAccessibilityLabel(title)
        let filler = NSView()
        filler.setContentHuggingPriority(.init(1), for: .horizontal)
        let row = NSStackView(views: [label, filler, valueLabel, stepper])
        row.orientation = .horizontal
        row.spacing = MacTheme.Spacing.s
        let detail = MacDialogs.detailLabel(subtitle, wraps: true)
        let column = NSStackView(views: [row, indented(detail, by: 0)])
        column.orientation = .vertical
        column.alignment = .leading
        column.spacing = 2
        row.widthAnchor.constraint(equalTo: column.widthAnchor).isActive = true
        return column
    }

    func sliderRow(
        title: String, subtitle: String, value: Double, valueLabel: NSTextField, action: Selector
    ) -> NSView {
        let label = NSTextField(labelWithString: title)
        label.font = MacTheme.Ramp.font(.panelLabel)
        valueLabel.stringValue = HapticStrength.label(value)
        valueLabel.font = MacTheme.Ramp.font(.metricValue)
        valueLabel.alignment = .right
        floorWidth(valueLabel, 60)
        let slider = NSSlider(
            value: value, minValue: HapticStrength.range.lowerBound,
            maxValue: HapticStrength.range.upperBound, target: self, action: action)
        slider.isContinuous = true
        slider.setAccessibilityLabel(title)
        slider.widthAnchor.constraint(greaterThanOrEqualToConstant: 180).isActive = true
        let filler = NSView()
        filler.setContentHuggingPriority(.init(1), for: .horizontal)
        let row = NSStackView(views: [label, filler, valueLabel, slider])
        row.orientation = .horizontal
        row.spacing = MacTheme.Spacing.s
        let detail = MacDialogs.detailLabel(subtitle, wraps: true)
        let column = NSStackView(views: [row, indented(detail, by: 0)])
        column.orientation = .vertical
        column.alignment = .leading
        column.spacing = 2
        row.widthAnchor.constraint(equalTo: column.widthAnchor).isActive = true
        return column
    }

    /// The chord row, whose detail line is the only place this app can say what the machine did
    /// with the key — a global shortcut that was refused looks exactly like one that works from
    /// everywhere inside the app.
    func chordRow(
        title: String, button: NSButton, detail: NSTextField, monospaced: Bool = true
    ) -> NSView {
        let label = NSTextField(labelWithString: title)
        label.font = MacTheme.Ramp.font(.panelLabel)
        button.bezelStyle = .rounded
        button.setContentHuggingPriority(.required, for: .horizontal)
        let filler = NSView()
        filler.setContentHuggingPriority(.init(1), for: .horizontal)
        let row = NSStackView(views: [label, filler, button])
        row.orientation = .horizontal
        row.spacing = MacTheme.Spacing.s
        detail.font = MacTheme.Ramp.font(monospaced ? .rowDetail : .panelFootnote)
        detail.textColor = MacTheme.Color.secondaryLabel
        detail.lineBreakMode = .byWordWrapping
        detail.maximumNumberOfLines = 0
        detail.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let column = NSStackView(views: [row, detail])
        column.orientation = .vertical
        column.alignment = .leading
        column.spacing = 2
        row.widthAnchor.constraint(equalTo: column.widthAnchor).isActive = true
        detail.widthAnchor.constraint(equalTo: column.widthAnchor).isActive = true
        return column
    }

    func renderSummon() {
        let agent = MacAgent.shared
        loginItemSwitch?.state = agent.loginItem == .off ? .off : .on
        loginItemSwitch?.isEnabled = agent.loginItem != .unavailable
        loginItemButton?.isHidden = agent.loginItem != .needsApproval
        agentState.stringValue = Self.agentLine(agent.loginItem)
        let state = MacSummon.shared.state
        summonButton.title =
            summonRecorder == nil
            ? SummonSettings.chord.display(on: .apple) : Localized.text("Press a chord…")
        summonState.stringValue =
            [state.line(on: .apple), state.detail(on: .apple), MacSummon.shared.caution]
            .compactMap { $0 }.joined(separator: " · ")
    }

    @objc func summonEnabledChanged(_ sender: NSButton) {
        SummonSettings.setEnabled(sender.state == .on)
        MacSummon.shared.refresh()
    }

    /// What a launch looks like from this preference: a registered login item is an app that is
    /// already there at every login, which is the difference between a chord that answers in every
    /// program and one that answers until the next restart.
    static func agentLine(_ item: MacAgent.LoginItem) -> String {
        switch item {
        case .on:
            return Localized.text(
                "Tailscode opens at login and stays in the menu bar with no window, so the chord answers from every program."
            )
        case .needsApproval:
            return Localized.text(
                "Turn Tailscode on in System Settings → General → Login Items, or it will not open at login."
            )
        case .off:
            return Localized.text(
                "Without this, the chord answers only until Tailscode quits or this Mac restarts."
            )
        case .unavailable:
            return Localized.text("This copy cannot register a login item.")
        }
    }

    func agentStateLabel() -> NSTextField {
        agentState.font = MacTheme.Ramp.font(.panelFootnote)
        agentState.textColor = MacTheme.Color.secondaryLabel
        agentState.maximumNumberOfLines = 0
        agentState.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return agentState
    }

    @objc func loginItemChanged(_ sender: NSButton) {
        MacAgent.shared.setEnabled(sender.state == .on)
    }

    @objc func openLoginItems() {
        MacAgent.shared.openLoginItems()
    }

    /// A chord is picked by pressing it. The monitor swallows the press rather than letting it
    /// reach the window, which is what makes recording ⌘-anything possible at all, and the press
    /// is judged before it is kept: a chord that would break another app on this Mac is named and
    /// refused rather than quietly claimed.
    @objc func recordSummonChord() {
        guard summonRecorder == nil else {
            stopRecordingSummon()
            return
        }
        summonRecorder = EventLine.add(.keyDown, ahead: true) { [weak self] event in
            MainThread.call { self?.heardSummonChord(event) }
            return nil
        }
        renderSummon()
    }

    private func heardSummonChord(_ event: NSEvent) {
        if event.keyCode == 53 {
            stopRecordingSummon()
            return
        }
        guard let key = SummonKeys.name(appleKeyCode: UInt32(event.keyCode)) else {
            summonState.stringValue =
                SummonJudge.judge(SummonChord(key: ""), on: .apple).note ?? ""
            NSSound.beep()
            return
        }
        let flags = event.modifierFlags
        let chord = SummonChord(
            control: flags.contains(.control), alt: flags.contains(.option),
            shift: flags.contains(.shift), meta: flags.contains(.command), key: key)
        if case .refused(let reason) = SummonJudge.judge(chord, on: .apple) {
            summonState.stringValue = reason
            NSSound.beep()
            return
        }
        SummonSettings.setChord(chord)
        stopRecordingSummon()
        MacSummon.shared.refresh()
    }

    func stopRecordingSummon() {
        EventLine.remove(summonRecorder)
        summonRecorder = nil
        renderSummon()
    }

    /// A fact with nothing to press: its name, and what it says beneath.
    func infoRow(title: String, detail: String) -> NSView {
        let label = NSTextField(labelWithString: title)
        label.font = MacTheme.Ramp.font(.panelLabel)
        let text = MacDialogs.detailLabel(detail, wraps: true)
        let column = NSStackView(views: [label, text])
        column.orientation = .vertical
        column.alignment = .leading
        column.spacing = 2
        text.widthAnchor.constraint(equalTo: column.widthAnchor).isActive = true
        return column
    }

    func buttonRow(title: String, subtitle: String, button: NSButton) -> NSView {
        let label = NSTextField(labelWithString: title)
        label.font = MacTheme.Ramp.font(.panelLabel)
        button.bezelStyle = .rounded
        button.setContentHuggingPriority(.required, for: .horizontal)
        let filler = NSView()
        filler.setContentHuggingPriority(.init(1), for: .horizontal)
        let row = NSStackView(views: [label, filler, button])
        row.orientation = .horizontal
        row.spacing = MacTheme.Spacing.s
        let detail = MacDialogs.detailLabel(subtitle, wraps: true)
        let column = NSStackView(views: [row, detail])
        column.orientation = .vertical
        column.alignment = .leading
        column.spacing = 2
        row.widthAnchor.constraint(equalTo: column.widthAnchor).isActive = true
        detail.widthAnchor.constraint(equalTo: column.widthAnchor).isActive = true
        return column
    }

    /// The gutter that keeps a changing number from shifting the row it sits in. The value labels
    /// outlive the column they are put in — they are the ones the change handlers write to — so a
    /// floor added on one build has to be taken back before the next one, or every presentation
    /// leaves another copy of it behind on the same label.
    private func floorWidth(_ label: NSTextField, _ width: CGFloat) {
        NSLayoutConstraint.deactivate(label.constraints.filter { $0.firstAttribute == .width })
        label.widthAnchor.constraint(greaterThanOrEqualToConstant: width).isActive = true
    }

    func indented(_ view: NSView, by inset: CGFloat = 20) -> NSView {
        let wrapper = NSStackView(views: [view])
        wrapper.edgeInsets = NSEdgeInsets(top: 0, left: inset, bottom: 0, right: 0)
        return wrapper
    }

    func spacer(_ height: CGFloat) -> NSView {
        let view = NSView()
        view.heightAnchor.constraint(equalToConstant: height).isActive = true
        return view
    }
}
