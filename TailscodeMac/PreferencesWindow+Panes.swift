import AppKit
import CodingAgentKit
import CodingAgentKitApple
import MidgarBoardUI
import MidgarPortal
import MidgarUI
import TailscodeCore
import UserNotifications

extension PreferencesWindow {
    /// One page of Settings: a name and a symbol for the toolbar, and what it holds.
    enum Pane: CaseIterable {
        case general
        case servers
        case appearance
        case icons
        case power
        case conversation
        case ironwit
        case clean
        case yourModel
        case notifications
        #if !TAILSCODE_MAS
            case accounts
        #endif
        case keyboard
        case controller
        case advanced
        case guide

        var title: String {
            switch self {
            case .general: return Localized.text("General")
            case .servers: return Localized.text("Servers")
            case .appearance: return Localized.text("Appearance")
            case .icons: return MarkLookWords.pageTitle
            case .power: return PowerBoard.Words.title
            case .conversation: return Localized.text("Conversation")
            case .ironwit: return NeuralPanelWords.pageTitle
            case .clean: return CleanSetting.title
            case .notifications: return Localized.text("Notifications")
            #if !TAILSCODE_MAS
                case .accounts: return Localized.text("Accounts")
            #endif
            case .keyboard: return Localized.text("Keyboard")
            case .controller: return PadWords.title
            case .yourModel: return YourModelWords.title
            case .advanced: return Localized.text("Advanced")
            case .guide: return FeatureGuide.tab
            }
        }

        var symbol: String {
            switch self {
            case .general: return "gearshape"
            case .servers: return "server.rack"
            case .appearance: return "paintbrush"
            case .icons: return "pawprint"
            case .power: return "flame"
            case .conversation: return "text.bubble"
            case .ironwit: return "brain.head.profile"
            case .clean: return "text.line.last.and.arrowtriangle.forward"
            case .notifications: return "bell"
            #if !TAILSCODE_MAS
                case .accounts: return "person.crop.circle"
            #endif
            case .keyboard: return "keyboard"
            case .controller: return "gamecontroller"
            case .yourModel: return "sparkles"
            case .advanced: return "gearshape.2"
            case .guide: return "questionmark.circle"
            }
        }

        /// Whether the list leaves a breath above it: the machines, how the app looks, how a chat reads, how
        /// the Mac is reached and worked, and the rest.
        var startsGroup: Bool {
            switch self {
            case .appearance, .conversation, .notifications, .advanced: return true
            default: return false
            }
        }

        /// The part of the guide the page's help button opens.
        var area: FeatureArea? {
            switch self {
            case .general, .advanced, .guide: return nil
            case .servers: return .machines
            case .appearance, .icons: return .look
            case .power: return .models
            case .conversation: return .reading
            case .ironwit: return .ironwit
            case .clean: return .clean
            case .notifications: return .notifications
            #if !TAILSCODE_MAS
                case .accounts: return .usage
            #endif
            case .keyboard, .controller: return .keyboard
            case .yourModel: return .yourModel
            }
        }
    }

    /// Settings as the Mac does it: the pages in a list beside the open one, each page a few related
    /// sections, so a preference is found by what it is about and every page's name can be read
    /// whatever the window's width. The pages are made at each presentation, because every row reads
    /// its value from a store as it is built.
    func makeShell(selecting index: Int = 0) -> SettingsShell {
        SettingsShell(
            pages: Pane.allCases.map { pane in
                SettingsShell.Page(
                    title: pane.title, symbol: pane.symbol, startsGroup: pane.startsGroup,
                    controller: LazyPreferencesPane { [weak self] in
                        self?.held(self?.content(of: pane) ?? NSView()) ?? NSView()
                    })
            },
            selecting: index)
    }

    /// A page lays itself out by constraints and the shell sizes it by its frame, so it stands in a
    /// plain view the shell can size, pinned to its edges and under the title bar.
    fileprivate func held(_ page: NSView) -> NSView {
        let container = NSView(frame: NSRect(origin: .zero, size: Self.openSize))
        container.autoresizingMask = [.width, .height]
        page.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(page)
        NSLayoutConstraint.activate([
            page.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            page.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            page.topAnchor.constraint(equalTo: container.safeAreaLayoutGuide.topAnchor),
            page.bottomAnchor.constraint(equalTo: container.bottomAnchor),
        ])
        return container
    }

    private func content(of pane: Pane) -> NSView {
        buildingPane = String(describing: pane)
        defer { buildingPane = nil }
        switch pane {
        case .general: return generalPane()
        case .servers: return serversPane()
        case .appearance: return appearancePane()
        case .icons: return iconsPane()
        case .power: return powerPane()
        case .conversation: return conversationPane()
        case .ironwit: return ironwitPane()
        case .clean: return cleanPane()
        case .notifications: return notificationsPane()
        #if !TAILSCODE_MAS
            case .accounts: return accountsPane()
        #endif
        case .keyboard: return keyboardPane()
        case .controller: return controllerPane()
        case .yourModel: return yourModelPane()
        case .advanced: return advancedPane()
        case .guide: return guidePane()
        }
    }

    /// What every part of the app is for and what it cannot do, on one page.
    private func guidePane() -> NSView {
        let column = newColumn()
        MacGuide.fill(column) { gap(column) }
        return scrolled(column)
    }

    /// The machines this app talks to, as the page Servers was a window of its own beside.
    private func serversPane() -> NSView {
        actions.serversPane() ?? NSView()
    }

    private func iconsPane() -> NSView {
        let column = newColumn()
        AvatarsPane.fill(column) { gap(column) }
        return scrolled(column)
    }

    private func cleanPane() -> NSView {
        let column = newColumn()
        CleanPane.fill(column)
        return scrolled(column)
    }

    /// The one page with something that stays while the rest scrolls: its stage.
    private func powerPane() -> NSView {
        let column = newColumn()
        let pane = PowerPane(into: column) { gap(column) }
        return PowerPaneView(pane, controls: flowing(column))
    }

    private func controllerPane() -> NSView {
        let column = newColumn()
        ControllerPane.fill(column)
        return scrolled(column)
    }

    private func yourModelPane() -> NSView {
        let column = newColumn()
        YourModelPane.fill(column)
        return scrolled(column)
    }

    /// One Settings page, drawn the first time its tab is shown. Eight pages were built to open
    /// the first, and the click that opened the window waited for all of them.
    @MainActor
    final class LazyPreferencesPane: NSViewController {
        private let make: () -> NSView

        init(make: @escaping () -> NSView) {
            self.make = make
            super.init(nibName: nil, bundle: nil)
        }

        @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

        override func loadView() {
            view = make()
        }
    }

    private func newColumn() -> NSStackView {
        let column = NSStackView()
        column.orientation = .vertical
        column.alignment = .leading
        column.spacing = MacTheme.Spacing.m
        column.edgeInsets = NSEdgeInsets(top: 20, left: 24, bottom: 20, right: 24)
        return column
    }

    /// The breath between two sections, and none above the first.
    private func gap(_ column: NSStackView) {
        if !column.arrangedSubviews.isEmpty { column.addArrangedSubview(spacer(MacTheme.Spacing.m)) }
    }

    /// The page as the window can use it: its sections in one column while the window is narrow
    /// and in as many as the width holds once it is wide, inside the scroll view every page has.
    /// Each section folds on its own, so a fold never moves the section beside it.
    private func scrolled(_ column: NSStackView) -> NSView { MacDialogs.scrollColumn(holding: flowing(column)) }

    private func flowing(_ column: NSStackView) -> SettingsColumnsView {
        let sections = SettingsColumnsView.sections(of: column, folding: buildingPane)
        let flow = SettingsColumnsView(sections: sections)
        objc_setAssociatedObject(flow, &PreferencesWindow.pageKey, column, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        return flow
    }

    nonisolated(unsafe) private static var pageKey: UInt8 = 0

    private func generalPane() -> NSView {
        let column = newColumn()
        addMidgarEntry(to: column)
        gap(column)
        if ServerDirectory.shared.isDemoMode {
            column.addArrangedSubview(MacDialogs.sectionHeader(Localized.text("Demo")))
            let leave = NSButton(
                title: Localized.text("Leave"), target: self, action: #selector(leaveDemo))
            column.addArrangedSubview(
                buttonRow(
                    title: Localized.text("Demo world"),
                    subtitle: Localized.text(
                        "Scripted servers with no tailnet — leave to set up a real one"),
                    button: leave))
            gap(column)
        }

        #if TAILSCODE_MAS
            column.addArrangedSubview(MacDialogs.sectionHeader(Localized.text("Tailscale")))
            let token = NSButton(
                title: Localized.text("Change"), target: self, action: #selector(editTailnetToken))
            column.addArrangedSubview(
                buttonRow(
                    title: Localized.text("API access token"),
                    subtitle: MacTailnetCredentials.key.settingsValue,
                    button: token))
            gap(column)
        #endif

        column.addArrangedSubview(MacDialogs.sectionHeader(Localized.text("About")))
        column.addArrangedSubview(
            infoRow(title: MidgarSettingsRow.version().title, detail: Self.versionLine))
        let updates = NSButton(
            title: Localized.text("Open"), target: self, action: #selector(openUpdates))
        column.addArrangedSubview(
            buttonRow(
                title: Localized.text("Update Center"),
                subtitle: Localized.text(
                    "This app and every server it talks to: what each runs and what it could run"),
                button: updates))
        #if TAILSCODE_MAS
            let pro = NSButton(
                title: Localized.text("Tailscode Pro…"), target: self, action: #selector(openPro))
            column.addArrangedSubview(
                buttonRow(
                    title: Localized.text("Tailscode Pro"),
                    subtitle: ProAccess.shared.isPro
                        ? ProPlans.rowDetail(ProAccess.shared.standing) ?? ProOffer.ownedDetail
                        : ProAccess.shared.proWeekDaysUsed.map(ProWeek.progressText(used:)) ?? ProOffer.summary,
                    button: pro))
            if CloudDesk.shared.isOffered {
                let cloud = NSButton(
                    title: Localized.text("Open…"), target: self, action: #selector(openCloudPictures))
                column.addArrangedSubview(
                    buttonRow(
                        title: CloudWords.balanceTitle,
                        subtitle: CloudDesk.shared.standing.map(CloudWords.left) ?? CloudWords.paintedBy, button: cloud))
            }
            let usage = NSButton(
                title: Localized.text("Open…"), target: self, action: #selector(openUsageCounts))
            column.addArrangedSubview(
                buttonRow(
                    title: MidgarUsageCounts.title,
                    subtitle: Localized.text(
                        "Anonymous counts of what is used, and crash reports, with nothing that identifies you or your code"),
                    button: usage))
        #endif
        return scrolled(column)
    }

    /// The doorway into the Midgar portal, the first thing in the first page, as wide as the page's other rows and a
    /// fixed 116 points tall, and under it the ways to the bug board and to rating the app, in a copy that has them.
    private func addMidgarEntry(to column: NSStackView) {
        let entry = MidgarEntryView(config: TailscodeMidgar.shared.portalConfig)
        column.addArrangedSubview(entry)
        entry.heightAnchor.constraint(equalToConstant: MidgarEntryView.preferredHeight).isActive = true
        if MidgarBugBoard.model != nil { column.addArrangedSubview(MidgarFeedbackView(appStoreID: MacStoreDoors.appID)) }
    }

    private static var versionLine: String {
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String
        return build.map { "\(MacCLI.version) (\($0))" } ?? MacCLI.version
    }

    /// Everything that decides how a turn's work is told and drawn, on one page.
    private func ironwitPane() -> NSView {
        let column = newColumn()
        column.addArrangedSubview(MacDialogs.sectionHeader(NeuralPanelWords.readingTitle))
        column.addArrangedSubview(
            popUpRow(
                title: ActivityStyleSetting.title,
                subtitle: MacBrain.isAvailable
                    ? ActivityStyleSetting.explanation
                    : Localized.text(
                        "This Mac cannot draw the head, so every turn stays as flat lines."),
                options: ActivityStyle.allCases.map(\.title),
                selected: ActivityStyle.allCases.firstIndex(of: ActivityStyleSetting.current) ?? 0,
                action: #selector(activityStyleChanged)))
        column.addArrangedSubview(
            switchRow(
                title: NeuralGistWords.settingTitle, subtitle: NeuralGistWords.settingSubtitle,
                value: NeuralGistSetting.isOn, action: #selector(gistChanged)))
        column.addArrangedSubview(
            popUpRow(
                title: NeuralListStart.title, subtitle: NeuralListStart.explanation,
                options: NeuralListStart.Choice.allCases.map(\.title),
                selected: NeuralListStart.Choice.allCases.firstIndex(of: NeuralListStart.current) ?? 0,
                action: #selector(listStartChanged)))
        gap(column)
        let panels = IronwitSettingsView()
        column.addArrangedSubview(panels)
        return scrolled(column)
    }

    private func appearancePane() -> NSView {
        let column = newColumn()
        column.addArrangedSubview(MacDialogs.sectionHeader(Localized.text("Appearance")))
        column.addArrangedSubview(themeRow())
        column.addArrangedSubview(
            popUpRow(
                title: Localized.text("Light or dark"),
                subtitle: Localized.text("Which of the theme's two faces it wears"),
                options: ThemeAppearance.allCases.map(\.title),
                selected: ThemeAppearance.allCases.firstIndex(of: ThemeSelection.appearance) ?? 0,
                action: #selector(appearanceChanged)))
        column.addArrangedSubview(
            popUpRow(
                title: ChatDensitySetting.title,
                subtitle: ChatDensitySetting.explanation,
                options: ChatDensity.allCases.map(\.title),
                selected: ChatDensity.allCases.firstIndex(of: ChatDensitySetting.current) ?? 0,
                action: #selector(chatDensityChanged)))

        gap(column)
        addColosseum(to: column)

        gap(column)
        column.addArrangedSubview(MacDialogs.sectionHeader(Localized.text("Usage meters")))
        column.addArrangedSubview(QuotaUnitRows(onChange: { [weak self] in self?.onTranscriptChanged() }))
        column.addArrangedSubview(
            popUpRow(
                title: Localized.text("Meter theme"),
                subtitle: Localized.text(
                    "The colours the usage bars, rings and gauges wear. Hetero walks the spectrum from violet to magenta; every Tailscode theme walks its own colours from accent to danger. Muted colors turns the chroma down for a board read all day."),
                options: UsageMeterTheme.all.map(\.name),
                selected: UsageMeterTheme.all.firstIndex(of: QuotaBoardStore.current.meterTheme) ?? 0,
                action: #selector(usageMeterThemeChanged)))
        column.addArrangedSubview(
            switchRow(
                title: Localized.text("Muted colors"),
                subtitle: Localized.text(
                    "The meters walk at a fraction of their colour, so a board read all day does not glare"),
                value: QuotaBoardStore.current.calmColors,
                action: #selector(usageMeterMutedChanged)))

        gap(column)
        column.addArrangedSubview(chatListPane())

        gap(column)
        let type = TypeSettingsView()
        typeSection = type
        column.addArrangedSubview(type)

        gap(column)
        column.addArrangedSubview(MacDialogs.sectionHeader(Localized.text("Layout")))
        column.addArrangedSubview(
            switchRow(
                title: Localized.text("Chat list"),
                subtitle: Localized.text(
                    "The conversations beside the one you are in; drag its edge to size it, and the size is remembered"),
                value: actions.isSidebarShown(), action: #selector(sidebarShownChanged)))
        #if !TAILSCODE_MAS
            column.addArrangedSubview(
                switchRow(
                    title: Localized.text("Terminal"),
                    subtitle: Localized.text(
                        "A shell under the conversation, in the project the chat is working in"),
                    value: actions.isTerminalShown(), action: #selector(terminalShownChanged)))
        #endif
        return scrolled(column)
    }

    private func conversationPane() -> NSView {
        let column = newColumn()
        column.addArrangedSubview(MacDialogs.sectionHeader(Localized.text("Prompt box")))
        column.addArrangedSubview(
            switchRow(
                title: Localized.text("Return sends the message"),
                subtitle: Localized.text("Shift+Return writes a new line either way"),
                value: sendOnReturn, action: #selector(sendOnReturnChanged)))
        column.addArrangedSubview(
            switchRow(
                title: Localized.text("Vim mode"),
                subtitle: Localized.text(
                    "Normal, visual and visual-line: motions, operators, text objects, registers, undo"),
                value: vimComposer, action: #selector(vimChanged)))
        column.addArrangedSubview(
            stepperRow(
                title: Localized.text("Grows to (lines)"),
                subtitle: Localized.text("Starts one line tall; scrolls past this height"),
                value: composerLines, lower: 1, upper: 20, step: 1, valueLabel: linesLabel,
                action: #selector(linesChanged)))
        column.addArrangedSubview(
            switchRow(
                title: ModelNaming.title, subtitle: ModelNaming.explanation,
                value: ModelNaming.namesAgent, action: #selector(modelNamingChanged)))

        gap(column)
        column.addArrangedSubview(MacDialogs.sectionHeader(DictationReading.settingsTitle))
        column.addArrangedSubview(dictationLanguageRow())
        column.addArrangedSubview(dictationEarsRow())
        column.addArrangedSubview(
            switchRow(
                title: DictationReading.liveWordsTitle, subtitle: DictationReading.liveWordsFooter,
                value: DictationPreferences.showsWordsLive, action: #selector(dictationLiveWordsChanged)))
        column.addArrangedSubview(
            switchRow(
                title: DictationReading.chatWordsTitle, subtitle: DictationReading.chatWordsFooter,
                value: DictationPreferences.usesChatWords, action: #selector(dictationChatWordsChanged)))
        column.addArrangedSubview(
            MacDialogs.detailLabel(
                DictationReading.settingsFooter(
                    device: "Mac", chord: ComposerView.dictationChordWords, surface: .pointer), wraps: true))

        gap(column)
        column.addArrangedSubview(MacDialogs.sectionHeader(Localized.text("Transcript")))
        column.addArrangedSubview(
            switchRow(
                title: Localized.text("Compact agent steps"),
                subtitle: Localized.text(
                    "Thinking and tool calls between prompts fold to one line you can open"),
                value: compactTools, action: #selector(compactChanged)))
        column.addArrangedSubview(
            switchRow(
                title: ResponseStatsSetting.title,
                subtitle: ResponseStatsSetting.explanation,
                value: ResponseStatsSetting.isEnabled, action: #selector(responseStatsChanged)))
        let currencies = MoneySetting.choices
        column.addArrangedSubview(
            popUpRow(
                title: MoneySetting.title, subtitle: MoneySetting.explanation,
                options: [MoneySetting.automatic(MoneySetting.regional)] + currencies.map(MoneySetting.label),
                selected: MoneySetting.chosen.flatMap { currencies.firstIndex(of: $0) }.map { $0 + 1 } ?? 0,
                action: #selector(currencyChanged)))
        column.addArrangedSubview(
            switchRow(
                title: LinkEmbedsSetting.title,
                subtitle: LinkEmbedsSetting.explanation,
                value: LinkEmbedsSetting.isEnabled, action: #selector(linkEmbedsChanged)))
        column.addArrangedSubview(
            switchRow(
                title: AutoResumeSetting.title,
                subtitle: AutoResumeSetting.explanation,
                value: AutoResumeSetting.isEnabled, action: #selector(autoResumeChanged)))
        column.addArrangedSubview(
            stepperRow(
                title: Localized.text("Rows kept on screen"),
                subtitle: Localized.text(
                    "Older rows wait behind one button — this keeps a huge chat fast"),
                value: transcriptWindow, lower: 50, upper: 5000, step: 50,
                valueLabel: windowLabel, action: #selector(windowChanged)))
        return scrolled(column)
    }

    private func notificationsPane() -> NSView {
        let column = newColumn()
        column.addArrangedSubview(MacDialogs.sectionHeader(Localized.text("Notifications")))
        noticeSummary.font = MacTheme.Ramp.font(.panelLabel)
        noticeSummary.textColor = .secondaryLabelColor
        column.addArrangedSubview(noticeSummary)
        permissionButton.title = Localized.text("Open System Settings…")
        permissionButton.target = self
        permissionButton.action = #selector(openNotificationSettings)
        column.addArrangedSubview(
            chordRow(
                title: Localized.text("Allowed by macOS"), button: permissionButton,
                detail: permissionState, monospaced: false))
        renderNotificationPermission()
        let rules = MacNotifier.rules
        column.addArrangedSubview(
            popUpRow(
                title: NoticeRulesWords.finishTitle, subtitle: NoticeRulesWords.groupDescription,
                options: NoticeRules.Finish.allCases.map(NoticeRulesWords.title),
                selected: NoticeRules.Finish.allCases.firstIndex(of: rules.finish) ?? 0,
                action: #selector(noticeFinishChanged)))
        column.addArrangedSubview(
            popUpRow(
                title: NoticeRulesWords.minimumTitle, subtitle: NoticeRulesWords.minimumSubtitle,
                options: NoticeRules.minimumChoices.map(NoticeRulesWords.minimum),
                selected: NoticeRules.minimumChoices.firstIndex(of: rules.minimumWork) ?? 0,
                action: #selector(noticeMinimumChanged)))
        column.addArrangedSubview(
            switchRow(
                title: NoticeRulesWords.needsYouTitle,
                subtitle: NoticeRulesWords.needsYouSubtitle,
                value: rules.needsYou, action: #selector(notifyNeedsChanged)))
        column.addArrangedSubview(
            switchRow(
                title: Localized.text("Running low"),
                subtitle: Localized.text(
                    "A usage window is on course to run out before it resets. Account-wide windows only, once per window"),
                value: MacNotifier.notifyRunningLow, action: #selector(notifyRunningLowChanged)))
        column.addArrangedSubview(
            switchRow(
                title: NoticeRulesWords.studioTitle, subtitle: NoticeRulesWords.studioSubtitle,
                value: rules.studio, action: #selector(notifyStudioChanged)))
        let test = NSButton(
            title: Localized.text("Test"), target: self, action: #selector(sendTestNotification))
        column.addArrangedSubview(
            buttonRow(
                title: Localized.text("Prove the path"),
                subtitle: Localized.text("Sends one notification two seconds from now"),
                button: test))

        gap(column)
        column.addArrangedSubview(MacDialogs.sectionHeader(Localized.text("Your phone")))
        column.addArrangedSubview(
            switchRow(
                title: NoticeRulesWords.deskReportsTitle,
                subtitle: NoticeRulesWords.deskReportsSubtitle,
                value: MacDeskSense.enabled, action: #selector(deskReportsChanged)))
        deskState.font = MacTheme.Ramp.font(.panelFootnote)
        deskState.textColor = MacTheme.Color.secondaryLabel
        column.addArrangedSubview(deskState)
        renderDeskState()

        gap(column)
        column.addArrangedSubview(MacDialogs.sectionHeader(NoticeRulesWords.mutedTitle))
        column.addArrangedSubview(
            MacDialogs.detailLabel(NoticeRulesWords.mutedFooter, wraps: true))
        mutedChats.orientation = .vertical
        mutedChats.alignment = .leading
        mutedChats.spacing = MacTheme.Spacing.s
        column.addArrangedSubview(mutedChats)
        renderNotices()

        gap(column)
        column.addArrangedSubview(MacDialogs.sectionHeader(Localized.text("Haptics")))
        column.addArrangedSubview(
            switchRow(
                title: Localized.text("Cues you feel"),
                subtitle: Localized.text(
                    "The trackpad reports the wait — sent, a step landing, needs you, finished — while a hand is on it"),
                value: MacHaptics.isEnabled, action: #selector(hapticsEnabledChanged)))
        column.addArrangedSubview(
            sliderRow(
                title: Localized.text("Strength"),
                subtitle: Localized.text(
                    "Softer settings drop a cue's reinforcement before they drop the cue; drag to feel each stop"),
                value: MacHaptics.strength, valueLabel: hapticLabel,
                action: #selector(hapticStrengthChanged)))
        return scrolled(column)
    }

    #if !TAILSCODE_MAS
        /// The accounts this copy keeps. One from the App Store keeps none, so it has no such page.
        private func accountsPane() -> NSView {
            let column = newColumn()
            gap(column)
            column.addArrangedSubview(MacDialogs.sectionHeader(WatchAccounts.heading))
            column.addArrangedSubview(
                MacDialogs.detailLabel(WatchAccounts.description, wraps: true))
            watchAccounts.orientation = .vertical
            watchAccounts.alignment = .leading
            watchAccounts.spacing = MacTheme.Spacing.s
            column.addArrangedSubview(watchAccounts)
            renderWatchAccounts()

            gap(column)
            column.addArrangedSubview(MacDialogs.sectionHeader(Localized.text("Usage")))
            column.addArrangedSubview(
                MacDialogs.detailLabel(
                    Localized.text(
                        "The full quota picture lives at the foot of the chat list; the Ollama Cloud and DeepSeek keys are the account facts this machine keeps."),
                    wraps: true))
            deepseekRow.orientation = .vertical
            deepseekRow.alignment = .leading
            deepseekRow.spacing = MacTheme.Spacing.s
            column.addArrangedSubview(deepseekRow)
            renderDeepSeek()
            ollamaRow.orientation = .vertical
            ollamaRow.alignment = .leading
            ollamaRow.spacing = MacTheme.Spacing.s
            column.addArrangedSubview(ollamaRow)
            renderOllama()
            return scrolled(column)
        }
    #endif

    private func keyboardPane() -> NSView {
        let column = newColumn()
        column.addArrangedSubview(MacDialogs.sectionHeader(Localized.text("Keyboard")))
        column.addArrangedSubview(capsRow())
        let cheatsheet = NSButton(
            title: Localized.text("Show"), target: self, action: #selector(showCheatsheet))
        column.addArrangedSubview(
            buttonRow(
                title: Localized.text("Shortcut cheatsheet"),
                subtitle: Localized.text("Every shortcut, as it is bound right now"),
                button: cheatsheet))
        let edit = NSButton(
            title: Localized.text("Edit"), target: self, action: #selector(editShortcuts))
        column.addArrangedSubview(
            buttonRow(
                title: Localized.text("Shortcuts file"), subtitle: ShortcutSet.configURL.path,
                button: edit))
        let reload = NSButton(
            title: Localized.text("Reload"), target: self, action: #selector(reloadShortcuts))
        column.addArrangedSubview(
            buttonRow(
                title: Localized.text("Apply changes from the file"),
                subtitle: Localized.text(
                    "Unknown keys and conflicts are reported rather than guessed at"),
                button: reload))

        gap(column)
        addShortcutsSection(to: column)

        gap(column)
        column.addArrangedSubview(
            MacDialogs.sectionHeader(Localized.text("Ask from anywhere")))
        column.addArrangedSubview(
            switchRow(
                title: Localized.text("Summon with a chord"),
                subtitle: Localized.text(
                    "One chord, pressed in any app on this Mac, opens the question box"),
                value: SummonSettings.isEnabled, action: #selector(summonEnabledChanged)))
        summonButton.target = self
        summonButton.action = #selector(recordSummonChord)
        column.addArrangedSubview(
            chordRow(title: Localized.text("Chord"), button: summonButton, detail: summonState))
        let ready = SettingsRow.toggle(
            Localized.text("Stay ready in the menu bar"), target: self, action: #selector(loginItemChanged))
        loginItemSwitch = ready
        let approve = NSButton(
            title: Localized.text("Open Login Items…"), target: self,
            action: #selector(openLoginItems))
        approve.bezelStyle = .rounded
        loginItemButton = approve
        agentState.font = MacTheme.Ramp.font(.panelFootnote)
        agentState.textColor = MacTheme.Color.secondaryLabel
        column.addArrangedSubview(
            SettingsRow.make(
                title: SettingsRow.heading(Localized.text("Stay ready in the menu bar")), detail: agentState,
                trailing: [approve, ready]))
        renderSummon()
        return scrolled(column)
    }

    private func advancedPane() -> NSView {
        let column = newColumn()
        column.addArrangedSubview(MacDialogs.sectionHeader(Localized.text("Diagnostics")))
        let copyFlight = NSButton(
            title: Localized.text("Copy"), target: self, action: #selector(copyDiagnostics))
        column.addArrangedSubview(
            buttonRow(
                title: Localized.text("Copy diagnostics"), subtitle: FlightRing.defaultURL().path,
                button: copyFlight))
        let reveal = NSButton(
            title: Localized.text("Show in Finder"), target: self, action: #selector(revealLogs))
        column.addArrangedSubview(
            buttonRow(
                title: Localized.text("Logs"),
                subtitle: Localized.text("The flight recorder and the app's own log, for a bug report"),
                button: reveal))

        gap(column)
        column.addArrangedSubview(MacDialogs.sectionHeader(Localized.text("Storage")))
        cacheButton.title = Localized.text("Clear")
        cacheButton.target = self
        cacheButton.action = #selector(clearPictureCache)
        column.addArrangedSubview(
            chordRow(
                title: Localized.text("Cached pictures"), button: cacheButton, detail: cacheState,
                monospaced: false))
        renderCacheState()

        gap(column)
        column.addArrangedSubview(MacDialogs.sectionHeader(Localized.text("Alpha")))
        column.addArrangedSubview(
            switchRow(
                title: Localized.text("Presence orb"),
                subtitle: Localized.text(
                    "A GPU-rendered creature at the foot of the chat list, breathing what every conversation is doing; may cost battery"),
                value: PresenceOrbSetting.isEnabled, action: #selector(presenceOrbChanged)))
        return scrolled(column)
    }
}
