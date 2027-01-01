import AppKit
import CodingAgentKitApple
import MidgarCore
import ObjectiveC
import TailscodeCore

/// The Your model page of Settings, for somebody who has never heard of one: who writes for them now and the one
/// thing to press, what that is worth shown on a real turn, and the choices under it. Who could write is one
/// pop-up grouped by machine, as a Mac lists a choice. Every rule and every word is Core's (`YourModelRoom`);
/// this draws a reading and calls back.
@MainActor
final class YourModelPane: NSObject {
    private static var key: UInt8 = 0

    private let room = YourModelRoom(device: .mac, without: YourModelPane.withoutSystem)
    private let hero = YourModelHeroView()
    private let show = YourModelShowView()
    private var toggles: [YourModelUse: (toggle: NSSwitch, row: NSView)] = [:]
    private let writersPopUp = NSPopUpButton(frame: .zero, pullsDown: false)
    private let writersCount = MacDialogs.detailLabel("", wraps: true)
    private let spinner = NSProgressIndicator()
    private let suggestTitle = SettingsRow.heading("")
    private let suggestButton = NSButton(title: "", target: nil, action: nil)
    private lazy var suggestRow = SettingsRow.make(
        title: suggestTitle, detail: MacDialogs.detailLabel(YourModelWords.suggestBody, wraps: true), trailing: [suggestButton])
    private let placesColumn = FillingStack()
    private let aboutTitle = SettingsRow.heading("")
    private let aboutDetail = MacDialogs.detailLabel("", wraps: true)
    private let speedDetail = MacDialogs.detailLabel(YourModelPageWords.speedBody, wraps: true)
    private let speedButton = NSButton(title: YourModelPageWords.speedAction, target: nil, action: nil)
    private let carryDetail = MacDialogs.detailLabel("", wraps: true)
    private let carryButton = NSButton(title: YourModelWords.carry, target: nil, action: nil)
    private var curious: [NSView] = []
    private var listed: [String?] = []
    private var drawn: YourModelRoom.Reading?
    private nonisolated(unsafe) var observer: (any NSObjectProtocol)?

    private static var withoutSystem: BuiltInModel {
        if #available(macOS 26.0, *) { return .none }
        #if arch(arm64)
            return .needsUpdate
        #else
            return .none
        #endif
    }

    /// Fills `column` with the page and ties this pane's life to it.
    /// - Returns: what lands `staged` on the page the way a reading does, once it stands.
    @discardableResult
    static func fill(_ column: NSStackView, staged: YourModelRoom.Reading? = nil) -> @MainActor () -> Void {
        let pane = YourModelPane()
        objc_setAssociatedObject(column, &key, pane, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        pane.build(into: column)
        if let staged { return { [weak pane] in pane?.draw(staged) } }
        pane.open()
        return {}
    }

    private func open() {
        room.onChange = { [weak self] reading in
            DispatchQueue.main.async { [weak self] in self?.draw(reading) }
        }
        observer = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.room.again() } }
        draw(room.reading)
        room.look(StudioPlatform.modelPlaces(), profiles: ServerDirectory.shared.servers)
    }

    deinit { observer.map(NotificationCenter.default.removeObserver) }

    private func build(into column: NSStackView) {
        func wide(_ view: NSView) {
            view.identifier = SettingsColumnsView.stretchID
            column.addArrangedSubview(view)
        }
        func section(_ title: String) {
            column.addArrangedSubview(spacer(MacTheme.Spacing.m))
            column.addArrangedSubview(MacDialogs.sectionHeader(title))
        }
        column.addArrangedSubview(MacDialogs.sectionHeader(YourModelWords.title))
        hero.onPress = { [weak self] in self?.press($0) }
        wide(hero)

        section(YourModelPageWords.showTitle)
        show.onAgain = { [weak self] in self?.room.tellAgain() }
        wide(show)

        section(YourModelPageWords.usesTitle)
        for (index, use) in YourModelUse.allCases.enumerated() {
            let toggle = SettingsRow.toggle(use.title, isOn: use.isOn, target: self, action: #selector(useChanged))
            toggle.tag = index
            let row = SettingsRow.make(title: use.title, detail: use.body, trailing: [toggle])
            toggles[use] = (toggle, row)
            column.addArrangedSubview(row)
        }

        section(YourModelPageWords.placesTitle)
        placesColumn.spacing = MacTheme.Spacing.m
        wide(placesColumn)

        section(YourModelPageWords.chooseTitle)
        wide(MacDialogs.detailLabel(YourModelPageWords.chooseBody, wraps: true))
        target(suggestButton, #selector(useSuggested))
        suggestButton.lineBreakMode = .byTruncatingTail
        suggestButton.widthAnchor.constraint(lessThanOrEqualToConstant: SettingsRow.widestPopUp).isActive = true
        suggestRow.isHidden = true
        column.addArrangedSubview(suggestRow)
        writersPopUp.target = self
        writersPopUp.action = #selector(pickedWriter)
        writersPopUp.autoenablesItems = false
        writersPopUp.setAccessibilityLabel(YourModelPageWords.chooseTitle)
        writersPopUp.widthAnchor.constraint(lessThanOrEqualToConstant: 320).isActive = true
        column.addArrangedSubview(writersPopUp)
        wide(writersCount)
        let look = NSButton(title: YourModelWords.lookAgain, target: self, action: #selector(lookAgain))
        let other = NSButton(title: YourModelPageWords.openSetup, target: self, action: #selector(openSetup))
        for button in [look, other] { button.bezelStyle = .rounded }
        spinner.style = .spinning
        spinner.controlSize = .small
        spinner.isDisplayedWhenStopped = false
        let buttons = NSStackView(views: [look, other, spinner])
        buttons.spacing = MacTheme.Spacing.s
        column.addArrangedSubview(buttons)

        section(YourModelPageWords.curiousTitle)
        target(speedButton, #selector(measure))
        target(carryButton, #selector(carry))
        curious = [
            SettingsRow.make(title: aboutTitle, detail: aboutDetail),
            SettingsRow.make(title: SettingsRow.heading(YourModelPageWords.speedTitle), detail: speedDetail, trailing: [speedButton]),
            SettingsRow.make(title: SettingsRow.heading(YourModelWords.agentsTitle), detail: carryDetail, trailing: [carryButton]),
        ]
        curious.forEach(column.addArrangedSubview)
    }

    private func press(_ action: YourModelPage.Action) {
        guard !room.press(action) else { return }
        guard action == .openSettings else { return openSetup() }
        if let url = URL(string: "x-apple.systempreferences:com.apple.Siri-Settings.extension") { NSWorkspace.shared.open(url) }
    }

    private func draw(_ next: YourModelRoom.Reading) {
        let last = drawn
        drawn = next
        if last?.page != next.page { hero.draw(next.page) }
        if last?.page.places != next.page.places { drawPlaces(next.page.places) }
        if last?.show != next.show { show.draw(next.show) }
        drawUses(next)
        if last?.groups != next.groups { drawWriters(next.groups) }
        suggestRow.isHidden = next.suggestion == nil
        if let suggestion = next.suggestion {
            suggestTitle.stringValue = YourModelWords.suggestTitle(suggestion)
            suggestButton.title = YourModelWords.suggestAction(suggestion)
        }
        writersCount.stringValue = next.isLooking ? YourModelWords.looking : next.found
        if next.isLooking { spinner.startAnimation(nil) } else { spinner.stopAnimation(nil) }
        drawCurious(next)
    }

    private func drawUses(_ next: YourModelRoom.Reading) {
        for (use, held) in toggles {
            held.toggle.state = use.isOn ? .on : .off
            held.row.isHidden = !next.uses.contains(use)
        }
    }

    private func drawPlaces(_ next: [YourModelPage.Place]) {
        placesColumn.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for place in next {
            let glyph = NSImageView(image: NSImage(systemSymbolName: Self.symbol(place.kind), accessibilityDescription: nil) ?? NSImage())
            glyph.symbolConfiguration = .init(textStyle: .title3)
            glyph.contentTintColor = place.isThis ? MacTheme.Color.accent : MacTheme.Color.secondaryLabel
            glyph.widthAnchor.constraint(equalToConstant: 28).isActive = true
            let here = MacDialogs.detailLabel(place.isThis ? YourModelPageWords.thisOne : "")
            here.textColor = MacTheme.Color.accent
            let words = SettingsRow.make(title: place.title, detail: place.detail, trailing: place.isThis ? [here] : [])
            let row = NSStackView(views: [glyph, words])
            row.alignment = .centerY
            row.distribution = .fill
            row.spacing = MacTheme.Spacing.m
            placesColumn.addArrangedSubview(row)
        }
    }

    private func drawWriters(_ groups: [YourModelRoom.Group]) {
        writersPopUp.removeAllItems()
        listed = []
        writersPopUp.isHidden = groups.isEmpty
        let menu = writersPopUp.menu ?? NSMenu()
        var chosen: NSMenuItem?
        for group in groups {
            let heading = NSMenuItem(title: group.title, action: nil, keyEquivalent: "")
            heading.isEnabled = false
            menu.addItem(heading)
            listed.append(nil)
            for writer in group.writers {
                let item = NSMenuItem(title: writer.title, action: nil, keyEquivalent: "")
                item.indentationLevel = 1
                item.subtitle = writer.detail
                menu.addItem(item)
                listed.append(writer.id)
                if writer.isChosen { chosen = item }
            }
        }
        if chosen == nil, !groups.isEmpty {
            let nobody = NSMenuItem(title: YourModelPageWords.chooseTitle, action: nil, keyEquivalent: "")
            nobody.isEnabled = false
            menu.insertItem(nobody, at: 0)
            listed.insert(nil, at: 0)
            chosen = nobody
        }
        if let chosen { writersPopUp.select(chosen) }
    }

    private func drawCurious(_ next: YourModelRoom.Reading) {
        curious.forEach { $0.isHidden = next.filed == nil }
        guard let filed = next.filed else { return }
        aboutTitle.stringValue = filed.label ?? filed.model
        aboutDetail.stringValue = [next.about, YourModelWords.privacy(filed)].compactMap(\.self).joined(separator: "\n")
        speedButton.isEnabled = true
        switch next.speed {
        case .idle: speedDetail.stringValue = YourModelPageWords.speedBody
        case .asking(let text):
            speedButton.isEnabled = false
            speedDetail.stringValue = text.isEmpty ? "…" : "“\(text)”"
        case .told(let line, let text): speedDetail.stringValue = line + "\n“\(text)”"
        case .failed(let reason): speedDetail.stringValue = YourModelWords.provingFailed(reason)
        }
        carryDetail.stringValue = next.carry?.body ?? ""
        carryButton.isHidden = next.carry?.isCarried ?? true
    }

    private static func symbol(_ kind: YourModelPage.Place.Kind) -> String {
        switch kind {
        case .iPhone: "iphone"
        case .iPad: "ipad"
        case .mac: "laptopcomputer"
        case .linux: "desktopcomputer"
        case .older: "iphone.gen1"
        }
    }

    @objc private func useChanged(_ sender: NSSwitch) {
        guard YourModelUse.allCases.indices.contains(sender.tag) else { return }
        room.set(YourModelUse.allCases[sender.tag], sender.state == .on)
    }

    @objc private func pickedWriter() {
        let index = writersPopUp.indexOfSelectedItem
        guard listed.indices.contains(index), let id = listed[index] else { return }
        room.choose(id)
    }

    @objc private func useSuggested() { room.useSuggestion() }
    @objc private func lookAgain() { room.press(.look) }
    @objc private func measure() { room.measure() }

    @objc private func openSetup() {
        guard let window = hero.window else { return }
        YourModelSetupSheet.present(on: window)
    }

    @objc private func carry() {
        if let why = room.carry() { carryDetail.stringValue = why }
    }

    private func target(_ button: NSButton, _ action: Selector) {
        button.target = self
        button.action = action
        button.bezelStyle = .rounded
    }

    private func spacer(_ height: CGFloat) -> NSView {
        let view = NSView()
        view.heightAnchor.constraint(equalToConstant: height).isActive = true
        return view
    }
}
