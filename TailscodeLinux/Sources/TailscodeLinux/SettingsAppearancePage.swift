import CAdw
import CGtkShim
import Foundation
import TailscodeCore

enum SettingsAppearancePage {
    static func fill(_ page: UnsafeMutablePointer<GtkWidget>, _ context: SettingsContext) {
        installTheme(on: page, context: context)
        installUsageMeters(on: page)
        installReading(on: page, context: context)
        chatListGroup(on: page, context: context)
        SettingsTypeSection.install(on: page, context: context)
        installLayout(on: page, context: context)
    }

    private static func installTheme(on page: UnsafeMutablePointer<GtkWidget>, context: SettingsContext) {
        let group = SettingsRows.group(
            Localized.text("Theme"), on: page,
            description: Localized.text("The canvas, the terminal and the chrome, together"))
        let grid = ThemeSwatchGrid(selected: Preferences.themeID) { theme in
            Preferences.setTheme(theme)
            MatrixTheme.install()
            context.onLayoutChanged()
        }
        SettingsRows.keep(grid, alive: page)
        SettingsRows.add(grid.widget, to: group)

        let faces = SettingsRows.group(nil, on: page)
        SettingsColumns.follow(faces)
        let appearances = Preferences.Appearance.allCases
        SettingsRows.add(
            SettingsRows.segmentedRow(
                title: Localized.text("Light or dark"),
                subtitle: Localized.text("Which of the theme's two faces it wears"),
                options: appearances.map(shortTitle),
                selected: appearances.firstIndex(of: Preferences.appearance) ?? 0
            ) { index in
                Preferences.setAppearance(appearances[index])
                Preferences.applyAppearance()
                MatrixTheme.install()
                context.onLayoutChanged()
                grid.repaint()
            },
            to: faces)
    }

    private static func installUsageMeters(on page: UnsafeMutablePointer<GtkWidget>) {
        let group = SettingsRows.group(
            Localized.text("Usage meters"), on: page,
            description: Localized.text(
                "The colours the usage bars, rings and gauges wear. Hetero walks the spectrum from violet to magenta; every Tailscode theme walks its own colours from accent to danger. Muted colors turns the chroma down for a board read all day."))
        let themes = UsageMeterTheme.all
        SettingsRows.add(
            SettingsRows.comboRow(
                title: Localized.text("Meter theme"),
                subtitle: Localized.text("Which Tailscode theme or spectrum the meters follow"),
                options: themes.map(\.name),
                selected: themes.firstIndex(of: QuotaBoardStore.current.meterTheme) ?? 0
            ) { index in
                guard themes.indices.contains(index) else { return }
                QuotaBoardStore.update { $0.meterTheme = themes[index] }
            },
            to: group)
        SettingsRows.add(
            SettingsRows.switchRow(
                title: Localized.text("Muted colors"),
                subtitle: Localized.text(
                    "The meters walk at a fraction of their colour, so a board read all day does not glare"),
                value: QuotaBoardStore.current.calmColors
            ) { on in
                QuotaBoardStore.update { $0.calmColors = on }
            },
            to: group)
    }

    private static func shortTitle(_ appearance: Preferences.Appearance) -> String {
        switch appearance {
        case .system: return Localized.text("System")
        case .light: return Localized.text("Light")
        case .dark: return Localized.text("Dark")
        }
    }

    private static func installReading(on page: UnsafeMutablePointer<GtkWidget>, context: SettingsContext) {
        let group = SettingsRows.group(Localized.text("Reading"), on: page)
        let densities = ChatDensity.allCases
        SettingsRows.add(
            SettingsRows.segmentedRow(
                title: ChatDensitySetting.title, subtitle: ChatDensitySetting.explanation,
                options: densities.map(\.title),
                selected: densities.firstIndex(of: Preferences.chatDensity) ?? 0
            ) { index in
                Preferences.setChatDensity(densities[index])
            },
            to: group)
        let styles = ActivityStyle.allCases
        SettingsRows.add(
            SettingsRows.segmentedRow(
                title: ActivityStyleSetting.title, subtitle: ActivityStyleSetting.explanation,
                options: styles.map(\.title),
                selected: styles.firstIndex(of: Preferences.activityStyle) ?? 0
            ) { index in
                Preferences.setActivityStyle(styles[index])
            },
            to: group)
    }

    /// How much a chat row says, how Recent is filed, the views and the two behaviours. The list
    /// beside this window is drawn again on every change, so it is the preview.
    private static func chatListGroup(on page: UnsafeMutablePointer<GtkWidget>, context: SettingsContext) {
        let settings = ChatListSettingsStore.current
        let group = SettingsRows.group(
            ChatListSettingsWords.groupTitle, on: page, description: ChatListSettingsWords.rowsFooter)
        let presets = ChatRowPreset.allCases
        SettingsRows.add(
            SettingsRows.segmentedRow(
                title: ChatListSettingsWords.rowsTitle,
                subtitle: presets.map { "\($0.title): \($0.explanation)" }.joined(separator: "\n"),
                options: presets.map(\.title),
                selected: presets.firstIndex(of: settings.preset) ?? 0
            ) { index in
                ChatListSettingsStore.update { $0.preset = presets[index] }
            },
            to: group)
        let orders = ChatRecentOrder.allCases
        SettingsRows.add(
            SettingsRows.segmentedRow(
                title: ChatListSettingsWords.recentTitle, subtitle: ChatListSettingsWords.recentExplanation,
                options: orders.map(\.title),
                selected: orders.firstIndex(of: settings.recentOrder) ?? 0
            ) { index in
                ChatListSettingsStore.update { $0.recentOrder = orders[index] }
            },
            to: group)
        SettingsRows.add(
            SettingsRows.switchRow(
                title: ChatListSettingsWords.landmarksTitle, subtitle: ChatListSettingsWords.landmarksExplanation,
                value: settings.landmarks
            ) { on in ChatListSettingsStore.update { $0.landmarks = on } },
            to: group)
        SettingsRows.add(
            SettingsRows.buttonRow(
                ChatListSettingsWords.viewsTitle, subtitle: ChatListSettingsWords.viewsCount(settings.views.count),
                label: Localized.text("Manage Views…")
            ) {
                Gtk.onMain { ChatViewManager.present(parent: context.window.widget) }
            },
            to: group)
        SettingsRows.add(
            SettingsRows.switchRow(
                title: ChatListSettingsWords.keepFilterTitle, subtitle: ChatListSettingsWords.keepFilterExplanation,
                value: settings.keepFilterWhileReading
            ) { on in ChatListSettingsStore.update { $0.keepFilterWhileReading = on } },
            to: group)
        SettingsRows.add(
            SettingsRows.switchRow(
                title: ChatListSettingsWords.hoverTitle, subtitle: ChatListSettingsWords.hoverExplanation,
                value: settings.hoverActions
            ) { on in ChatListSettingsStore.update { $0.hoverActions = on } },
            to: group)
        SettingsRows.add(
            SettingsRows.buttonRow(
                ChatListSettingsWords.resetTitle, subtitle: ChatListSettingsWords.resetMessage,
                label: Localized.text("Reset…")
            ) {
                Gtk.onMain {
                    Dialogs.confirm(
                        title: ChatListSettingsWords.resetTitle, body: ChatListSettingsWords.resetMessage,
                        confirmLabel: ChatListSettingsWords.resetConfirm, parent: context.window.widget
                    ) {
                        Gtk.onMain {
                            ChatListSettingsStore.reset()
                            context.toast(Localized.text("Chat list settings are as they first were"))
                        }
                    }
                }
            },
            to: group)
    }

    private static func installLayout(on page: UnsafeMutablePointer<GtkWidget>, context: SettingsContext) {
        let group = SettingsRows.group(
            Localized.text("Layout"), on: page,
            description: Localized.text(
                "Drag any divider to size a pane; the sizes are remembered."))
        let edges = SidebarEdge.allCases
        SettingsRows.add(
            SettingsRows.segmentedRow(
                title: Localized.text("Sidebar"),
                subtitle: Localized.text("Which edge of the window the chat list stands on"),
                options: edges.map(\.title),
                selected: edges.firstIndex(of: Preferences.sidebarEdge) ?? 0
            ) { index in
                Preferences.setSidebarEdge(edges[index])
                context.onLayoutChanged()
            },
            to: group)
        SettingsRows.add(
            SettingsRows.switchRow(
                title: Localized.text("Chat list"),
                subtitle: Localized.text("The conversations beside the one you are in"),
                value: context.isPaneShown(.sidebar)
            ) { context.setPaneShown(.sidebar, $0) },
            to: group)
        SettingsRows.add(
            SettingsRows.switchRow(
                title: Localized.text("Terminal"),
                subtitle: Localized.text(
                    "A shell under the conversation, in the project the chat is working in"),
                value: context.isPaneShown(.terminal)
            ) { context.setPaneShown(.terminal, $0) },
            to: group)
        SettingsRows.add(
            SettingsRows.buttonRow(
                Localized.text("Reset the pane sizes"),
                subtitle: Localized.text("The chat list, the terminal and the splits go back to their first sizes")
            ) {
                Preferences.resetDividers()
                context.onLayoutChanged()
            },
            to: group)
    }
}
