import CAdw
import CGtkShim
import CodingAgentKit
import CodingAgentKitApple
import Foundation
import TailscodeCore

/// The servers this machine knows, editable in place, as the Servers page of Settings: one section
/// per machine, folding to its name like every other section there — what it is, whether it is
/// answering, which software it runs, which account its Claude is signed into, its cores, and the
/// three fields that define it, all editable without removing and re-adding the machine.
///
/// A page built from a local variable is a page whose buttons do nothing: GTK owns the widgets,
/// nothing owns the Swift object behind them, and every `[weak self]` handler wakes up holding nil.
/// This one holds itself for exactly as long as its page exists, and lets go when it is destroyed.
///
/// Adding a server probes it before saving — a typo fails here, named, rather than becoming a row
/// that never loads — and the failure is the shared `ConnectDiagnosis`, so the address that didn't
/// parse, the port that answered as something else and the password that was refused each read the
/// same on this desk as on the phone, and each offers the one action that fixes it.
final class ServerManager: @unchecked Sendable {
    let onChanged: @Sendable () -> Void
    var token: UInt = 0
    /// The Settings page the servers are drawn on; nil once it is gone.
    var host: UnsafeMutablePointer<GtkWidget>?
    var onToast: (@Sendable (String) -> Void)?
    var serverGroups: [UnsafeMutablePointer<GtkWidget>] = []
    var configuredGroup: UnsafeMutablePointer<GtkWidget>?
    var addGroup: UnsafeMutablePointer<GtkWidget>?
    var localChats: LocalChatsSection?
    var configuredRows: [UnsafeMutablePointer<GtkWidget>] = []
    var rows: [String: ServerRow] = [:]

    var addressRow: UnsafeMutablePointer<GtkWidget>?
    var nameRow: UnsafeMutablePointer<GtkWidget>?
    var passwordRow: UnsafeMutablePointer<GtkWidget>?
    var former: [ConnectionProfile] = []
    var formerRows: [UnsafeMutablePointer<GtkWidget>] = []
    var probeButton: UnsafeMutablePointer<GtkWidget>?
    var statusRow: UnsafeMutablePointer<GtkWidget>?
    var statusActions: UnsafeMutablePointer<GtkWidget>?
    var probing = false
    /// The row a save came from, re-opened when the list redraws — an edit applied inside an
    /// expander should leave the reader where they were, not collapsed back to the top.
    var expandAfterReload: String?
    var profiles: [ConnectionProfile] = []
    var observingUpdates = false
    var expandAll = false

    init(onChanged: @escaping @Sendable () -> Void) {
        self.onChanged = onChanged
    }

    /// The window the page sits in, for the dialogs a row opens over it.
    var window: UnsafeMutablePointer<GtkWidget>? {
        guard let host, let root = gtk_widget_get_root(host) else { return nil }
        return ptr(UnsafeMutableRawPointer(root))
    }

    /// Draws the servers onto `page` and keeps itself alive until the page is destroyed.
    func build(on page: UnsafeMutablePointer<GtkWidget>) {
        host = page
        configuredGroup = makeConfiguredGroup(on: page)
        let localChats = LocalChatsSection()
        adw_preferences_page_add(ptr(page), ptr(localChats.group))
        self.localChats = localChats
        addGroup = makeAddGroup(on: page)
        if let addGroup { SettingsCollapse.make(addGroup, key: Self.addFoldKey, foldedByDefault: true) }

        token = Self.hold(self)
        let token = self.token
        Gtk.connect(UnsafeMutableRawPointer(page), "destroy") { Self.release(token) }
        observeUpdates()

        reload()
        readTailnetAddress()
    }

    static let addFoldKey = "servers.add"

    static func foldKey(_ profileID: String) -> String { "servers.\(profileID)" }

    /// Every answer any machine gives redraws that machine's own embedded card in place — the
    /// same ledger the Software window renders from, so the two can never disagree about what a
    /// reading means while both happen to be open at once.
    /// Opens every server's section, for a harness that has to look inside them all.
    func expandEverything() {
        expandAll = true
        for group in serverGroups { SettingsCollapse.set(group, folded: false, remember: false) }
    }

    func observeUpdates() {
        guard !observingUpdates else { return }
        observingUpdates = true
        for name in [UpdateLedger.didChange, UpdateDriver.didChange] {
            _ = NotificationCenter.default.addObserver(forName: name, object: nil, queue: nil) {
                [weak self] _ in
                Gtk.onMain { [weak self] in self?.refreshSoftwareCards() }
            }
        }
    }

    func refreshSoftwareCards() {
        guard host != nil else { return }
        let rollup = UpdateLedger.rollup()
        let snapshot = UpdateWatch.driver.snapshot
        for profile in profiles {
            guard let cardView = rows[profile.id]?.softwareCard else { continue }
            let component = UpdateComponent.server(profileID: profile.id)
            let existing = rollup.readings.first { $0.component == component }
            let reading =
                existing
                ?? UpdateReading(
                    component: component, title: profile.name, installed: .unknown,
                    verdict: .unverified(.neverChecked),
                    product: UpdateProduct.name)
            cardView.apply(
                UpdateCard(
                    reading, acknowledged: rollup.isAcknowledged(reading),
                    busy: snapshot.isBusy(component) || existing == nil))
        }
    }

    enum Tone {
        case good, warn, bad, quiet

        var css: String? {
            switch self {
            case .good: return "fact-good"
            case .warn: return "fact-warn"
            case .bad: return "fact-bad"
            case .quiet: return nil
            }
        }
    }

    static let glyphTones = [
        "glyph-done", "glyph-error", "glyph-pending", "glyph-needs",
    ]
    static let factTones = ["fact-good", "fact-warn", "fact-bad", "row-detail", "glyph-error"]

    func setGlyph(_ slots: ServerRow, _ text: String, css: String) {
        guard let glyph = slots.glyph else { return }
        gtk_label_set_text(op(glyph), text)
        Gtk.setTone(glyph, css, from: Self.glyphTones)
    }

    func setFact(
        _ row: UnsafeMutablePointer<GtkWidget>?, _ actionBox: UnsafeMutablePointer<GtkWidget>?,
        _ text: String, tone: Tone, actions: [UnsafeMutablePointer<GtkWidget>],
        title: String? = nil
    ) {
        guard let row else { return }
        if let title { adw_preferences_row_set_title(ptr(row), title) }
        adw_action_row_set_subtitle(ptr(row), text)
        Gtk.setTone(row, tone.css, from: Self.factTones)
        guard let actionBox else { return }
        Gtk.removeChildren(of: actionBox)
        for action in actions { gtk_box_append(ptr(actionBox), action) }
        gtk_widget_set_visible(actionBox, actions.isEmpty ? 0 : 1)
    }

    /// A row that states one fact about a server and carries whatever buttons that fact earns.
    /// The subtitle is where the sentence goes — it wraps to as many lines as it needs, because a
    /// named diagnosis is a paragraph and truncating it would put the app back to "unreachable".
    static func factRow(title: String)
        -> (UnsafeMutablePointer<GtkWidget>, UnsafeMutablePointer<GtkWidget>)
    {
        let row = adw_action_row_new()!
        adw_preferences_row_set_use_markup(ptr(row), 0)
        adw_preferences_row_set_title(ptr(row), title)
        adw_action_row_set_subtitle_lines(ptr(row), 0)
        adw_action_row_set_subtitle_selectable(ptr(row), 1)
        let actions = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 6)
        gtk_widget_set_valign(actions, GTK_ALIGN_CENTER)
        gtk_widget_set_visible(actions, 0)
        adw_action_row_add_suffix(ptr(row), actions)
        return (row, actions)
    }

    /// What an address field puts in front of someone who wants to change it: `host:port` when the
    /// scheme is the ordinary one, and the whole URL when it isn't — a field that hid an `https`
    /// would silently downgrade the server the moment it was applied.
    static func editableAddress(_ profile: ConnectionProfile) -> String {
        guard profile.baseURL.scheme == "http" else {
            var text = profile.baseURL.absoluteString
            while text.hasSuffix("/") { text.removeLast() }
            return text
        }
        return ServerLabel.address(profile)
    }

    static func entryRow(title: String, tooltip: String?)
        -> UnsafeMutablePointer<GtkWidget>
    {
        let row = adw_entry_row_new()!
        adw_preferences_row_set_use_markup(ptr(row), 0)
        adw_preferences_row_set_title(ptr(row), title)
        if let tooltip { Tip.set(row, tooltip) }
        return row
    }

    /// A password is taken exactly as typed. Every other field here is trimmed, because a stray
    /// space in an address is a typo — in a secret it is a character the server is expecting.
    static func secretText(_ row: UnsafeMutablePointer<GtkWidget>) -> String {
        guard let raw = gtk_editable_get_text(op(row)) else { return "" }
        return String(cString: raw)
    }

    static func passwordRow(title: String) -> UnsafeMutablePointer<GtkWidget> {
        let row = adw_password_entry_row_new()!
        adw_preferences_row_set_use_markup(ptr(row), 0)
        adw_preferences_row_set_title(ptr(row), title)
        return row
    }

    static func inlineButton(
        _ title: String, css: [String] = ["flat"], onClick: @escaping @Sendable () -> Void
    ) -> UnsafeMutablePointer<GtkWidget> {
        let button = Gtk.button(title, css: css, onClick: onClick)
        gtk_widget_set_valign(button, GTK_ALIGN_CENTER)
        return button
    }

    func toast(_ text: String) {
        onToast?(text)
    }

    final class Registry: @unchecked Sendable {
        var managers: [UInt: ServerManager] = [:]
        var next: UInt = 1
    }

    static let registry = Registry()

    static func hold(_ manager: ServerManager) -> UInt {
        let token = registry.next
        registry.next += 1
        registry.managers[token] = manager
        return token
    }

    static func release(_ token: UInt) {
        registry.managers[token]?.forgetWidgets()
        registry.managers[token] = nil
    }

    /// Every pointer here belongs to a page GTK has destroyed, and a probe still in flight will
    /// come back to write into a row. Nothing may be touched again, and a reopened
    /// page must build a fresh set rather than take back the group it used to remove rows from.
    func forgetWidgets() {
        for slots in rows.values { slots.capabilities?.stop() }
        host = nil
        serverGroups = []
        configuredGroup = nil
        addGroup = nil
        localChats = nil
        configuredRows = []
        formerRows = []
        rows = [:]
        addressRow = nil
        nameRow = nil
        passwordRow = nil
        probeButton = nil
        statusRow = nil
        statusActions = nil
        probing = false
        expandAfterReload = nil
    }
}

/// The widgets one configured server's section owns, so a probe that finishes a second later can
/// write into exactly its own row rather than rebuilding the list under whoever is reading it.
final class ServerRow {
    var glyph: UnsafeMutablePointer<GtkWidget>?
    var health: UnsafeMutablePointer<GtkWidget>?
    var healthActions: UnsafeMutablePointer<GtkWidget>?
    /// The embedded software card, Core's `UpdateCard` drawn the same way the Software window
    /// draws it — kept here so a ledger change can rewrite exactly this row's card in place.
    var softwareCard: UpdateCardView?
    var previewHost: PreviewHostRow?
    var capabilities: SetupCapabilitiesRows?
    var account: UnsafeMutablePointer<GtkWidget>?
    var accountActions: UnsafeMutablePointer<GtkWidget>?
    /// The Full Disk Access checklist, embedded the same way the software card is — kept here so
    /// a poll that lands a second later writes into exactly this row's box.
    var permissionsBox: MachinePermissionsBox?
    var permissionsWrapper: UnsafeMutablePointer<GtkWidget>?
    var permissionPollPending = false
    var coresBox: MachineCoresBox?
    var coresWrapper: UnsafeMutablePointer<GtkWidget>?
    /// A read of the cores is already on its way back, so a second chain never starts.
    var coresPolling = false
    var coresMeasured = false
    var address: UnsafeMutablePointer<GtkWidget>?
    var name: UnsafeMutablePointer<GtkWidget>?
    var password: UnsafeMutablePointer<GtkWidget>?
    /// The machine's agents and its schedules, each shown once the machine says it keeps them.
    var agents: UnsafeMutablePointer<GtkWidget>?
    var scheduled: UnsafeMutablePointer<GtkWidget>?
}
