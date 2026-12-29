import CAdw
import CGtkShim
import CodingAgentKit
import Foundation
import TailscodeCore

/// The full quota picture behind the sidebar footer, laid out for a desk rather than a phone:
/// the board's switches across the top — every provider the account reported or this client can
/// offer, shown or hidden with one press, the arrangement and the lead beside them — then the
/// tightest window as one wide bar, then a card per provider two across, each with its windows
/// as bars that fill the card, its reset, its money and the facts the provider reports. Which
/// cards, in what order and whether the lead shows is ``QuotaBoard``'s; this file draws it.
/// Opens on what the footer already knows, then refetches so the numbers are current, and hands
/// over to ``AnalyticsPanel`` for the whole month.
final class UsagePanel: @unchecked Sendable {
    static let trackWidth = 320
    private static let windowWidth: Int32 = 780
    private static let widestWindow: Int32 = 1040
    private static let windowHeight: Int32 = 760

    /// The open panel. A class-backed window presented from a local is dead on arrival — released
    /// while shown, its buttons do nothing — so the panel holds itself here until its window goes.
    private nonisolated(unsafe) static var open: UsagePanel?

    private var quotas: [(String, UsageQuota)]
    private let refresh: @Sendable () async -> [(String, UsageQuota)]
    private var refreshing = false
    /// Whether a machine hosts opencode, the one agent that fronts the metered doors.
    private var fronted: Bool
    private let windowHold: Gtk.WeakWidget
    private let boardHold: Gtk.WeakWidget
    private let unitHold: Gtk.WeakWidget
    private let openUnitPage: @Sendable () -> Void
    private let columnHold: Gtk.WeakWidget

    static func present(
        parent: UnsafeMutablePointer<GtkWidget>?,
        initial: [(String, UsageQuota)],
        openUnitPage: @escaping @Sendable () -> Void,
        refresh: @escaping @Sendable () async -> [(String, UsageQuota)]
    ) async {
        if let open, let held = open.window {
            gtk_window_present(ptr(held))
            return
        }
        let fronted = HostedAgentSightings.has(.openCode)
        let parentHold = parent.map { Gtk.WeakWidget($0) }
        Gtk.onMain {
            let panel = UsagePanel(
                parent: parentHold?.widget,
                initial: initial, fronted: fronted, openUnitPage: openUnitPage,
                refresh: refresh)
            open = panel
            panel.render()
            panel.startRefresh()
        }
    }

    /// Two cards across need room for a provider, its plan, its verdict and its percent on one
    /// line each, so the panel opens as wide as the monitor leaves it, up to ``widestWindow``. A
    /// monitor too small for that keeps the width the board was first drawn for.
    private static func width(near widget: UnsafeMutablePointer<GtkWidget>?) -> Int32 {
        var monitorWidth: Int32 = 0
        var monitorHeight: Int32 = 0
        tailscode_monitor_size(widget, &monitorWidth, &monitorHeight)
        guard monitorWidth > 0 else { return windowWidth }
        return min(widestWindow, max(windowWidth, monitorWidth - 2 * FeatureWindow.inset))
    }

    private init(
        parent: UnsafeMutablePointer<GtkWidget>?, initial: [(String, UsageQuota)], fronted: Bool,
        openUnitPage: @escaping @Sendable () -> Void,
        refresh: @escaping @Sendable () async -> [(String, UsageQuota)]
    ) {
        self.quotas = initial
        self.refresh = refresh
        self.fronted = fronted
        self.openUnitPage = openUnitPage
        let width = Self.width(near: parent)
        let (window, content) = Dialogs.window(
            title: Localized.text("Usage"), parent: parent, width: width)
        gtk_window_set_default_size(ptr(window), width, Self.windowHeight)
        windowHold = Gtk.WeakWidget(window)

        let board = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 6)
        Gtk.addClass(board, "usage-board")
        gtk_box_append(ptr(content), board)
        boardHold = Gtk.WeakWidget(board)

        let unit = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 8)
        gtk_box_append(ptr(content), unit)
        unitHold = Gtk.WeakWidget(unit)

        let column = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 12)
        columnHold = Gtk.WeakWidget(column)
        let scroller = gtk_scrolled_window_new()!
        gtk_scrolled_window_set_policy(op(scroller), GTK_POLICY_NEVER, GTK_POLICY_AUTOMATIC)
        gtk_widget_set_vexpand(scroller, 1)
        gtk_scrolled_window_set_child(op(scroller), column)
        gtk_box_append(ptr(content), scroller)

        let actions = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 8)
        let contentBits = UInt(bitPattern: content)
        let month = Gtk.button(Localized.text("The month in numbers"), css: ["analytics-open"]) {
            guard let raw = UnsafeMutableRawPointer(bitPattern: contentBits) else { return }
            AnalyticsPanel.present(parent: ptr(raw))
        }
        gtk_widget_set_hexpand(month, 1)
        gtk_box_append(ptr(actions), month)
        gtk_box_append(ptr(actions), FeatureGuideView.button { .usage })
        let again = Gtk.button(Localized.text("Refresh")) { [weak self] in
            Gtk.onMain { [weak self] in self?.startRefresh() }
        }
        gtk_box_append(ptr(actions), again)
        let closing = windowHold
        let dismiss = Gtk.button(Localized.text("Close"), css: ["suggested-action"]) {
            guard let held = closing.widget else { return }
            gtk_window_destroy(ptr(held))
        }
        dismiss.closesItsWindow()
        gtk_box_append(ptr(actions), dismiss)
        gtk_box_append(ptr(content), actions)

        Gtk.connect(UnsafeMutableRawPointer(window), "destroy") { [weak self] in
            if let self, UsagePanel.open === self { UsagePanel.open = nil }
        }
        gtk_window_present(ptr(window))
        gtk_widget_grab_focus(dismiss)
    }

    private func startRefresh() {
        guard !refreshing else { return }
        refreshing = true
        render()
        let refresh = self.refresh
        Task.detached { [weak self] in
            let fresh = await refresh()
            let fronted = HostedAgentSightings.has(.openCode)
            Gtk.onMain { [weak self] in
                guard let self else { return }
                if !fresh.isEmpty { self.quotas = fresh }
                self.fronted = fronted
                self.refreshing = false
                self.render()
            }
        }
    }

    private var column: UnsafeMutablePointer<GtkWidget>? {
        columnHold.widget
    }

    private var board: UnsafeMutablePointer<GtkWidget>? {
        boardHold.widget
    }

    private var window: UnsafeMutablePointer<GtkWidget>? {
        windowHold.widget
    }

    /// Draws the open panel again: what its numbers are counted in was changed somewhere else.
    static func redraw() { open?.render() }

    /// What the numbers under it are counted in, and the list that changes it. The entries that want
    /// more than a press open Settings on that row.
    private func renderUnit() {
        guard let unit = unitHold.widget else { return }
        Gtk.removeChildren(of: unit)
        gtk_box_append(ptr(unit), Gtk.label(QuotaUnitSetting.title, css: "dim", selectable: false))
        let openPage = openUnitPage
        let menu = Gtk.menuButton(
            QuotaUnitForm().unit.label, css: ["usage-arrangement"],
            rows: {
                QuotaUnitForm().options.enumerated().map { index, option in
                    (title: option, detail: nil, action: { if QuotaUnitForm.take(index) { openPage() } })
                } + [(title: Localized.text("Settings…"), detail: nil, action: openPage)]
            })
        Tip.set(menu, QuotaUnitSetting.explanation)
        gtk_box_append(ptr(unit), menu)
    }

    private func change(_ edit: (inout QuotaBoardPreferences) -> Void) {
        QuotaBoardStore.update(edit)
        render()
    }

    /// Everything the board could show: what the account reported, plus the doors this client
    /// can only offer a key for. An offer is shown only where it could matter, on a machine that
    /// hosts opencode, which fronts these models, so an account that never touched them is not
    /// told about them.
    private func offers() -> [QuotaBoard.Offer] {
        var out: [QuotaBoard.Offer] = []
        let holdings = QuotaRollup.account(from: quotas)
        let reported = Set(holdings.map(QuotaBoard.key))
        if !reported.contains("deepseek"), fronted || DeepSeekCredentials.hasToken {
            out.append(QuotaBoard.Offer(key: "deepseek", name: "DeepSeek"))
        }
        if !reported.contains("ollama-cloud"), fronted || OllamaCredentials.hasToken {
            out.append(QuotaBoard.Offer(key: "ollama-cloud", name: OllamaCloud.providerName))
        }
        return out
    }

    private func render() {
        guard let column, let board else { return }
        let preferences = QuotaBoardStore.current
        let holdings = QuotaRollup.account(from: quotas)
        let offers = offers()
        renderBoard(
            into: board,
            choices: QuotaBoard.choices(
                holdings: holdings, offers: offers, preferences: preferences),
            preferences: preferences)

        renderUnit()

        Gtk.removeChildren(of: column)
        let visible = QuotaBoard.arrange(holdings, preferences: preferences)
        let keys = QuotaBoard.keys(of: visible)
        if holdings.isEmpty, offers.isEmpty {
            gtk_box_append(
                ptr(column),
                Gtk.label(
                    refreshing
                        ? Localized.text("Asking the providers…")
                        : Localized.text("No provider reports a quota."),
                    css: "dim", selectable: false))
        } else if visible.isEmpty, !holdings.isEmpty {
            gtk_box_append(
                ptr(column),
                Gtk.label(
                    Localized.text("Every provider is hidden — switch one on above."),
                    css: "dim", selectable: false))
        }
        if let lead = QuotaBoard.lead(visible, preferences: preferences) {
            gtk_box_append(
                ptr(column),
                hero(quota: lead.holding.quota, gauge: lead.gauge, calm: preferences.calmColors))
        }
        var cards: [UnsafeMutablePointer<GtkWidget>] = visible.enumerated().map { index, holding in
            card(
                holding, position: keys.firstIndex(of: QuotaBoard.key(holding)) ?? index, of: keys,
                calm: preferences.calmColors)
        }
        for offer in offers where QuotaBoard.shows(offer, preferences: preferences) {
            if let invitation = offerCard(offer) { cards.append(invitation) }
        }
        if !cards.isEmpty {
            let grid = gtk_grid_new()!
            gtk_grid_set_column_homogeneous(ptr(grid), 1)
            gtk_grid_set_column_spacing(ptr(grid), 12)
            gtk_grid_set_row_spacing(ptr(grid), 12)
            for (index, card) in cards.enumerated() {
                gtk_widget_set_hexpand(card, 1)
                gtk_widget_set_valign(card, GTK_ALIGN_START)
                gtk_grid_attach(ptr(grid), card, Int32(index % 2), Int32(index / 2), 1, 1)
            }
            gtk_box_append(ptr(column), grid)
        }
        if refreshing {
            gtk_box_append(
                ptr(column), Gtk.label(Localized.text("Refreshing…"), css: "dim", selectable: false))
        }
    }

    /// The row of switches: one chip per provider, lit in the brand's colour while it is shown and
    /// dimmed while it is hidden — never removed, because a switch that vanishes when it is off
    /// cannot be switched back — then the arrangement and the lead.
    private func renderBoard(
        into board: UnsafeMutablePointer<GtkWidget>, choices: [QuotaBoard.Choice],
        preferences: QuotaBoardPreferences
    ) {
        Gtk.removeChildren(of: board)
        let chips = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 6)
        gtk_widget_set_hexpand(chips, 1)
        for choice in choices {
            let chip = gtk_toggle_button_new_with_label(choice.name)!
            Gtk.addClass(chip, "usage-chip")
            if let slug = ProviderBrand.slug(choice.name) ?? ProviderBrand.brand(choice.name) {
                Gtk.addClass(chip, "chip-\(slug)")
            }
            if !choice.isReported { Gtk.addClass(chip, "usage-chip-offer") }
            gtk_toggle_button_set_active(ptr(chip), choice.isHidden ? 0 : 1)
            Tip.set(
                chip,
                choice.isHidden
                    ? Localized.text("Hidden — press to show %@", choice.name)
                    : Localized.text("Shown — press to hide %@", choice.name))
            let key = choice.key
            let chipHold = Gtk.WeakWidget(chip)
            Gtk.connect(UnsafeMutableRawPointer(chip), "toggled") { [weak self] in
                Gtk.onMain { [weak self] in
                    guard let held = chipHold.widget else { return }
                    let shown = gtk_toggle_button_get_active(ptr(held)) != 0
                    self?.change { $0.setHidden(key, !shown) }
                }
            }
            gtk_box_append(ptr(chips), chip)
        }
        gtk_box_append(ptr(board), chips)

        let arrangement = Gtk.menuButton(
            preferences.arrangement.title, css: ["usage-arrangement"],
            rows: { [weak self] in
                QuotaBoardPreferences.Arrangement.allCases.map { option in
                    (
                        title: option.title, detail: nil,
                        action: { [weak self] in
                            Gtk.onMain { [weak self] in
                                self?.change { $0.arrangement = option }
                            }
                        }
                    )
                }
            })
        Tip.set(arrangement, Localized.text("How the cards are arranged"))
        gtk_box_append(ptr(board), arrangement)

        let meter = Gtk.menuButton(
            preferences.meterTheme.name, css: ["usage-arrangement"],
            rows: { [weak self] in
                UsageMeterTheme.all.map { theme in
                    (
                        title: theme.name, detail: nil,
                        action: { [weak self] in
                            Gtk.onMain { [weak self] in
                                self?.change { $0.meterTheme = theme }
                            }
                        }
                    )
                }
            })
        Tip.set(meter, Localized.text("Which colours the meters wear"))
        gtk_box_append(ptr(board), meter)

        let lead = gtk_check_button_new_with_label(Localized.text("Lead with the tightest"))!
        Gtk.addClass(lead, "usage-lead")
        gtk_check_button_set_active(ptr(lead), preferences.leadsWithTightest ? 1 : 0)
        let leadHold = Gtk.WeakWidget(lead)
        Gtk.connect(UnsafeMutableRawPointer(lead), "toggled") { [weak self] in
            Gtk.onMain { [weak self] in
                guard let held = leadHold.widget else { return }
                let on = gtk_check_button_get_active(ptr(held)) != 0
                guard on != QuotaBoardStore.current.leadsWithTightest else { return }
                self?.change { $0.leadsWithTightest = on }
            }
        }
        gtk_box_append(ptr(board), lead)

        let calm = gtk_check_button_new_with_label(Localized.text("Muted colors"))!
        Gtk.addClass(calm, "usage-calm")
        gtk_check_button_set_active(ptr(calm), preferences.calmColors ? 1 : 0)
        let calmHold = Gtk.WeakWidget(calm)
        Gtk.connect(UnsafeMutableRawPointer(calm), "toggled") { [weak self] in
            Gtk.onMain { [weak self] in
                guard let held = calmHold.widget else { return }
                let on = gtk_check_button_get_active(ptr(held)) != 0
                guard on != QuotaBoardStore.current.calmColors else { return }
                self?.change { $0.calmColors = on }
            }
        }
        gtk_box_append(ptr(board), calm)
    }

    /// What the panel says about a door with no reading to draw: a key nobody has set is a state
    /// with words and one action rather than a blank space, and a key that has been set but not
    /// answered for says exactly that.
    private func offerCard(_ offer: QuotaBoard.Offer) -> UnsafeMutablePointer<GtkWidget>? {
        let deepseek = offer.key == "deepseek"
        let hasKey = deepseek ? DeepSeekCredentials.hasToken : OllamaCredentials.hasToken
        let words: String
        if deepseek {
            words =
                hasKey
                ? Localized.text(
                    "The key is set and api.deepseek.com has not answered yet — the prepaid balance appears here as soon as it does.")
                : Localized.text(
                    "DeepSeek models billed straight to your own platform account are metered by a prepaid balance rather than by a plan. Add the key and the balance joins these numbers.")
        } else {
            words =
                hasKey
                ? Localized.text(
                    "The key is set and ollama.com has not answered yet — the plan's windows appear here as soon as it does.")
                : Localized.text(
                    "Ollama models served by ollama.com are metered by your plan. Add the account's API key and the session and weekly windows join these numbers.")
        }
        let card = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 6)
        Gtk.addClass(card, "usage-card")
        let header = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 8)
        let name = Gtk.label(offer.name, css: "usage-provider", selectable: false)
        Gtk.addClass(name, "brand-\(offer.key)")
        gtk_box_append(ptr(header), name)
        gtk_box_append(ptr(header), Gtk.label("", css: "usage-plan", selectable: false))
        gtk_box_append(ptr(card), header)
        gtk_box_append(ptr(card), Gtk.label(words, css: "row-detail", wrap: true, selectable: false))
        let buttons = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 8)
        gtk_widget_set_halign(buttons, GTK_ALIGN_END)
        let title = hasKey ? Localized.text("Edit key…") : Localized.text("Add key…")
        let parentHold = windowHold
        gtk_box_append(
            ptr(buttons),
            Gtk.button(title, css: ["suggested-action"]) { [weak self] in
                Gtk.onMain { [weak self] in
                    guard let parent = parentHold.widget else { return }
                    let changed: @Sendable () -> Void = { [weak self] in
                        Gtk.onMain { [weak self] in self?.startRefresh() }
                    }
                    if deepseek {
                        DeepSeekKeyDialog.present(parent: parent, onChanged: changed)
                    } else {
                        OllamaKeyDialog.present(parent: parent, onChanged: changed)
                    }
                }
            })
        gtk_box_append(ptr(card), buttons)
        return card
    }

    private func hero(quota: UsageQuota, gauge: UsageQuota.Gauge, calm: Bool)
        -> UnsafeMutablePointer<GtkWidget>
    {
        let card = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 6)
        Gtk.addClass(card, "usage-card")
        Gtk.addClass(card, "usage-hero")
        let fraction = min(max(gauge.fraction, 0), 1)
        let severity = fraction > 0.85 ? "danger" : fraction >= 0.6 ? "warn" : "ok"
        let slug = ProviderBrand.slug(quota.providerName)

        gtk_box_append(
            ptr(card),
            Gtk.label(Localized.text("Tightest window"), css: "usage-source", selectable: false))
        let header = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 8)
        let name = Gtk.label(quota.providerName, css: "usage-provider", selectable: false)
        if let slug { Gtk.addClass(name, "brand-\(slug)") }
        gtk_box_append(ptr(header), name)
        gtk_box_append(ptr(header), Gtk.label(gauge.label, css: "usage-plan", selectable: false))
        let spacer = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 0)
        gtk_widget_set_hexpand(spacer, 1)
        gtk_box_append(ptr(header), spacer)
        let isBalance = QuotaBoard.isBalance(gauge)
        let pace = PaceRow.window(
            provider: quota.providerName, slug: slug, gauge: gauge, trail: RangeStore.trail)
        if !isBalance, let word = pace.status?.word {
            let verdict = Gtk.label(word, css: "usage-stale", selectable: false)
            gtk_label_set_ellipsize(op(verdict), PANGO_ELLIPSIZE_NONE)
            gtk_widget_set_valign(verdict, GTK_ALIGN_CENTER)
            gtk_box_append(ptr(header), verdict)
        }
        let percent = Gtk.label(
            Self.amount(for: gauge), css: "analytics-hero-percent", selectable: false)
        Gtk.addClass(percent, "hero-\(severity)")
        gtk_label_set_ellipsize(op(percent), PANGO_ELLIPSIZE_NONE)
        gtk_box_append(ptr(header), percent)
        gtk_box_append(ptr(card), header)

        if !isBalance {
            gtk_box_append(ptr(card), PaceBar.make(pace, height: 10, glance: false, calm: calm))
            if let news = PaceBar.newsLine(pace) { gtk_box_append(ptr(card), news) }
        }

        if let resets = gauge.resetsAt {
            let phrasing =
                gauge.trustedReset
                ? Localized.text("resets in %@", Self.countdown(to: resets))
                : Localized.text("resets in about %@", Self.countdown(to: resets))
            gtk_box_append(ptr(card), Gtk.label(phrasing, css: "gauge-reset", selectable: false))
        }
        return card
    }

    private func card(_ holding: QuotaHolding, position: Int, of keys: [String], calm: Bool)
        -> UnsafeMutablePointer<GtkWidget>
    {
        let quota = holding.quota
        let card = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 8)
        Gtk.addClass(card, "usage-card")

        let header = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 8)
        let name = Gtk.label(quota.providerName, css: "usage-provider", selectable: false)
        if let slug = ProviderBrand.slug(quota.providerName) {
            Gtk.addClass(name, "brand-\(slug)")
        }
        gtk_box_append(ptr(header), name)
        if !quota.subtitle.isEmpty {
            let plan = Gtk.label(quota.subtitle, css: "usage-plan", selectable: false)
            gtk_label_set_ellipsize(op(plan), PANGO_ELLIPSIZE_END)
            gtk_box_append(ptr(header), plan)
        }
        let spacer = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 0)
        gtk_widget_set_hexpand(spacer, 1)
        gtk_box_append(ptr(header), spacer)
        let badgeText = QuotaSurface.badge(quota)
        let badge = Gtk.label(
            badgeText,
            css: badgeText == Localized.text("LIVE") ? "usage-live" : "usage-stale",
            selectable: false)
        gtk_label_set_ellipsize(op(badge), PANGO_ELLIPSIZE_NONE)
        gtk_box_append(ptr(header), badge)
        gtk_box_append(ptr(header), moveButtons(for: QuotaBoard.key(holding), position: position, of: keys))
        gtk_box_append(ptr(card), header)
        if quota.error != nil {
            let machines =
                holding.failedMachines.isEmpty ? holding.machines : holding.failedMachines
            let note = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 4)
            gtk_box_append(
                ptr(note),
                Gtk.label(
                    QuotaSurface.failureLine(quota, machines: machines),
                    css: quota.live ? "usage-source" : "pending-text-failed",
                    wrap: true, selectable: false))
            if quota.errorCode == "key_expired" || quota.errorCode == "no_subscription" {
                let open = Gtk.button(Localized.text("Open Console")) {
                    Self.openConsole()
                }
                gtk_widget_set_halign(open, GTK_ALIGN_START)
                gtk_box_append(ptr(note), open)
            }
            gtk_box_append(ptr(card), note)
        }

        let slug = ProviderBrand.slug(quota.providerName)
        for gauge in quota.gauges {
            gtk_box_append(
                ptr(card), Self.gaugeRows(gauge, slug: slug, quota: quota, calm: calm))
        }

        gtk_box_append(
            ptr(card),
            Gtk.label(QuotaRollup.provenance(holding), css: "usage-source", selectable: false))

        if !quota.details.isEmpty {
            let header = Gtk.label(
                Localized.text("How this is counted"), css: "usage-source", selectable: false)
            let disclosure = Gtk.disclosure(
                header: header, expanded: false,
                onToggle: { _, _ in },
                makeBody: {
                    let body = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 4)
                    for detail in quota.details {
                        let row = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 8)
                        let key = Gtk.label(detail.key, css: "usage-detail-key", selectable: false)
                        gtk_widget_set_hexpand(key, 1)
                        gtk_label_set_xalign(op(key), 0)
                        gtk_box_append(ptr(row), key)
                        gtk_box_append(
                            ptr(row),
                            Gtk.label(detail.value, css: "usage-detail-value", selectable: false))
                        gtk_box_append(ptr(body), row)
                    }
                    return body
                })
            gtk_box_append(ptr(card), disclosure)
        }
        return card
    }

    /// A card is moved from its own header, one place at a time; the ends are disabled rather
    /// than absent, so the two arrows sit in the same place on every card.
    private func moveButtons(for key: String, position: Int, of keys: [String])
        -> UnsafeMutablePointer<GtkWidget>
    {
        let box = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 2)
        let up = Gtk.button("▲", css: ["usage-move"]) { [weak self] in
            Gtk.onMain { [weak self] in self?.change { $0.move(key, by: -1, among: keys) } }
        }
        Tip.set(up, Localized.text("Move up"))
        gtk_widget_set_sensitive(up, position > 0 ? 1 : 0)
        let down = Gtk.button("▼", css: ["usage-move"]) { [weak self] in
            Gtk.onMain { [weak self] in self?.change { $0.move(key, by: 1, among: keys) } }
        }
        Tip.set(down, Localized.text("Move down"))
        gtk_widget_set_sensitive(down, position < keys.count - 1 ? 1 : 0)
        gtk_box_append(ptr(box), up)
        gtk_box_append(ptr(box), down)
        return box
    }

    private static func gaugeRows(
        _ gauge: UsageQuota.Gauge, slug: String?, quota: UsageQuota, calm: Bool
    ) -> UnsafeMutablePointer<GtkWidget> {
        let isBalance = QuotaBoard.isBalance(gauge)
        let row =
            isBalance
            ? PaceRow.balance(
                provider: quota.providerName, slug: slug, gauge: gauge, trail: RangeStore.trail)
            : PaceRow.window(
                provider: quota.providerName, slug: slug, gauge: gauge, trail: RangeStore.trail)
        let block = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 3)
        gtk_box_append(ptr(block), PaceBar.row(row, amount: amount(for: gauge), calm: calm))
        if let extra = moneyCaption(for: gauge, in: quota) {
            gtk_box_append(ptr(block), Gtk.label(extra, css: "gauge-reset", selectable: false))
        }
        return block
    }

    /// What the money says where the window is money and the row's own words do not: the amount
    /// against its ceiling, or a prepaid balance's own split, from the snapshot that wrote the card.
    private static func moneyCaption(for gauge: UsageQuota.Gauge, in quota: UsageQuota) -> String? {
        guard QuotaBoard.isBalance(gauge) else { return nil }
        guard quota.details.count == 2 else { return nil }
        return "\(quota.details[0].key) \(quota.details[0].value) · \(quota.details[1].key) \(quota.details[1].value)"
    }

    /// A balance reads as the money itself, and every other window as ``QuotaSurface/windowAmount``:
    /// its money or its percent, or "Used up" when the window is at the wall.
    private static func amount(for gauge: UsageQuota.Gauge) -> String {
        if QuotaBoard.isBalance(gauge) {
            return DeepSeekBalance.amount(for: gauge)
        }
        return QuotaSurface.windowAmount(gauge)
    }

    private static func openConsole() {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/xdg-open")
        process.arguments = ["https://opencode.ai/console"]
        try? process.run()
    }

    private static func countdown(to date: Date) -> String {
        let interval = date.timeIntervalSinceNow
        guard interval > 0 else { return Localized.text("moments") }
        return Elapsed.left(interval)
    }
}
