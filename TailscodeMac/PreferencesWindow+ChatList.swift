import AppKit
import CodingAgentKit
import TailscodeCore

extension PreferencesWindow {
    /// The Chat list section of Appearance: how much a row says, how Recent is filed, the views,
    /// the two behaviours and the way back. The list behind this window is drawn again on every
    /// change, so it is the preview. Every row reads the store as it is made and the section is
    /// made again whenever the store moves, so a preset picked from the funnel is never shown
    /// stale here.
    func chatListPane() -> NSView {
        let section = NSStackView()
        section.orientation = .vertical
        section.alignment = .leading
        section.spacing = MacTheme.Spacing.s
        chatListSection = section
        fillChatList(section)
        return section
    }

    func fillChatList(_ section: NSStackView) {
        section.arrangedSubviews.forEach { $0.removeFromSuperview() }
        let settings = ChatListSettingsStore.current
        let rows: [NSView] = [
            MacDialogs.sectionHeader(ChatListSettingsWords.groupTitle),
            popUpRow(
                title: ChatListSettingsWords.rowsTitle,
                subtitle: "\(settings.preset.explanation) \(ChatListSettingsWords.rowsFooter)",
                options: ChatRowPreset.allCases.map(\.title),
                selected: ChatRowPreset.allCases.firstIndex(of: settings.preset) ?? 0,
                action: #selector(chatRowPresetChanged)),
            popUpRow(
                title: ChatListSettingsWords.recentTitle, subtitle: ChatListSettingsWords.recentExplanation,
                options: ChatRecentOrder.allCases.map(\.title),
                selected: ChatRecentOrder.allCases.firstIndex(of: settings.recentOrder) ?? 0,
                action: #selector(recentOrderChanged)),
            switchRow(
                title: ChatListSettingsWords.landmarksTitle, subtitle: ChatListSettingsWords.landmarksExplanation,
                value: settings.landmarks, action: #selector(landmarksChanged)),
            buttonRow(
                title: ChatListSettingsWords.viewsTitle,
                subtitle: ChatListSettingsWords.viewsCount(settings.views.count),
                button: NSButton(
                    title: Localized.text("Manage Views…"), target: self, action: #selector(manageViewsPressed))),
            switchRow(
                title: ChatListSettingsWords.keepFilterTitle, subtitle: ChatListSettingsWords.keepFilterExplanation,
                value: settings.keepFilterWhileReading, action: #selector(keepFilterChanged)),
            switchRow(
                title: ChatListSettingsWords.hoverTitle, subtitle: ChatListSettingsWords.hoverExplanation,
                value: settings.hoverActions, action: #selector(hoverActionsChanged)),
            buttonRow(
                title: ChatListSettingsWords.resetTitle, subtitle: ChatListSettingsWords.resetMessage,
                button: NSButton(title: Localized.text("Reset…"), target: self, action: #selector(resetChatListPressed))),
        ]
        for row in rows {
            section.addArrangedSubview(row)
            if row is NSStackView { row.widthAnchor.constraint(equalTo: section.widthAnchor).isActive = true }
        }
    }

    @objc func chatRowPresetChanged(_ sender: NSPopUpButton) {
        let preset = ChatRowPreset.allCases[sender.indexOfSelectedItem]
        ChatListSettingsStore.update { $0.preset = preset }
    }

    @objc func recentOrderChanged(_ sender: NSPopUpButton) {
        let order = ChatRecentOrder.allCases[sender.indexOfSelectedItem]
        ChatListSettingsStore.update { $0.recentOrder = order }
    }

    @objc func landmarksChanged(_ sender: NSButton) {
        ChatListSettingsStore.update { $0.landmarks = sender.state == .on }
    }

    @objc func keepFilterChanged(_ sender: NSButton) {
        ChatListSettingsStore.update { $0.keepFilterWhileReading = sender.state == .on }
    }

    @objc func hoverActionsChanged(_ sender: NSButton) {
        ChatListSettingsStore.update { $0.hoverActions = sender.state == .on }
    }

    @objc func manageViewsPressed(_ sender: NSButton) {
        actions.manageViews()
    }

    @objc func resetChatListPressed(_ sender: NSButton) {
        MacDialogs.confirm(
            on: window, title: ChatListSettingsWords.resetTitle, body: ChatListSettingsWords.resetMessage,
            confirmLabel: ChatListSettingsWords.resetConfirm
        ) {
            ChatListSettingsStore.reset()
        }
    }
}
