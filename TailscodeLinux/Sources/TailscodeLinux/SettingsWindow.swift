import CAdw
import CGtkShim
import Foundation
import TailscodeCore

/// One page of Settings: a name and an icon for the switcher, and what it holds. The same pages
/// the Mac's toolbar has, in the same order, so a setting is found in the same place on both.
enum SettingsPage: String, CaseIterable {
    case general
    case servers
    case appearance
    case icons
    case power
    case conversation
    case ironwit
    case clean
    case notifications
    case accounts
    case keyboard
    case controller
    case yourModel
    case advanced
    case guide

    /// The page called `name`, by the name it goes by now or the one it was remembered under before
    /// the sounds became a part of power.
    static func named(_ name: String) -> SettingsPage? {
        name == "sounds" ? .power : SettingsPage(rawValue: name)
    }

    var title: String {
        switch self {
        case .general: return Localized.text("General")
        case .servers: return Localized.text("Servers")
        case .appearance: return Localized.text("Appearance")
        case .icons: return MarkLookWords.pageTitle
        case .conversation: return Localized.text("Conversation")
        case .ironwit: return NeuralPanelWords.pageTitle
        case .clean: return CleanSetting.title
        case .notifications: return Localized.text("Notifications")
        case .power: return PowerBoard.Words.title
        case .accounts: return Localized.text("Accounts")
        case .keyboard: return Localized.text("Keyboard")
        case .controller: return PadWords.title
        case .yourModel: return YourModelWords.title
        case .advanced: return Localized.text("Advanced")
        case .guide: return FeatureGuide.tab
        }
    }

    var icon: String {
        switch self {
        case .general: return AppIcon.general.name
        case .servers: return AppIcon.server.name
        case .appearance: return AppIcon.appearance.name
        case .icons: return AppIcon.icons.name
        case .conversation: return AppIcon.conversation.name
        case .ironwit: return AppIcon.ironwit.name
        case .clean: return AppIcon.clean.name
        case .notifications: return AppIcon.notifications.name
        case .power: return AppIcon.power.name
        case .accounts: return AppIcon.accounts.name
        case .keyboard: return AppIcon.keyboard.name
        case .controller: return AppIcon.controller.name
        case .yourModel: return AppIcon.yourModel.name
        case .advanced: return AppIcon.advanced.name
        case .guide: return AppIcon.guide.name
        }
    }

    /// The page's signal, chosen as the system settings of every platform choose theirs: the
    /// pages about the app itself stay neutral, and each of the others is told apart from its
    /// neighbours at a glance.
    var hue: SettingsHue {
        switch self {
        case .general: return .neutral
        case .servers: return .info
        case .appearance: return .special
        case .icons: return .info
        case .conversation: return .accent
        case .ironwit: return .info
        case .clean: return .special
        case .notifications: return .danger
        case .power: return .warn
        case .accounts: return .warn
        case .keyboard: return .neutral
        case .controller: return .special
        case .yourModel: return .info
        case .advanced: return .neutral
        case .guide: return .accent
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
        case .accounts: return .usage
        case .keyboard, .controller: return .keyboard
        case .yourModel: return .yourModel
        }
    }

    func build(_ context: SettingsContext) -> UnsafeMutablePointer<GtkWidget> {
        let page = adw_preferences_page_new()!
        adw_preferences_page_set_title(ptr(page), title)
        adw_preferences_page_set_icon_name(ptr(page), icon)
        adw_preferences_page_set_name(ptr(page), rawValue)
        switch self {
        case .general: SettingsGeneralPage.fill(page, context)
        case .servers: SettingsServersPage.fill(page, context)
        case .appearance: SettingsAppearancePage.fill(page, context)
        case .icons: AvatarsPage.fill(page, context)
        case .conversation: SettingsConversationPage.fill(page, context)
        case .ironwit: IronwitPage.fill(page, context)
        case .clean: SettingsCleanPage.fill(page, context)
        case .notifications: SettingsNotificationsPage.fill(page, context)
        case .power: break
        case .accounts: SettingsAccountsPage.fill(page, context)
        case .keyboard: SettingsKeyboardPage.fill(page, context)
        case .controller: SettingsControllerPage.fill(page, context)
        case .yourModel: SettingsYourModelPage.fill(page, context)
        case .advanced: SettingsAdvancedPage.fill(page, context)
        case .guide: SettingsGuidePage.fill(page, context)
        }
        Gtk.addClass(page, hue.cssClass)
        guard self == .power else {
            SettingsColumns.apply(to: page)
            return page
        }
        let root = SettingsPowerPage.build(page)
        SettingsColumns.apply(to: page)
        return root
    }
}

/// What a page may ask of the window it lives in. Settings points at things the main window owns —
/// the layout, the shortcut table, the machines, the updates — and never reaches into them, so a
/// page is only ever a set of rows and a handful of these.
final class SettingsContext: @unchecked Sendable {
    let window: Gtk.WeakWidget
    let onLayoutChanged: @Sendable () -> Void
    let onShortcutsChanged: @Sendable () -> Void
    let onShowCheatsheet: @Sendable () -> Void
    let onOrbChanged: @Sendable () -> Void
    let onUsageKeysChanged: @Sendable () -> Void
    let onServersChanged: @Sendable () -> Void
    let onOpenUpdates: @Sendable () -> Void
    let isPaneShown: @Sendable (Pane) -> Bool
    let setPaneShown: @Sendable (Pane, Bool) -> Void
    /// A short word at the foot of the window — a file saved, a shortcut reset — set by the shell
    /// that holds the pages once it exists, and silent until then.
    var toast: @Sendable (String) -> Void = { _ in }

    /// The panes Settings can show or hide: the ones with a switch beside them on the Mac.
    enum Pane: Sendable {
        case sidebar
        case terminal
    }

    init(
        window: Gtk.WeakWidget,
        onLayoutChanged: @escaping @Sendable () -> Void,
        onShortcutsChanged: @escaping @Sendable () -> Void,
        onShowCheatsheet: @escaping @Sendable () -> Void,
        onOrbChanged: @escaping @Sendable () -> Void,
        onUsageKeysChanged: @escaping @Sendable () -> Void,
        onServersChanged: @escaping @Sendable () -> Void,
        onOpenUpdates: @escaping @Sendable () -> Void,
        isPaneShown: @escaping @Sendable (Pane) -> Bool,
        setPaneShown: @escaping @Sendable (Pane, Bool) -> Void
    ) {
        self.window = window
        self.onLayoutChanged = onLayoutChanged
        self.onShortcutsChanged = onShortcutsChanged
        self.onShowCheatsheet = onShowCheatsheet
        self.onOrbChanged = onOrbChanged
        self.onUsageKeysChanged = onUsageKeysChanged
        self.onServersChanged = onServersChanged
        self.onOpenUpdates = onOpenUpdates
        self.isPaneShown = isPaneShown
        self.setPaneShown = setPaneShown
    }
}

/// The settings window: a sidebar of the pages, each known by its tile, the page beside it,
/// and a search across every row of every page, every control applying live, because the only
/// honest way to pick a size or a theme is to watch it change. There is one: asking for Settings
/// while it is open raises it, on the page asked for.
enum SettingsWindow {
    private static let current = OpenWindow()

    static func present(
        parent: UnsafeMutablePointer<GtkWidget>?, page requested: SettingsPage? = nil,
        onLayoutChanged: @escaping @Sendable () -> Void,
        onShortcutsChanged: @escaping @Sendable () -> Void,
        onShowCheatsheet: @escaping @Sendable () -> Void,
        onOrbChanged: @escaping @Sendable () -> Void,
        onUsageKeysChanged: @escaping @Sendable () -> Void,
        onServersChanged: @escaping @Sendable () -> Void,
        onOpenUpdates: @escaping @Sendable () -> Void,
        isPaneShown: @escaping @Sendable (SettingsContext.Pane) -> Bool,
        setPaneShown: @escaping @Sendable (SettingsContext.Pane, Bool) -> Void
    ) {
        if let open = current.window.flatMap(\.widget) {
            if let requested { current.shell?.show(requested) }
            gtk_window_present(ptr(open))
            return
        }
        let window = adw_window_new()!
        gtk_window_set_title(ptr(window), Localized.text("Settings"))
        gtk_window_set_default_size(ptr(window), 1020, 780)
        gtk_widget_set_size_request(window, 720, 480)
        Gtk.addClass(window, "tailscode-settings")
        if let parent { gtk_window_set_transient_for(ptr(window), ptr(parent)) }
        gtk_window_set_modal(ptr(window), 0)
        gtk_window_set_destroy_with_parent(ptr(window), 1)

        let context = SettingsContext(
            window: Gtk.WeakWidget(window),
            onLayoutChanged: onLayoutChanged, onShortcutsChanged: onShortcutsChanged,
            onShowCheatsheet: onShowCheatsheet, onOrbChanged: onOrbChanged,
            onUsageKeysChanged: onUsageKeysChanged, onServersChanged: onServersChanged,
            onOpenUpdates: onOpenUpdates, isPaneShown: isPaneShown, setPaneShown: setPaneShown)
        let shell = SettingsShell(context: context, page: requested ?? remembered)
        rememberOnClose(window, shell: shell)
        adw_window_set_content(ptr(window), shell.root)
        shell.attach(to: window)
        SettingsRows.keep(shell, alive: window)
        current.window = Gtk.WeakWidget(window)
        current.shell = shell
        gtk_window_present(ptr(window))
    }

    static var openShell: SettingsShell? { current.window?.widget == nil ? nil : current.shell }

    /// The page is remembered once, as the window goes: written on every move it cost a write
    /// through the defaults in the middle of the click that moved.
    private static func rememberOnClose(_ window: UnsafeMutablePointer<GtkWidget>, shell: SettingsShell) {
        Gtk.connect(UnsafeMutableRawPointer(window), "destroy") { [weak shell] in
            guard let page = shell?.current else { return }
            Preferences.setSettingsPage(page.rawValue)
        }
    }

    private static var remembered: SettingsPage {
        Preferences.settingsPage.flatMap(SettingsPage.named) ?? .general
    }

    private final class OpenWindow: @unchecked Sendable {
        var window: Gtk.WeakWidget?
        weak var shell: SettingsShell?
    }
}
